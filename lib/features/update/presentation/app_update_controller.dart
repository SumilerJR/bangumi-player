import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../player/presentation/player_controller.dart';
import '../data/app_updater_service.dart';
import '../domain/app_update_models.dart';

final appUpdaterServiceProvider = Provider<AppUpdaterService>(
  (ref) => AppUpdaterService(),
);

final appUpdatePreferencesStoreProvider = Provider<AppUpdatePreferencesStore>(
  (ref) => AppUpdatePreferencesStore(),
);

final appUpdateControllerProvider =
    NotifierProvider<AppUpdateNotifier, AppUpdateState>(
  AppUpdateNotifier.new,
);

/// 应用自动更新 UI 状态。
class AppUpdateState {
  const AppUpdateState({
    this.status = AppUpdateStatus.idle,
    this.release,
    this.progress = 0.0,
    this.receivedBytes = 0,
    this.totalBytes = 0,
    this.downloadedFilePath,
    this.errorMessage,
    this.preferences = const AppUpdatePreferences(),
    this.preferencesLoaded = false,
    this.hasCheckedThisSession = false,
    this.silentReadyNoticeSeq = 0,
  });

  final AppUpdateStatus status;
  final AppReleaseInfo? release;
  final double progress;
  final int receivedBytes;
  final int totalBytes;
  final String? downloadedFilePath;
  final String? errorMessage;
  final AppUpdatePreferences preferences;
  final bool preferencesLoaded;
  final bool hasCheckedThisSession;

  /// 后台静默下载完成（或启动检查发现本地已有校验包）时递增，供顶层 Shell 弹出一次性轻提示。
  final int silentReadyNoticeSeq;

  bool get isBusy =>
      status == AppUpdateStatus.checking ||
      status == AppUpdateStatus.downloading ||
      status == AppUpdateStatus.verifying ||
      status == AppUpdateStatus.installing;

  bool get isCurrentReleaseIgnored =>
      release != null &&
      release!.tagName.isNotEmpty &&
      release!.tagName == preferences.ignoredTagName;

  /// 是否应在左侧「设置」导航图标上展示新版本樱花粉小圆点。
  bool get hasActionableUpdate {
    if (release == null || isCurrentReleaseIgnored) return false;
    return status == AppUpdateStatus.available ||
        status == AppUpdateStatus.downloading ||
        status == AppUpdateStatus.verifying ||
        status == AppUpdateStatus.ready;
  }

  AppUpdateState copyWith({
    AppUpdateStatus? status,
    AppReleaseInfo? release,
    bool clearRelease = false,
    double? progress,
    int? receivedBytes,
    int? totalBytes,
    String? downloadedFilePath,
    bool clearDownloadedFile = false,
    String? errorMessage,
    bool clearError = false,
    AppUpdatePreferences? preferences,
    bool? preferencesLoaded,
    bool? hasCheckedThisSession,
    int? silentReadyNoticeSeq,
  }) {
    return AppUpdateState(
      status: status ?? this.status,
      release: clearRelease ? null : (release ?? this.release),
      progress: progress ?? this.progress,
      receivedBytes: receivedBytes ?? this.receivedBytes,
      totalBytes: totalBytes ?? this.totalBytes,
      downloadedFilePath: clearDownloadedFile
          ? null
          : (downloadedFilePath ?? this.downloadedFilePath),
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      preferences: preferences ?? this.preferences,
      preferencesLoaded: preferencesLoaded ?? this.preferencesLoaded,
      hasCheckedThisSession:
          hasCheckedThisSession ?? this.hasCheckedThisSession,
      silentReadyNoticeSeq: silentReadyNoticeSeq ?? this.silentReadyNoticeSeq,
    );
  }
}

class AppUpdateNotifier extends Notifier<AppUpdateState> {
  bool _startupCheckScheduled = false;
  bool _loadingPreferences = false;

  @override
  AppUpdateState build() => const AppUpdateState();

  /// 确保已从本地 `update_preferences.json` 载入自动更新偏好（幂等）。
  Future<void> ensurePreferencesLoaded() async {
    if (state.preferencesLoaded || _loadingPreferences) return;
    _loadingPreferences = true;
    try {
      final prefs = await ref.read(appUpdatePreferencesStoreProvider).load();
      if (!ref.mounted) return;
      state = state.copyWith(
        preferences: prefs,
        preferencesLoaded: true,
      );
    } finally {
      _loadingPreferences = false;
    }
  }

  /// 应用启动后执行一次轻量后台检查：
  /// - 调试模式与测试环境默认跳过远端请求，避免开发期打扰；
  /// - 顺手清理当前已运行版本的旧安装包缓存；
  /// - 若开启了「后台静默下载」且新版本未被跳过，则静默拉取并校验完成后顶部通知。
  Future<void> scheduleStartupCheck({bool forceInDebug = false}) async {
    if (_startupCheckScheduled) return;
    _startupCheckScheduled = true;
    if (!forceInDebug &&
        (kDebugMode || Platform.environment.containsKey('FLUTTER_TEST'))) {
      return;
    }
    await ensurePreferencesLoaded();
    if (!ref.mounted) return;

    final service = ref.read(appUpdaterServiceProvider);
    // 本地版本未知时，既无法安全比较版本，也无法确定应清理的安装包。
    if (!service.hasResolvedVersion) return;
    unawaited(service.removeCurrentVersionCache());

    if (!state.preferences.autoCheckOnStartup) return;
    await checkForUpdate(manual: false);
  }

  /// 检查 GitHub Releases 最新版本。
  Future<AppReleaseInfo?> checkForUpdate({bool manual = true}) async {
    if (state.isBusy) return state.release;
    await ensurePreferencesLoaded();
    if (!ref.mounted) return null;

    final service = ref.read(appUpdaterServiceProvider);
    final previousStatus = state.status;

    state = state.copyWith(
      status: AppUpdateStatus.checking,
      clearError: true,
    );

    try {
      final release = await service.checkForUpdate();
      if (!ref.mounted) return null;

      final nowMs = DateTime.now().millisecondsSinceEpoch;
      var nextPrefs = state.preferences.copyWith(lastCheckedAtMs: nowMs);
      if (manual &&
          release != null &&
          nextPrefs.ignoredTagName == release.tagName) {
        nextPrefs = nextPrefs.copyWith(ignoredTagName: '');
      }
      await _persistPreferences(nextPrefs);
      if (!ref.mounted) return null;

      if (release == null) {
        state = state.copyWith(
          status: AppUpdateStatus.upToDate,
          clearRelease: true,
          progress: 0.0,
          receivedBytes: 0,
          totalBytes: 0,
          clearDownloadedFile: true,
          clearError: true,
          preferences: nextPrefs,
          hasCheckedThisSession: true,
        );
        return null;
      }

      final cachedFile = await service.findCachedPackage(release.tagName);
      if (!ref.mounted) return null;

      final isIgnored = release.tagName == nextPrefs.ignoredTagName;
      if (cachedFile != null) {
        state = state.copyWith(
          status: AppUpdateStatus.ready,
          release: release,
          progress: 1.0,
          downloadedFilePath: cachedFile.path,
          clearError: true,
          preferences: nextPrefs,
          hasCheckedThisSession: true,
          silentReadyNoticeSeq: (!manual && !isIgnored)
              ? state.silentReadyNoticeSeq + 1
              : state.silentReadyNoticeSeq,
        );
        return release;
      }

      state = state.copyWith(
        status: AppUpdateStatus.available,
        release: release,
        progress: 0.0,
        receivedBytes: 0,
        totalBytes: 0,
        clearDownloadedFile: true,
        clearError: true,
        preferences: nextPrefs,
        hasCheckedThisSession: true,
      );

      if (!manual &&
          !isIgnored &&
          nextPrefs.autoDownloadInBackground &&
          service.isInAppDownloadSupported) {
        unawaited(downloadUpdate(silent: true));
      }
      return release;
    } catch (e) {
      if (!ref.mounted) return null;
      if (!manual) {
        state = state.copyWith(
          status: previousStatus == AppUpdateStatus.checking
              ? AppUpdateStatus.idle
              : previousStatus,
          hasCheckedThisSession: true,
        );
        return null;
      }
      state = state.copyWith(
        status: AppUpdateStatus.error,
        errorMessage: _formatError(e),
        hasCheckedThisSession: true,
      );
      return null;
    }
  }

  /// 下载并校验当前检测到的更新包（支持 HTTP Range 断点续传与独立 Isolate SHA-256 校验）。
  Future<bool> downloadUpdate({bool silent = false}) async {
    final release = state.release;
    if (release == null || state.isBusy) return false;
    final service = ref.read(appUpdaterServiceProvider);
    if (!service.isInAppDownloadSupported) return false;

    state = state.copyWith(
      status: AppUpdateStatus.downloading,
      progress: 0.0,
      receivedBytes: 0,
      totalBytes: 0,
      clearError: true,
    );

    var lastReportedProgress = -1.0;
    var lastReportedBytes = -1;

    try {
      final file = await service.downloadAndVerify(
        release,
        onProgress: ({
          required double progress,
          required int receivedBytes,
          required int totalBytes,
        }) {
          if (!ref.mounted) return;
          final progressDelta = (progress - lastReportedProgress).abs();
          final byteDelta = receivedBytes - lastReportedBytes;
          if (progressDelta < 0.01 &&
              byteDelta < 256 * 1024 &&
              progress < 1.0 &&
              lastReportedBytes >= 0) {
            return;
          }
          lastReportedProgress = progress;
          lastReportedBytes = receivedBytes;
          state = state.copyWith(
            status: AppUpdateStatus.downloading,
            progress: progress,
            receivedBytes: receivedBytes,
            totalBytes: totalBytes,
          );
        },
        onVerifying: () {
          if (!ref.mounted) return;
          state = state.copyWith(
            status: AppUpdateStatus.verifying,
            progress: 1.0,
          );
        },
      );
      if (!ref.mounted) return false;
      state = state.copyWith(
        status: AppUpdateStatus.ready,
        progress: 1.0,
        downloadedFilePath: file.path,
        clearError: true,
        silentReadyNoticeSeq: silent
            ? state.silentReadyNoticeSeq + 1
            : state.silentReadyNoticeSeq,
      );
      return true;
    } on DioException catch (e) {
      if (!ref.mounted) return false;
      if (e.type == DioExceptionType.cancel) {
        state = state.copyWith(
          status: AppUpdateStatus.available,
          clearError: true,
        );
        return false;
      }
      if (silent) {
        state = state.copyWith(
          status: AppUpdateStatus.available,
          clearError: true,
        );
        return false;
      }
      state = state.copyWith(
        status: AppUpdateStatus.error,
        errorMessage: _formatError(e),
      );
      return false;
    } catch (e) {
      if (!ref.mounted) return false;
      if (silent) {
        state = state.copyWith(
          status: AppUpdateStatus.available,
          clearError: true,
        );
        return false;
      }
      state = state.copyWith(
        status: AppUpdateStatus.error,
        errorMessage: _formatError(e),
      );
      return false;
    }
  }

  /// 取消当前正在进行的下载（保留 `.part` 临时文件以便下次断点续传）。
  void cancelDownload() {
    ref.read(appUpdaterServiceProvider).cancelActiveDownload();
    if (state.status == AppUpdateStatus.downloading ||
        state.status == AppUpdateStatus.verifying) {
      state = state.copyWith(
        status: AppUpdateStatus.available,
        clearError: true,
      );
    }
  }

  /// 跳过当前提示的版本（下次启动不再打扰，直到发布更新版本或手动点击检查）。
  Future<void> ignoreCurrentRelease() async {
    final tag = state.release?.tagName;
    if (tag == null || tag.isEmpty) return;
    final nextPrefs = state.preferences.copyWith(ignoredTagName: tag);
    state = state.copyWith(preferences: nextPrefs);
    await _persistPreferences(nextPrefs);
  }

  /// 更新自动检查 / 后台静默下载偏好。
  Future<void> updatePreferences({
    bool? autoCheckOnStartup,
    bool? autoDownloadInBackground,
    bool clearIgnoredTag = false,
  }) async {
    await ensurePreferencesLoaded();
    if (!ref.mounted) return;
    final nextPrefs = state.preferences.copyWith(
      autoCheckOnStartup: autoCheckOnStartup,
      autoDownloadInBackground: autoDownloadInBackground,
      ignoredTagName: clearIgnoredTag ? '' : null,
    );
    state = state.copyWith(preferences: nextPrefs);
    await _persistPreferences(nextPrefs);
  }

  /// 执行安装：先安全保存当前播放进度并释放 `libmpv` 资源，再触发原地替换脚本或安全降级打开安装包。
  Future<AppInstallOutcome> installReadyUpdate({
    Future<void> Function()? beforeExit,
    void Function(int code)? exitApp,
  }) async {
    final path = state.downloadedFilePath;
    if (path == null || !File(path).existsSync()) {
      state = state.copyWith(
        status: AppUpdateStatus.available,
        clearDownloadedFile: true,
        errorMessage: '已缓存的安装包不存在，请重新下载',
      );
      return AppInstallOutcome.failed;
    }

    state = state.copyWith(
      status: AppUpdateStatus.installing,
      clearError: true,
    );

    if (beforeExit != null) {
      await beforeExit();
    } else {
      try {
        await ref
            .read(playerControllerProvider.notifier)
            .pauseForNavigationExit();
      } catch (_) {}
    }

    final service = ref.read(appUpdaterServiceProvider);
    final outcome = await service.installDownloadedPackage(File(path));

    if (outcome == AppInstallOutcome.restartingForInPlaceUpdate) {
      (exitApp ?? exit)(0);
      return outcome;
    }

    if (!ref.mounted) return outcome;

    if (outcome == AppInstallOutcome.openedInstallerFallback) {
      state = state.copyWith(
        status: AppUpdateStatus.ready,
        clearError: true,
      );
      return outcome;
    }

    state = state.copyWith(
      status: AppUpdateStatus.error,
      errorMessage: '启动更新安装失败，请点击「前往 Releases」手动下载安装',
    );
    return outcome;
  }

  Future<void> _persistPreferences(AppUpdatePreferences prefs) async {
    await ref.read(appUpdatePreferencesStoreProvider).save(prefs);
  }

  static String _formatError(Object error) {
    if (error is StateError) return error.message;
    if (error is FormatException) {
      return error.message;
    }
    if (error is DioException) {
      final code = error.response?.statusCode;
      if (code == 404) {
        return '远端 Release 尚未包含当前平台的安装包或校验文件（HTTP 404）';
      }
      if (error.type == DioExceptionType.connectionTimeout ||
          error.type == DioExceptionType.receiveTimeout ||
          error.type == DioExceptionType.sendTimeout) {
        return '连接 GitHub 超时，请检查网络或系统代理后重试';
      }
      if (error.type == DioExceptionType.connectionError) {
        return '无法连接到 GitHub，请检查网络或代理设置';
      }
      return '网络请求失败${code != null ? '（HTTP $code）' : ''}，请稍后重试';
    }
    return '更新失败：$error';
  }
}
