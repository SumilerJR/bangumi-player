import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/bangumi_popup_menu.dart';
import '../../../app/bangumi_theme.dart';
import '../../../app/bangumi_toast.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/network/dandan_auth_interceptor.dart';
import '../../../core/player/mpv_player_engine.dart';
import '../../../core/player/player_engine.dart';
import '../../../core/player/vapoursynth_manager.dart';
import '../../../core/player/video_screenshot_service.dart';
import '../../../core/utils/external_url_launcher.dart';
import '../../bangumi/data/bangumi_api_service.dart';
import '../../bangumi/data/bangumi_repository.dart';
import '../../bangumi/data/bangumi_subject_detail_service.dart';
import '../../bangumi/domain/bangumi_models.dart';
import '../../bangumi/presentation/collection_providers.dart';
import '../../danmaku/data/dandan_api_service.dart';
import '../../danmaku/presentation/danmaku_controller.dart';
import '../../danmaku/presentation/danmaku_filter_dialog.dart';
import '../../player/presentation/player_controller.dart';
import '../../player/presentation/player_page.dart';
import '../../update/domain/app_update_models.dart';
import '../../update/presentation/app_update_controller.dart';
import '../../update/presentation/app_update_dialog.dart';
import '../data/settings_repository.dart';
import '../domain/app_shortcuts.dart';
import 'settings_controller.dart';
import 'shortcuts_settings_page.dart';

class SettingsPage extends ConsumerStatefulWidget {
  const SettingsPage({
    super.key,
    this.initialTabIndex = 0,
  });

  /// 默认选中的设置分类 Tab 索引（0=Bangumi, 1=弹幕, 2=播放与画质, 3=快捷键, 4=关于与更新）。
  final int initialTabIndex;

  @override
  ConsumerState<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends ConsumerState<SettingsPage>
    with SingleTickerProviderStateMixin {
  static const int _tabCount = 5;

  late final TabController _tabController;
  final _appIdController = TextEditingController();
  final _appSecretController = TextEditingController();
  final _proxyUrlController = TextEditingController();
  final _bangumiPatController = TextEditingController();
  final _vapourSynthPathController = TextEditingController();
  final _screenshotDirController = TextEditingController();
  final _screenshotTemplateController = TextEditingController(
    text: PlaybackPreferencesConfig.defaultScreenshotPathTemplate,
  );
  final _smallSeekController = TextEditingController();
  final _largeSeekController = TextEditingController();

  bool _skipSignatureOnProxy = true;
  bool _obscureSecret = true;
  bool _obscurePat = true;
  bool _dandanInitialized = false;
  bool _bangumiInitialized = false;
  bool _enhancementInitialized = false;
  bool _playbackPrefsInitialized = false;
  bool _autoPlayNextEpisode = true;
  bool _showMiniProgressBar = true;
  int _smallSeekSeconds = PlaybackPreferencesConfig.defaultSmallSeekSeconds;
  int _largeSeekSeconds = PlaybackPreferencesConfig.defaultLargeSeekSeconds;
  double _holdSpeedRate = PlaybackPreferencesConfig.defaultHoldSpeedRate;
  double _syncThreshold = AppConstants.defaultSyncThreshold;
  BangumiApiMode _bangumiApiMode = BangumiApiMode.v0;

  ShaderPreset _shaderPreset = ShaderPreset.off;
  InterpolationMode _interpolationMode = InterpolationMode.off;
  HardwareDecodeMode _hardwareDecodeMode = HardwareDecodeMode.autoSafe;

  bool _isTestingBangumi = false;
  String? _bangumiTestResult;
  bool _isTestingDandan = false;
  String? _dandanTestResult;
  VapourSynthEnvironment? _vsEnv;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(
      length: _tabCount,
      vsync: this,
      initialIndex: widget.initialTabIndex.clamp(0, _tabCount - 1),
    );
    _probeVapourSynthEnv();
    Future.microtask(() {
      if (mounted) {
        ref.read(appUpdateControllerProvider.notifier).ensurePreferencesLoaded();
      }
    });
  }

  Future<void> _probeVapourSynthEnv() async {
    try {
      final env = await VapourSynthManager.detectEnvironment();
      if (mounted) {
        setState(() => _vsEnv = env);
      }
    } catch (_) {}
  }

  @override
  void reassemble() {
    super.reassemble();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      BangumiToast.dismiss();
      if (mounted) {
        ScaffoldMessenger.maybeOf(context)?.clearSnackBars();
      }
    });
  }

  void _showToast(
    String message, {
    BangumiToastType type = BangumiToastType.info,
  }) {
    if (!mounted) return;
    BangumiToast.show(context, message, type: type);
  }

  Future<void> _openExternalUrl(String url, {required String label}) async {
    final launched = await ExternalUrlLauncher.openUrl(url);
    if (!mounted) return;
    if (!launched) {
      await Clipboard.setData(ClipboardData(text: url));
      _showToast(
        '未能直接唤起浏览器，已将$label网址复制到剪贴板：$url',
        type: BangumiToastType.warning,
      );
    }
  }

  Future<void> _copyBangumiTokenUrl() async {
    await Clipboard.setData(
      const ClipboardData(text: ExternalUrlLauncher.bangumiAccessTokenUrl),
    );
    _showToast(
      '已复制令牌生成页网址：${ExternalUrlLauncher.bangumiAccessTokenUrl}',
      type: BangumiToastType.success,
    );
  }

  @override
  void dispose() {
    _tabController.dispose();
    _appIdController.dispose();
    _appSecretController.dispose();
    _proxyUrlController.dispose();
    _bangumiPatController.dispose();
    _vapourSynthPathController.dispose();
    _screenshotDirController.dispose();
    _screenshotTemplateController.dispose();
    _smallSeekController.dispose();
    _largeSeekController.dispose();
    super.dispose();
  }

  void _syncDandanConfig(DandanAuthConfig config) {
    if (_dandanInitialized) return;
    _appIdController.text = config.appId;
    _appSecretController.text = config.appSecret;
    _proxyUrlController.text = config.customProxyUrl;
    _skipSignatureOnProxy = config.skipSignatureWhenUsingProxy;
    _dandanInitialized = true;
  }

  void _syncBangumiConfig(BangumiSettingsConfig config) {
    if (_bangumiInitialized) return;
    _bangumiPatController.text = config.personalAccessToken;
    _syncThreshold = config.syncThreshold;
    _bangumiApiMode = config.apiMode;
    _bangumiInitialized = true;
  }

  void _syncEnhancementConfig(VideoEnhancementConfig config) {
    if (_enhancementInitialized) return;
    _shaderPreset = config.shaderPreset;
    _interpolationMode = config.interpolationMode;
    _hardwareDecodeMode = config.hardwareDecodeMode;
    _vapourSynthPathController.text = config.vapourSynthScriptPath;
    _enhancementInitialized = true;
  }

  void _syncPlaybackPreferences(PlaybackPreferencesConfig config) {
    if (_playbackPrefsInitialized) return;
    _screenshotDirController.text = config.screenshotDirectory;
    _screenshotTemplateController.text = config.screenshotPathTemplate;
    _autoPlayNextEpisode = config.autoPlayNextEpisode;
    _showMiniProgressBar = config.showMiniProgressBar;
    _smallSeekSeconds = config.smallSeekSeconds;
    _largeSeekSeconds = config.largeSeekSeconds;
    _holdSpeedRate = config.holdSpeedRate;
    _smallSeekController.text = '${config.smallSeekSeconds}';
    _largeSeekController.text = '${config.largeSeekSeconds}';
    _playbackPrefsInitialized = true;
  }

  void _insertScreenshotToken(String token) {
    final text = _screenshotTemplateController.text;
    final sel = _screenshotTemplateController.selection;
    final start = sel.isValid ? sel.start.clamp(0, text.length) : text.length;
    final end = sel.isValid ? sel.end.clamp(0, text.length) : text.length;
    final before = text.substring(0, start);
    final after = text.substring(end);
    final needSeparator = before.isNotEmpty &&
        !before.endsWith('/') &&
        !before.endsWith('-') &&
        !before.endsWith('_') &&
        !before.endsWith(' ') &&
        !before.endsWith('[') &&
        !before.endsWith('(');
    final insertion = needSeparator ? '_$token' : token;
    final nextText = '$before$insertion$after';
    setState(() {
      _screenshotTemplateController.value = TextEditingValue(
        text: nextText,
        selection: TextSelection.collapsed(
          offset: before.length + insertion.length,
        ),
      );
    });
  }

  Future<void> _savePlaybackPreferences({
    bool resetScreenshotDir = false,
    bool resetScreenshotTemplate = false,
    bool resetSeekAndSpeed = false,
    String? toastMessage,
  }) async {
    final nextDir =
        resetScreenshotDir ? '' : _screenshotDirController.text.trim();
    if (resetScreenshotDir) {
      _screenshotDirController.clear();
    }

    final rawTemplate = resetScreenshotTemplate
        ? PlaybackPreferencesConfig.defaultScreenshotPathTemplate
        : _screenshotTemplateController.text.trim();
    final nextTemplate = rawTemplate.isNotEmpty
        ? rawTemplate
        : PlaybackPreferencesConfig.defaultScreenshotPathTemplate;
    if (resetScreenshotTemplate || rawTemplate.isEmpty) {
      _screenshotTemplateController.text = nextTemplate;
    }

    int nextSmall;
    int nextLarge;
    double nextHoldRate;
    if (resetSeekAndSpeed) {
      nextSmall = PlaybackPreferencesConfig.defaultSmallSeekSeconds;
      nextLarge = PlaybackPreferencesConfig.defaultLargeSeekSeconds;
      nextHoldRate = PlaybackPreferencesConfig.defaultHoldSpeedRate;
    } else {
      final parsedSmall = int.tryParse(_smallSeekController.text.trim());
      final parsedLarge = int.tryParse(_largeSeekController.text.trim());
      nextSmall = PlaybackPreferencesConfig.clampSmallSeek(
        parsedSmall ?? _smallSeekSeconds,
      );
      nextLarge = PlaybackPreferencesConfig.clampLargeSeek(
        parsedLarge ?? _largeSeekSeconds,
      );
      nextHoldRate =
          PlaybackPreferencesConfig.clampHoldSpeedRate(_holdSpeedRate);
    }

    if (mounted) {
      setState(() {
        _smallSeekSeconds = nextSmall;
        _largeSeekSeconds = nextLarge;
        _holdSpeedRate = nextHoldRate;
        _smallSeekController.text = '$nextSmall';
        _largeSeekController.text = '$nextLarge';
      });
    }

    final config = PlaybackPreferencesConfig(
      screenshotDirectory: nextDir,
      screenshotPathTemplate: nextTemplate,
      autoPlayNextEpisode: _autoPlayNextEpisode,
      showMiniProgressBar: _showMiniProgressBar,
      smallSeekSeconds: nextSmall,
      largeSeekSeconds: nextLarge,
      holdSpeedRate: nextHoldRate,
    );
    await ref.read(playbackPreferencesProvider.notifier).save(config);
    ref.read(playerControllerProvider.notifier).applyPlaybackPreferences(config);
    if (mounted) {
      _showToast(
        toastMessage ??
            (resetScreenshotDir && resetScreenshotTemplate
                ? '已恢复默认截图目录与命名模板'
                : resetScreenshotDir
                    ? '已恢复默认截图保存目录'
                    : resetScreenshotTemplate
                        ? '已恢复默认截图命名模板'
                        : resetSeekAndSpeed
                            ? '已恢复默认快进时长与长按倍速'
                            : '已保存播放体验与截图偏好'),
        type: BangumiToastType.success,
      );
    }
  }

  Future<void> _openScreenshotDir() async {
    try {
      final dir = await VideoScreenshotService.resolveSaveDirectory(
        customDirectory: _screenshotDirController.text.trim(),
      );
      final ok = await ExternalUrlLauncher.openLocalDirectory(dir.path);
      if (mounted && !ok) {
        _showToast('截图目录：${dir.path}', type: BangumiToastType.info);
      }
    } catch (e) {
      if (mounted) {
        _showToast('无法打开截图目录：$e', type: BangumiToastType.error);
      }
    }
  }

  Future<void> _saveEnhancementConfig({bool resetToDefault = false}) async {
    if (resetToDefault) {
      setState(() {
        _shaderPreset = ShaderPreset.off;
        _interpolationMode = InterpolationMode.off;
        _hardwareDecodeMode = HardwareDecodeMode.autoSafe;
        _vapourSynthPathController.clear();
      });
    }
    final config = VideoEnhancementConfig(
      shaderPreset: _shaderPreset,
      interpolationMode: _interpolationMode,
      hardwareDecodeMode: _hardwareDecodeMode,
      vapourSynthScriptPath: _vapourSynthPathController.text.trim(),
    );
    try {
      await ref.read(videoEnhancementConfigProvider.notifier).save(config);
      await ref
          .read(playerControllerProvider.notifier)
          .applyVideoEnhancementConfig(config);
      if (mounted) {
        _showToast(
          resetToDefault
              ? '画质增强已恢复默认（超分与补帧均关闭）'
              : '画质增强与解码配置已保存生效',
          type: BangumiToastType.success,
        );
      }
    } catch (e) {
      if (mounted) {
        _showToast('保存画质增强配置失败：$e', type: BangumiToastType.error);
      }
    }
  }

  Future<bool> _saveDandanConfig({bool showSuccessSnackBar = true}) async {
    final config = DandanAuthConfig(
      appId: _appIdController.text.trim(),
      appSecret: _appSecretController.text.trim(),
      customProxyUrl: _proxyUrlController.text.trim(),
      skipSignatureWhenUsingProxy: _skipSignatureOnProxy,
    );
    try {
      await ref.read(dandanAuthConfigProvider.notifier).save(config);
      if (mounted && showSuccessSnackBar) {
        _showToast('弹弹play 配置已安全保存', type: BangumiToastType.success);
      }
      return true;
    } catch (e) {
      if (mounted) {
        _showToast('保存弹弹play 配置失败：$e', type: BangumiToastType.error);
      }
      return false;
    }
  }

  Future<void> _testDandanConnection() async {
    final saved = await _saveDandanConfig(showSuccessSnackBar: false);
    if (!saved) return;
    final config = await ref.read(settingsRepositoryProvider).loadDandanAuthConfig();
    if (!config.isConfigured) {
      if (!mounted) return;
      setState(() {
        _dandanTestResult = '请先填写自定义弹幕服务地址（如 danmu_api）或官方 AppId/AppSecret';
      });
      return;
    }
    setState(() {
      _isTestingDandan = true;
      _dandanTestResult = null;
    });
    try {
      final count = await ref.read(dandanApiServiceProvider).testConnection();
      if (!mounted) return;
      setState(() {
        _isTestingDandan = false;
        _dandanTestResult = '已连接：配置已保存，弹幕检索正常（示例命中 $count 条剧集记录）';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isTestingDandan = false;
        _dandanTestResult = '连接失败：$e';
      });
    }
  }

  void _invalidateBangumiCaches() {
    ref.read(bangumiAuthUsernameCacheProvider).invalidate();
    ref.invalidate(subjectDetailProvider);
    for (final type in BangumiCollectionType.allTypes) {
      ref.invalidate(collectionsProvider(type));
    }
    ref.invalidate(accountAllCollectionsSyncProvider);
    ref.invalidate(playerPlaylistEpisodesProvider);
  }

  Future<bool> _saveBangumiConfig({
    bool showSuccessSnackBar = true,
    String? customSuccessMessage,
  }) async {
    final config = BangumiSettingsConfig(
      personalAccessToken: _bangumiPatController.text.trim(),
      syncThreshold: _syncThreshold,
      apiMode: _bangumiApiMode,
    );
    try {
      await ref.read(bangumiSettingsProvider.notifier).save(config);
      // 保存或切换 API 模式/PAT 后立即失效全部 Bangumi 缓存，无需重启即可生效。
      _invalidateBangumiCaches();
      if (mounted && showSuccessSnackBar) {
        _showToast(
          customSuccessMessage ?? 'Bangumi 配置已安全保存',
          type: BangumiToastType.success,
        );
      }
      return true;
    } catch (e) {
      if (mounted) {
        _showToast('保存 Bangumi 配置失败：$e', type: BangumiToastType.error);
      }
      return false;
    }
  }

  Future<void> _switchBangumiApiMode(BangumiApiMode nextMode) async {
    if (_bangumiApiMode == nextMode) return;
    setState(() {
      _bangumiApiMode = nextMode;
      _bangumiTestResult = null;
    });
    await _saveBangumiConfig(
      customSuccessMessage: nextMode.isP1
          ? '已全局切换至 Next API (p1 · next.bgm.tv)'
          : '已全局切换至 Open API (v0 · api.bgm.tv)',
    );
  }

  Future<void> _testBangumiConnection() async {
    final saved = await _saveBangumiConfig(showSuccessSnackBar: false);
    if (!saved) return;
    setState(() {
      _isTestingBangumi = true;
      _bangumiTestResult = null;
    });
    try {
      final me = await ref.read(bangumiApiServiceProvider).getMe();
      if (!mounted) return;
      setState(() {
        _isTestingBangumi = false;
        _bangumiTestResult =
            '已连接（${_bangumiApiMode.label}）：${me.nickname} (@${me.username})';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isTestingBangumi = false;
        _bangumiTestResult = '连接失败（${_bangumiApiMode.label}）：$e';
      });
    }
  }

  Future<void> _replaySyncQueue() async {
    final syncedCount =
        await ref.read(bangumiRepositoryProvider).replaySyncQueue();
    if (mounted) {
      _showToast(
        '离线队列重放完成，本次补点 $syncedCount 集',
        type: BangumiToastType.success,
      );
    }
  }

  Future<void> _checkForUpdatesManually() async {
    final notifier = ref.read(appUpdateControllerProvider.notifier);
    final release = await notifier.checkForUpdate(manual: true);
    if (!mounted) return;
    final state = ref.read(appUpdateControllerProvider);
    final service = ref.read(appUpdaterServiceProvider);
    if (release != null) {
      await showAppUpdateDialog(context);
      return;
    }
    if (state.status == AppUpdateStatus.upToDate) {
      _showToast(
        '当前已是最新版本 v${service.currentVersion}',
        type: BangumiToastType.success,
      );
    } else if (state.status == AppUpdateStatus.error &&
        state.errorMessage != null) {
      _showToast(state.errorMessage!, type: BangumiToastType.error);
    }
  }

  Widget _buildAppUpdateCard(BuildContext context) {
    final updateState = ref.watch(appUpdateControllerProvider);
    final updateNotifier = ref.read(appUpdateControllerProvider.notifier);
    final updaterService = ref.read(appUpdaterServiceProvider);
    final release = updateState.release;

    final (String badgeText, Color badgeBg, Color badgeBorder, Color badgeFg) =
        switch (updateState.status) {
      AppUpdateStatus.checking => (
          '检查中…',
          BangumiTheme.sakuraSoft,
          BangumiTheme.sakuraBorder,
          BangumiTheme.onSakuraDark,
        ),
      AppUpdateStatus.upToDate => (
          '已是最新',
          const Color(0xFFF1F9F5),
          const Color(0xFFC5E5D7),
          BangumiTheme.successText,
        ),
      AppUpdateStatus.available => (
          '新版本 ${release?.tagName ?? ''}',
          BangumiTheme.sakuraSoft,
          BangumiTheme.sakuraBorder,
          BangumiTheme.primaryPink,
        ),
      AppUpdateStatus.downloading => (
          '下载中 ${(updateState.progress * 100).round()}%',
          BangumiTheme.sakuraSoft,
          BangumiTheme.sakuraBorder,
          BangumiTheme.primaryPink,
        ),
      AppUpdateStatus.verifying => (
          '校验 SHA-256…',
          BangumiTheme.sakuraSoft,
          BangumiTheme.sakuraBorder,
          BangumiTheme.onSakuraDark,
        ),
      AppUpdateStatus.ready => (
          '${release?.tagName ?? '新版'} 已就绪',
          const Color(0xFFF1F9F5),
          const Color(0xFFC5E5D7),
          BangumiTheme.successText,
        ),
      AppUpdateStatus.installing => (
          '准备重启安装…',
          BangumiTheme.sakuraSoft,
          BangumiTheme.sakuraBorder,
          BangumiTheme.onSakuraDark,
        ),
      AppUpdateStatus.error => (
          '检查/下载失败',
          const Color(0xFFFDF2F3),
          const Color(0xFFF0C4CA),
          Colors.red.shade700,
        ),
      AppUpdateStatus.idle => (
          'v${updaterService.currentVersion}',
          BangumiTheme.sakuraSoft,
          BangumiTheme.sakuraBorder,
          BangumiTheme.onSakuraDark,
        ),
    };

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.system_update_alt_rounded),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    '应用版本与自动更新',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: badgeBg,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: badgeBorder),
                  ),
                  child: Text(
                    badgeText,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: badgeFg,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              '${AppConstants.appName} v${updaterService.currentVersion} · ${AppConstants.githubRepoSlug}',
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '采用 GitHub Releases 重定向零限流检查，支持 HTTP 断点续传与独立线程 SHA-256 校验；macOS (.dmg) 与 Windows 便携版 (.zip) 均支持自动原地替换与失败回滚。',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            if (updateState.status == AppUpdateStatus.downloading) ...[
              const SizedBox(height: 12),
              ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: LinearProgressIndicator(
                  minHeight: 6,
                  value: updateState.progress > 0 ? updateState.progress : null,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                updateState.totalBytes > 0
                    ? '正在下载 ${release?.tagName ?? ''}：${formatByteSize(updateState.receivedBytes)} / ${formatByteSize(updateState.totalBytes)}'
                    : '正在连接 GitHub Releases 下载更新包…',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
            if (updateState.status == AppUpdateStatus.error &&
                updateState.errorMessage != null) ...[
              const SizedBox(height: 10),
              Text(
                updateState.errorMessage!,
                style: TextStyle(
                  fontSize: 12,
                  color: Colors.red.shade700,
                ),
              ),
            ],
            const SizedBox(height: 14),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              children: [
                if (updateState.status == AppUpdateStatus.ready &&
                    release != null)
                  FilledButton.icon(
                    onPressed: () => showAppUpdateDialog(context),
                    icon: const Icon(Icons.restart_alt_rounded, size: 18),
                    label: Text('安装 ${release.tagName} 并重启'),
                  )
                else if (updateState.status == AppUpdateStatus.downloading ||
                    updateState.status == AppUpdateStatus.verifying)
                  FilledButton.tonalIcon(
                    onPressed: () => showAppUpdateDialog(context),
                    icon: const Icon(Icons.downloading_rounded, size: 18),
                    label: const Text('查看下载进度'),
                  )
                else if (updateState.status == AppUpdateStatus.available &&
                    release != null)
                  FilledButton.icon(
                    onPressed: () => showAppUpdateDialog(context),
                    icon: const Icon(Icons.new_releases_outlined, size: 18),
                    label: Text('查看新版本 ${release.tagName}'),
                  )
                else
                  FilledButton.icon(
                    onPressed: updateState.status == AppUpdateStatus.checking
                        ? null
                        : _checkForUpdatesManually,
                    icon: const Icon(Icons.refresh_rounded, size: 18),
                    label: Text(
                      updateState.status == AppUpdateStatus.checking
                          ? '正在检查更新…'
                          : '检查更新',
                    ),
                  ),
                if (updateState.status == AppUpdateStatus.available ||
                    updateState.status == AppUpdateStatus.ready)
                  OutlinedButton.icon(
                    onPressed: _checkForUpdatesManually,
                    icon: const Icon(Icons.sync_rounded, size: 17),
                    label: const Text('重新检查'),
                  ),
                OutlinedButton.icon(
                  onPressed: () => _openExternalUrl(
                    updaterService.releasePageUrl(release?.tagName),
                    label: 'GitHub Releases',
                  ),
                  icon: const Icon(Icons.open_in_new_rounded, size: 17),
                  label: const Text('GitHub Releases'),
                ),
                if (updateState.preferences.ignoredTagName.isNotEmpty)
                  TextButton(
                    onPressed: () async {
                      await updateNotifier.updatePreferences(
                        clearIgnoredTag: true,
                      );
                      if (mounted) {
                        _showToast(
                          '已清除跳过记录，可重新检查更新',
                          type: BangumiToastType.info,
                        );
                      }
                    },
                    child: Text(
                      '恢复已跳过版本 (${updateState.preferences.ignoredTagName})',
                    ),
                  ),
              ],
            ),
            const Divider(height: 26),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('启动时自动检查更新'),
              subtitle: const Text('应用启动后在后台轻量检测 GitHub Releases 新版本'),
              value: updateState.preferences.autoCheckOnStartup,
              onChanged: (v) => updateNotifier.updatePreferences(
                autoCheckOnStartup: v,
              ),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('发现新版本时后台静默下载'),
              subtitle: const Text(
                '检测到新版本后自动在后台断点续传并校验 SHA-256，就绪后顶部轻提示安装',
              ),
              value: updateState.preferences.autoDownloadInBackground,
              onChanged: (v) => updateNotifier.updatePreferences(
                autoDownloadInBackground: v,
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final dandanAsync = ref.watch(dandanAuthConfigProvider);
    final bangumiAsync = ref.watch(bangumiSettingsProvider);
    final enhancementAsync = ref.watch(videoEnhancementConfigProvider);
    final playbackPrefsAsync = ref.watch(playbackPreferencesProvider);
    final danmakuCfg = ref.watch(
      danmakuControllerProvider.select((s) => s.config),
    );
    final shortcuts = ref.watch(appShortcutsProvider);
    final hasActionableUpdate = ref.watch(
      appUpdateControllerProvider.select((s) => s.hasActionableUpdate),
    );
    final cleanShotKey = shortcuts
        .bindingOf(AppShortcutAction.screenshotClean)
        .formatDisplayLabel();
    final fullShotKey = shortcuts
        .bindingOf(AppShortcutAction.screenshotWithDanmaku)
        .formatDisplayLabel();
    dandanAsync.whenData(_syncDandanConfig);
    bangumiAsync.whenData(_syncBangumiConfig);
    enhancementAsync.whenData(_syncEnhancementConfig);
    playbackPrefsAsync.whenData(_syncPlaybackPreferences);
    final detectedRefreshRate = MpvPlayerEngine.resolveDisplayRefreshRate();
    final targetInterpFps =
        MpvPlayerEngine.computeEffectiveInterpolationFps(detectedRefreshRate);

    final bangumiCard = Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.sync_rounded),
                const SizedBox(width: 10),
                Text(
                  'Bangumi 同步与接口（只读少写模式）',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              '策略：Bangumi 优先。仅当番剧在 Bangumi 处于「在看」状态且观看进度达到阈值时，才自动点亮该单集为「看过」；绝不自动修改整部番剧的收藏状态。',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 14),
            DecoratedBox(
              decoration: BoxDecoration(
                color: BangumiTheme.sakuraSoft,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: BangumiTheme.sakuraBorder),
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Row(
                            children: [
                              Icon(
                                Icons.tips_and_updates_outlined,
                                size: 17,
                                color: BangumiTheme.primaryPink,
                              ),
                              SizedBox(width: 6),
                              Text(
                                '如何获取 Bangumi Personal Access Token？',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: BangumiTheme.onSakuraDark,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          const Text(
                            '1. 点击下方「前往获取 Access Token」打开 Bangumi 官方令牌页（首次访问需先登录新版 Bangumi 账号）。\n'
                            '2. 在网页中点击「Create」创建个人令牌（可自定名称与有效期），复制生成的 Token 粘贴到下方输入框并保存。',
                            style: TextStyle(
                              fontSize: 12,
                              height: 1.55,
                              color: BangumiTheme.onSakuraDark,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              FilledButton.tonalIcon(
                                style: FilledButton.styleFrom(
                                  visualDensity: VisualDensity.compact,
                                ),
                                onPressed: () => _openExternalUrl(
                                  ExternalUrlLauncher.bangumiAccessTokenUrl,
                                  label: 'Bangumi 令牌生成页',
                                ),
                                icon: const Icon(
                                  Icons.open_in_new_rounded,
                                  size: 16,
                                ),
                                label: const Text('前往获取 Access Token'),
                              ),
                              OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(
                                  visualDensity: VisualDensity.compact,
                                ),
                                onPressed: _copyBangumiTokenUrl,
                                icon: const Icon(Icons.copy_rounded, size: 15),
                                label: const Text('复制获取网址'),
                              ),
                              TextButton.icon(
                                style: TextButton.styleFrom(
                                  visualDensity: VisualDensity.compact,
                                ),
                                onPressed: () => _openExternalUrl(
                                  ExternalUrlLauncher.bangumiHomeUrl,
                                  label: 'Bangumi 官网',
                                ),
                                icon: const Icon(
                                  Icons.language_rounded,
                                  size: 16,
                                ),
                                label: const Text('打开 Bangumi 官网'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      const Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Bangumi API 接口模式',
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            SizedBox(height: 2),
                            Text(
                              '默认走官方 Open API v0；若 api.bgm.tv 拥堵超时可全局切至 Next API p1',
                              style: TextStyle(
                                fontSize: 12,
                                color: Color(0xFF7B6369),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      SegmentedButton<BangumiApiMode>(
                        key: const ValueKey('bangumi_api_mode_switch'),
                        showSelectedIcon: false,
                        style: const ButtonStyle(
                          visualDensity: VisualDensity.compact,
                        ),
                        segments: const [
                          ButtonSegment<BangumiApiMode>(
                            value: BangumiApiMode.v0,
                            label: Text('Open API v0'),
                          ),
                          ButtonSegment<BangumiApiMode>(
                            value: BangumiApiMode.p1,
                            label: Text('Next API p1'),
                          ),
                        ],
                        selected: {_bangumiApiMode},
                        onSelectionChanged: (sel) =>
                            _switchBangumiApiMode(sel.first),
                      ),
                    ],
                  ),
                  if (_bangumiApiMode.isP1) ...[
                    const SizedBox(height: 8),
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: BangumiTheme.sakuraSoft,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: BangumiTheme.sakuraBorder),
                      ),
                      child: const Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.bolt_rounded,
                              size: 16,
                              color: BangumiTheme.primaryPink,
                            ),
                            SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                '当前全局使用 next.bgm.tv/p1；「我的追番」、详情点格子与同步均统一通过下方个人令牌（PAT）鉴权。',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: BangumiTheme.onSakuraDark,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  TextField(
                    controller: _bangumiPatController,
                    obscureText: _obscurePat,
                    decoration: InputDecoration(
                      labelText: 'Personal Access Token (PAT)',
                      hintText: '在 next.bgm.tv/demo/access-token 生成后粘贴至此',
                      helperText: '用于手动点格子、修改观看进度与收藏状态，以及播放达标自动同步',
                      border: const OutlineInputBorder(),
                      suffixIcon: IconButton(
                        icon: Icon(
                          _obscurePat
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined,
                        ),
                        onPressed: () =>
                            setState(() => _obscurePat = !_obscurePat),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      const Text('自动点格子进度阈值'),
                      Expanded(
                        child: Slider(
                          value: _syncThreshold,
                          min: 0.5,
                          max: 0.98,
                          divisions: 48,
                          label: '${(_syncThreshold * 100).round()}%',
                          onChanged: (v) => setState(() => _syncThreshold = v),
                        ),
                      ),
                      SizedBox(
                        width: 48,
                        child: Text(
                          '${(_syncThreshold * 100).round()}%',
                          textAlign: TextAlign.end,
                        ),
                      ),
                    ],
                  ),
                  if (_bangumiTestResult != null) ...[
                    const SizedBox(height: 6),
                    Text(
                      _bangumiTestResult!,
                      style: TextStyle(
                        fontSize: 12,
                        color: _bangumiTestResult!.startsWith('已连接')
                            ? BangumiTheme.successText
                            : Colors.red.shade700,
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    alignment: WrapAlignment.end,
                    children: [
                      OutlinedButton.icon(
                        onPressed: _replaySyncQueue,
                        icon: const Icon(Icons.replay_rounded, size: 18),
                        label: const Text('重试离线点格子队列'),
                      ),
                      OutlinedButton.icon(
                        onPressed:
                            _isTestingBangumi ? null : _testBangumiConnection,
                        icon: const Icon(Icons.verified_user_outlined, size: 18),
                        label: Text(_isTestingBangumi ? '测试中…' : '测试连通性'),
                      ),
                      FilledButton.icon(
                        onPressed:
                            bangumiAsync.isLoading ? null : _saveBangumiConfig,
                        icon: const Icon(Icons.save_outlined),
                        label: const Text('保存 Bangumi 配置'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );

    final dandanApiCard = Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.subtitles_outlined),
                      const SizedBox(width: 10),
                      Text(
                        '弹弹play 开放 API v2',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    Platform.isMacOS
                        ? '密钥仅保存在本机当前用户私有目录（0600 权限），不会写入代码或数据库，且不再触发 macOS 钥匙串反复弹窗。'
                        : '密钥使用系统级安全存储加密保存，不会以明文写入代码或数据库。',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: _proxyUrlController,
                    decoration: const InputDecoration(
                      labelText: '自定义弹幕服务 / 反向代理地址（支持 danmu_api）',
                      hintText: '例如 https://xxx.vercel.app/<TOKEN>（留空则直连官方）',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('使用反向代理时跳过本地 AppSecret 签名'),
                    subtitle: const Text('若代理服务已在服务端完成鉴权签名，建议保持开启'),
                    value: _skipSignatureOnProxy,
                    onChanged: (v) => setState(() => _skipSignatureOnProxy = v),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _appIdController,
                    decoration: const InputDecoration(
                      labelText: 'AppId（官方直连必填）',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _appSecretController,
                    obscureText: _obscureSecret,
                    decoration: InputDecoration(
                      labelText: 'AppSecret（官方直连必填）',
                      border: const OutlineInputBorder(),
                      suffixIcon: IconButton(
                        icon: Icon(
                          _obscureSecret
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined,
                        ),
                        onPressed: () =>
                            setState(() => _obscureSecret = !_obscureSecret),
                      ),
                    ),
                  ),
                  if (_dandanTestResult != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      _dandanTestResult!,
                      style: TextStyle(
                        fontSize: 12,
                        color: _dandanTestResult!.startsWith('已连接')
                            ? BangumiTheme.successText
                            : Colors.red.shade700,
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    alignment: WrapAlignment.end,
                    children: [
                      OutlinedButton.icon(
                        onPressed:
                            _isTestingDandan ? null : _testDandanConnection,
                        icon: const Icon(Icons.verified_user_outlined, size: 18),
                        label: Text(_isTestingDandan ? '测试中…' : '测试连通性'),
                      ),
                      FilledButton.icon(
                        onPressed:
                            dandanAsync.isLoading ? null : _saveDandanConfig,
                        icon: const Icon(Icons.save_outlined),
                        label: const Text('保存弹弹play 配置'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );

    final enhancementCard = Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.auto_fix_high_rounded),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          '画质增强与解码（Anime4K / 平滑补帧）',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ),
                      if (detectedRefreshRate > 0)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: BangumiTheme.sakuraSoft,
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                              color: BangumiTheme.sakuraBorder,
                            ),
                          ),
                          child: Text(
                            (detectedRefreshRate - targetInterpFps).abs() >= 1.0
                                ? '屏幕 ${detectedRefreshRate.toStringAsFixed(0)}Hz · 补帧 ${targetInterpFps.toStringAsFixed(0)}fps'
                                : '当前屏幕 ${detectedRefreshRate.toStringAsFixed(0)}Hz',
                            style: const TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: BangumiTheme.onSakuraDark,
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '默认均保持关闭，按需手动开启；播放过程中也可随时点击播放器底部控制栏的「画质」胶囊零中断实时热切换。',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 18),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Anime4K 实时超分预设（内置 v4.0.1 GLSL）',
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              _shaderPreset.subtitle,
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 16),
                      PopupMenuButton<ShaderPreset>(
                        tooltip: '选择默认 Anime4K 超分预设',
                        onSelected: (value) {
                          setState(() => _shaderPreset = value);
                        },
                        itemBuilder: (context) => [
                          for (final preset in ShaderPreset.values)
                            BangumiPopupItem<ShaderPreset>(
                              value: preset,
                              label: preset.label,
                              checked: _shaderPreset == preset,
                              leadingIcon: preset == ShaderPreset.off
                                  ? Icons.auto_fix_off_rounded
                                  : Icons.hd_rounded,
                            ),
                        ],
                        child: BangumiDropdownPill(
                          label: _shaderPreset.label,
                          icon: _shaderPreset == ShaderPreset.off
                              ? Icons.auto_fix_off_rounded
                              : Icons.hd_rounded,
                          highlighted: _shaderPreset != ShaderPreset.off,
                        ),
                      ),
                    ],
                  ),
                  const Divider(height: 28),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              '跨平台真运动补帧（VapourSynth MVTools / RIFE · 锁死音频主时钟）',
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              _interpolationMode.subtitle,
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                            if (_vsEnv != null) ...[
                              const SizedBox(height: 6),
                              Text(
                                _vsEnv!.hasMvtools
                                    ? '本机补帧运行时：MVTools 动漫光流已就绪${_vsEnv!.hasRife ? ' · RIFE Vulkan 已就绪' : ''}'
                                    : '本机补帧运行时未就绪：${_vsEnv!.setupHint}',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                  color: _vsEnv!.hasMvtools
                                      ? BangumiTheme.successText
                                      : Colors.orange.shade800,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(width: 16),
                      PopupMenuButton<InterpolationMode>(
                        tooltip: '选择默认帧率补帧模式',
                        onSelected: (value) {
                          setState(() => _interpolationMode = value);
                        },
                        itemBuilder: (context) => [
                          for (final mode in InterpolationMode.values)
                            BangumiPopupItem<InterpolationMode>(
                              value: mode,
                              label: mode.label,
                              checked: _interpolationMode == mode,
                              leadingIcon: mode == InterpolationMode.off
                                  ? Icons.motion_photos_off_outlined
                                  : Icons.motion_photos_on_rounded,
                            ),
                        ],
                        child: BangumiDropdownPill(
                          label: _interpolationMode.label,
                          icon: _interpolationMode == InterpolationMode.off
                              ? Icons.motion_photos_off_outlined
                              : Icons.motion_photos_on_rounded,
                          highlighted:
                              _interpolationMode != InterpolationMode.off,
                        ),
                      ),
                    ],
                  ),
                  if (_interpolationMode ==
                      InterpolationMode.vapourSynthRife) ...[
                    const SizedBox(height: 12),
                    TextField(
                      controller: _vapourSynthPathController,
                      decoration: const InputDecoration(
                        labelText: 'VapourSynth RIFE 脚本路径（.vpy）',
                        hintText: '/path/to/rife_2x.vpy（需本地编译带 vapoursynth 的 libmpv）',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ],
                  const Divider(height: 28),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              '视频硬件解码策略（hwdec）',
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              _hardwareDecodeMode.subtitle,
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 16),
                      PopupMenuButton<HardwareDecodeMode>(
                        tooltip: '选择硬件解码策略',
                        onSelected: (value) {
                          setState(() => _hardwareDecodeMode = value);
                        },
                        itemBuilder: (context) => [
                          for (final mode in HardwareDecodeMode.values)
                            BangumiPopupItem<HardwareDecodeMode>(
                              value: mode,
                              label: mode.label,
                              checked: _hardwareDecodeMode == mode,
                              leadingIcon: Icons.memory_rounded,
                            ),
                        ],
                        child: BangumiDropdownPill(
                          label: _hardwareDecodeMode.label,
                          icon: Icons.memory_rounded,
                          highlighted:
                              _hardwareDecodeMode != HardwareDecodeMode.autoSafe,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    alignment: WrapAlignment.end,
                    children: [
                      OutlinedButton.icon(
                        onPressed: enhancementAsync.isLoading
                            ? null
                            : () => _saveEnhancementConfig(
                                  resetToDefault: true,
                                ),
                        icon: const Icon(Icons.restart_alt_rounded, size: 18),
                        label: const Text('恢复默认（全部关闭）'),
                      ),
                      FilledButton.icon(
                        onPressed: enhancementAsync.isLoading
                            ? null
                            : _saveEnhancementConfig,
                        icon: const Icon(Icons.save_outlined),
                        label: const Text('保存画质配置'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );

    final playbackAndScreenshotCard = Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.tune_rounded),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          '播放体验与截图',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('播完自动连播下一集'),
                    subtitle: const Text(
                      '临近当前集结尾时弹出切集卡片，播完后自动进入下一集并顶部播报当前集数',
                    ),
                    value: _autoPlayNextEpisode,
                    onChanged: (v) {
                      setState(() => _autoPlayNextEpisode = v);
                      _savePlaybackPreferences();
                    },
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('隐藏控制栏时底部显示细进度条'),
                    subtitle: const Text(
                      '不悬停呼出播放状态栏时，在视频最底边常驻一条极细进度条（不会被截进画面截图）',
                    ),
                    value: _showMiniProgressBar,
                    onChanged: (v) {
                      setState(() => _showMiniProgressBar = v);
                      _savePlaybackPreferences();
                    },
                  ),
                  const Divider(height: 24),
                  Text(
                    '快进快退步长与长按倍速',
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '单击 ${shortcuts.bindingOf(AppShortcutAction.seekBackward).formatDisplayLabel()} / ${shortcuts.bindingOf(AppShortcutAction.seekForward).formatDisplayLabel()} 执行小跳；${shortcuts.bindingOf(AppShortcutAction.seekLargeBackward).formatDisplayLabel()} / ${shortcuts.bindingOf(AppShortcutAction.seekLargeForward).formatDisplayLabel()} 执行大跳（跳 OP）；按住 ${shortcuts.bindingOf(AppShortcutAction.seekForward).formatDisplayLabel()} 临时倍速快进，松手自动恢复原速。',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 14),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            TextField(
                              key: const Key('settings_small_seek_field'),
                              controller: _smallSeekController,
                              keyboardType: TextInputType.number,
                              inputFormatters: [
                                FilteringTextInputFormatter.digitsOnly,
                              ],
                              decoration: const InputDecoration(
                                labelText: '小跳时长（秒）',
                                helperText: '范围 1 ~ 60 秒（默认 5 秒）',
                                suffixText: '秒',
                                border: OutlineInputBorder(),
                                isDense: true,
                              ),
                              onSubmitted: (_) => _savePlaybackPreferences(),
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: [
                                for (final sec in const [3, 5, 10, 15])
                                  ChoiceChip(
                                    label: Text('${sec}s'),
                                    selected: _smallSeekSeconds == sec,
                                    visualDensity: VisualDensity.compact,
                                    onSelected: (_) {
                                      setState(() {
                                        _smallSeekSeconds = sec;
                                        _smallSeekController.text = '$sec';
                                      });
                                      _savePlaybackPreferences(
                                        toastMessage: '小跳时长已设为 $sec 秒',
                                      );
                                    },
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            TextField(
                              key: const Key('settings_large_seek_field'),
                              controller: _largeSeekController,
                              keyboardType: TextInputType.number,
                              inputFormatters: [
                                FilteringTextInputFormatter.digitsOnly,
                              ],
                              decoration: const InputDecoration(
                                labelText: '大跳 / 跳 OP 时长（秒）',
                                helperText: '范围 10 ~ 300 秒（默认 85 秒）',
                                suffixText: '秒',
                                border: OutlineInputBorder(),
                                isDense: true,
                              ),
                              onSubmitted: (_) => _savePlaybackPreferences(),
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: [
                                for (final sec in const [30, 60, 85, 90, 120])
                                  ChoiceChip(
                                    label: Text('${sec}s'),
                                    selected: _largeSeekSeconds == sec,
                                    visualDensity: VisualDensity.compact,
                                    onSelected: (_) {
                                      setState(() {
                                        _largeSeekSeconds = sec;
                                        _largeSeekController.text = '$sec';
                                      });
                                      _savePlaybackPreferences(
                                        toastMessage: '大跳时长已设为 $sec 秒',
                                      );
                                    },
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      const Text(
                        '长按右键临时快进倍速',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            for (final rate in PlaybackPreferencesConfig
                                .holdSpeedRateOptions)
                              ChoiceChip(
                                label: Text('${rate}x'),
                                selected: (_holdSpeedRate - rate).abs() < 0.01,
                                visualDensity: VisualDensity.compact,
                                onSelected: (_) {
                                  setState(() => _holdSpeedRate = rate);
                                  _savePlaybackPreferences(
                                    toastMessage: '长按快进倍速已设为 ${rate}x',
                                  );
                                },
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    children: [
                      FilledButton.icon(
                        onPressed: _savePlaybackPreferences,
                        icon: const Icon(Icons.save_outlined, size: 18),
                        label: const Text('保存跳转时长'),
                      ),
                      OutlinedButton.icon(
                        onPressed: () =>
                            _savePlaybackPreferences(resetSeekAndSpeed: true),
                        icon: const Icon(Icons.restart_alt_rounded, size: 18),
                        label: const Text('恢复默认（5s / 85s / 3.0x）'),
                      ),
                    ],
                  ),
                  const Divider(height: 24),
                  Text(
                    '截图保存目录与路径命名模板',
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '支持使用 / 划分子文件夹（默认按番剧分目录）；空参数（如未关联 Bangumi ID 或原画直出）会自动折叠多余分隔符。快捷键 $cleanShotKey 纯净无弹幕 / $fullShotKey 完整含弹幕。',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _screenshotDirController,
                    onChanged: (_) => setState(() {}),
                    decoration: const InputDecoration(
                      labelText:
                          '截图保存根目录（留空则默认存入系统图片目录 Pictures/BangumiPlayer）',
                      hintText: '支持自定义绝对路径，例如 /Users/name/Pictures/AnimeShots',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      for (final preset
                          in VideoScreenshotService.templatePresets)
                        ChoiceChip(
                          label: Text(preset.label),
                          selected:
                              _screenshotTemplateController.text.trim() ==
                                  preset.template,
                          visualDensity: VisualDensity.compact,
                          onSelected: (_) {
                            setState(() {
                              _screenshotTemplateController.text =
                                  preset.template;
                            });
                          },
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    key: const Key('settings_screenshot_template_field'),
                    controller: _screenshotTemplateController,
                    onChanged: (_) => setState(() {}),
                    onSubmitted: (_) => _savePlaybackPreferences(),
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 12.5,
                    ),
                    decoration: const InputDecoration(
                      labelText: '子目录与文件命名模板',
                      hintText:
                          PlaybackPreferencesConfig.defaultScreenshotPathTemplate,
                      suffixText: '.png',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    '点击参数即可插入到当前光标位置：',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final item in VideoScreenshotService.templateTokens)
                        Tooltip(
                          message: '${item.label}（示例：${item.example}）',
                          waitDuration: const Duration(milliseconds: 300),
                          child: ActionChip(
                            label: Text(
                              '${item.token} ${item.label}',
                              style: const TextStyle(fontSize: 11.5),
                            ),
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 4,
                              vertical: 0,
                            ),
                            onPressed: () => _insertScreenshotToken(item.token),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Container(
                    key: const Key('settings_screenshot_template_preview'),
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: BangumiTheme.sakuraSoft.withValues(alpha: 0.45),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: BangumiTheme.sakuraBorder),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(
                              Icons.preview_rounded,
                              size: 15,
                              color: BangumiTheme.primaryPink,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              '实时路径预览',
                              style: Theme.of(context)
                                  .textTheme
                                  .labelMedium
                                  ?.copyWith(
                                    color: BangumiTheme.onSakuraDark,
                                    fontWeight: FontWeight.w700,
                                  ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          '纯净超分：${VideoScreenshotService.buildPreviewPath(template: _screenshotTemplateController.text, customRootDirectory: _screenshotDirController.text, mode: VideoScreenshotMode.cleanVideo)}',
                          style: const TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 11.5,
                            color: Color(0xFF3A282C),
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          '含弹幕：　${VideoScreenshotService.buildPreviewPath(template: _screenshotTemplateController.text, customRootDirectory: _screenshotDirController.text, mode: VideoScreenshotMode.withDanmaku)}',
                          style: const TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 11.5,
                            color: Color(0xFF6B555A),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    children: [
                      FilledButton.icon(
                        onPressed: _savePlaybackPreferences,
                        icon: const Icon(Icons.save_outlined, size: 18),
                        label: const Text('保存截图配置'),
                      ),
                      OutlinedButton.icon(
                        onPressed: _openScreenshotDir,
                        icon: const Icon(Icons.folder_open_rounded, size: 18),
                        label: const Text('打开截图目录'),
                      ),
                      OutlinedButton(
                        onPressed: () => _savePlaybackPreferences(
                          resetScreenshotDir: true,
                          resetScreenshotTemplate: true,
                        ),
                        child: const Text('恢复默认目录与模板'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );

    final danmakuFilterCard = Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.filter_alt_outlined),
                const SizedBox(width: 10),
                Text(
                  '弹幕文本与屏蔽规则',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ],
            ),
            const SizedBox(height: 8),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text(
                '繁体弹幕本地转简体',
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
              subtitle: const Text(
                '基于本地 OpenCC 词库实时将巴哈姆特、Animeko 等来源及本地弹幕中的繁体中文转为简体，切换立即生效',
              ),
              value: danmakuCfg.convertToSimplified,
              onChanged: (_) => ref
                  .read(danmakuControllerProvider.notifier)
                  .toggleConvertToSimplified(),
            ),
            const Divider(height: 20),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        '弹幕过滤与剧透屏蔽规则',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        [
                          '已启用 ${danmakuCfg.activeBlockRuleCount} 条关键词/正则规则',
                          if (danmakuCfg.hideColor) '已屏蔽彩色弹幕',
                          if (danmakuCfg.hideTop) '已屏蔽顶部',
                          if (danmakuCfg.hideBottom) '已屏蔽底部',
                          if (danmakuCfg.hideScroll) '已屏蔽滚动',
                        ].join(' · '),
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                FilledButton.tonalIcon(
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (_) => const DanmakuFilterDialog(),
                  ),
                  icon: const Icon(Icons.filter_alt_outlined, size: 18),
                  label: const Text('管理过滤规则'),
                ),
              ],
            ),
          ],
        ),
      ),
    );

    Widget buildTabLabel({
      required IconData icon,
      required String label,
      bool showDot = false,
    }) {
      return Tab(
        height: 44,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 17),
            const SizedBox(width: 6),
            Text(label),
            if (showDot) ...[
              const SizedBox(width: 6),
              Container(
                width: 7,
                height: 7,
                decoration: const BoxDecoration(
                  color: BangumiTheme.primaryPink,
                  shape: BoxShape.circle,
                ),
              ),
            ],
          ],
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('设置'),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(48),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Container(
              width: double.infinity,
              decoration: const BoxDecoration(
                border: Border(
                  bottom: BorderSide(color: BangumiTheme.divider),
                ),
              ),
              child: TabBar(
                controller: _tabController,
                isScrollable: true,
                tabAlignment: TabAlignment.start,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                dividerColor: Colors.transparent,
                indicatorSize: TabBarIndicatorSize.tab,
                indicatorWeight: 2.5,
                indicatorColor: BangumiTheme.primaryPink,
                labelColor: BangumiTheme.primaryPink,
                unselectedLabelColor: const Color(0xFF6B595D),
                labelStyle: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                ),
                unselectedLabelStyle: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w500,
                ),
                tabs: [
                  buildTabLabel(icon: Icons.sync_rounded, label: 'Bangumi'),
                  buildTabLabel(icon: Icons.subtitles_outlined, label: '弹幕'),
                  buildTabLabel(icon: Icons.tune_rounded, label: '播放与画质'),
                  buildTabLabel(
                    icon: Icons.keyboard_alt_outlined,
                    label: '快捷键',
                  ),
                  buildTabLabel(
                    icon: Icons.system_update_alt_rounded,
                    label: '关于与更新',
                    showDot: hasActionableUpdate,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: [
          // 1. Bangumi 同步与接口
          _KeepAliveTabBody(
            child: ListView(
              padding: const EdgeInsets.all(24),
              children: [bangumiCard],
            ),
          ),
          // 2. 弹幕源与过滤规则
          _KeepAliveTabBody(
            child: ListView(
              padding: const EdgeInsets.all(24),
              children: [
                dandanApiCard,
                const SizedBox(height: 16),
                danmakuFilterCard,
              ],
            ),
          ),
          // 3. 播放体验、截图与画质增强
          _KeepAliveTabBody(
            child: ListView(
              padding: const EdgeInsets.all(24),
              children: [
                playbackAndScreenshotCard,
                const SizedBox(height: 16),
                enhancementCard,
              ],
            ),
          ),
          // 4. 快捷键与鼠标手势（直接嵌入可录制自定义视图）
          const _KeepAliveTabBody(
            child: ShortcutsSettingsBody(showInlineResetAll: true),
          ),
          // 5. 应用版本、自动更新与关于
          _KeepAliveTabBody(
            child: ListView(
              padding: const EdgeInsets.all(24),
              children: [
                _buildAppUpdateCard(context),
                const SizedBox(height: 8),
                const ListTile(
                  dense: true,
                  leading: Icon(Icons.info_outline_rounded, size: 18),
                  title: Text(
                    AppConstants.bangumiUserAgent,
                    style: TextStyle(fontSize: 12),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _KeepAliveTabBody extends StatefulWidget {
  const _KeepAliveTabBody({required this.child});

  final Widget child;

  @override
  State<_KeepAliveTabBody> createState() => _KeepAliveTabBodyState();
}

class _KeepAliveTabBodyState extends State<_KeepAliveTabBody>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}
