import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/network/dandan_auth_interceptor.dart';
import '../../../core/player/player_engine.dart';
import '../../../core/player/video_screenshot_service.dart';
import '../../bangumi/domain/bangumi_models.dart';
import '../../danmaku/domain/danmaku_models.dart';
import '../domain/app_shortcuts.dart';

class SettingsKeys {
  const SettingsKeys._();

  static const dandanAppId = 'dandan_app_id';
  static const dandanAppSecret = 'dandan_app_secret';
  static const dandanProxyUrl = 'dandan_proxy_url';
  static const dandanSkipSignatureOnProxy = 'dandan_skip_signature_on_proxy';

  static const bangumiPat = 'bangumi_pat';
  static const syncThreshold = 'bangumi_sync_threshold';
  static const bangumiApiMode = 'bangumi_api_mode';

  static const videoShaderPreset = 'video_shader_preset';
  static const videoInterpolationMode = 'video_interpolation_mode';
  static const videoHwdecMode = 'video_hwdec_mode';
  static const videoVapourSynthPath = 'video_vapoursynth_path';
}

class VideoEnhancementConfig {
  const VideoEnhancementConfig({
    this.shaderPreset = ShaderPreset.off,
    this.interpolationMode = InterpolationMode.off,
    this.hardwareDecodeMode = HardwareDecodeMode.autoSafe,
    this.vapourSynthScriptPath = '',
  });

  final ShaderPreset shaderPreset;
  final InterpolationMode interpolationMode;
  final HardwareDecodeMode hardwareDecodeMode;
  final String vapourSynthScriptPath;

  VideoEnhancementConfig copyWith({
    ShaderPreset? shaderPreset,
    InterpolationMode? interpolationMode,
    HardwareDecodeMode? hardwareDecodeMode,
    String? vapourSynthScriptPath,
  }) {
    return VideoEnhancementConfig(
      shaderPreset: shaderPreset ?? this.shaderPreset,
      interpolationMode: interpolationMode ?? this.interpolationMode,
      hardwareDecodeMode: hardwareDecodeMode ?? this.hardwareDecodeMode,
      vapourSynthScriptPath:
          vapourSynthScriptPath ?? this.vapourSynthScriptPath,
    );
  }
}

class BangumiSettingsConfig {
  const BangumiSettingsConfig({
    this.personalAccessToken = '',
    this.syncThreshold = AppConstants.defaultSyncThreshold,
    this.apiMode = BangumiApiMode.v0,
  });

  final String personalAccessToken;
  final double syncThreshold;
  final BangumiApiMode apiMode;

  bool get hasToken => personalAccessToken.trim().isNotEmpty;

  BangumiSettingsConfig copyWith({
    String? personalAccessToken,
    double? syncThreshold,
    BangumiApiMode? apiMode,
  }) {
    return BangumiSettingsConfig(
      personalAccessToken: personalAccessToken ?? this.personalAccessToken,
      syncThreshold: syncThreshold ?? this.syncThreshold,
      apiMode: apiMode ?? this.apiMode,
    );
  }
}

/// 播放器通用体验偏好（截图目录、自动连播、底部细进度条、大小跳步长与长按快进倍速），异步落盘至独立 JSON 文件。
class PlaybackPreferencesConfig {
  const PlaybackPreferencesConfig({
    this.screenshotDirectory = '',
    this.screenshotPathTemplate = VideoScreenshotService.defaultPathTemplate,
    this.autoPlayNextEpisode = true,
    this.showMiniProgressBar = true,
    this.smallSeekSeconds = defaultSmallSeekSeconds,
    this.largeSeekSeconds = defaultLargeSeekSeconds,
    this.holdSpeedRate = defaultHoldSpeedRate,
  });

  static const String defaultScreenshotPathTemplate =
      VideoScreenshotService.defaultPathTemplate;

  static const int defaultSmallSeekSeconds = 5;
  static const int minSmallSeekSeconds = 1;
  static const int maxSmallSeekSeconds = 60;

  static const int defaultLargeSeekSeconds = 85;
  static const int minLargeSeekSeconds = 10;
  static const int maxLargeSeekSeconds = 300;

  static const double defaultHoldSpeedRate = 3.0;
  static const List<double> holdSpeedRateOptions = [2.0, 2.5, 3.0, 4.0, 5.0];

  /// 自定义截图保存目录；为空时自动解析系统默认图片目录（`Pictures/BangumiPlayer`）。
  final String screenshotDirectory;

  /// 截图子目录与文件命名模板（支持 `/` 分层及 `{title}` / `{subject_id}` / `{ep}` 等占位符）。
  final String screenshotPathTemplate;

  /// 当前集播放完毕后是否自动连播下一集（默认开启）。
  final bool autoPlayNextEpisode;

  /// 隐藏播放操作栏时，是否在画面最底边常驻显示一条细进度条（默认开启）。
  final bool showMiniProgressBar;

  /// 单击快退/快进的小跳步长（秒，默认 5 秒）。
  final int smallSeekSeconds;

  /// 大跳快退/快进（跳 OP）步长（秒，默认 85 秒）。
  final int largeSeekSeconds;

  /// 长按右键临时快进倍率（默认 3.0x，松手后恢复原始播放倍速）。
  final double holdSpeedRate;

  static int clampSmallSeek(int seconds) =>
      seconds.clamp(minSmallSeekSeconds, maxSmallSeekSeconds);

  static int clampLargeSeek(int seconds) =>
      seconds.clamp(minLargeSeekSeconds, maxLargeSeekSeconds);

  static double clampHoldSpeedRate(double rate) {
    if (!rate.isFinite) return defaultHoldSpeedRate;
    return rate.clamp(1.5, 5.0);
  }

  PlaybackPreferencesConfig copyWith({
    String? screenshotDirectory,
    String? screenshotPathTemplate,
    bool? autoPlayNextEpisode,
    bool? showMiniProgressBar,
    int? smallSeekSeconds,
    int? largeSeekSeconds,
    double? holdSpeedRate,
  }) {
    return PlaybackPreferencesConfig(
      screenshotDirectory: screenshotDirectory ?? this.screenshotDirectory,
      screenshotPathTemplate:
          screenshotPathTemplate ?? this.screenshotPathTemplate,
      autoPlayNextEpisode: autoPlayNextEpisode ?? this.autoPlayNextEpisode,
      showMiniProgressBar: showMiniProgressBar ?? this.showMiniProgressBar,
      smallSeekSeconds: smallSeekSeconds != null
          ? clampSmallSeek(smallSeekSeconds)
          : this.smallSeekSeconds,
      largeSeekSeconds: largeSeekSeconds != null
          ? clampLargeSeek(largeSeekSeconds)
          : this.largeSeekSeconds,
      holdSpeedRate: holdSpeedRate != null
          ? clampHoldSpeedRate(holdSpeedRate)
          : this.holdSpeedRate,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PlaybackPreferencesConfig &&
          other.screenshotDirectory == screenshotDirectory &&
          other.screenshotPathTemplate == screenshotPathTemplate &&
          other.autoPlayNextEpisode == autoPlayNextEpisode &&
          other.showMiniProgressBar == showMiniProgressBar &&
          other.smallSeekSeconds == smallSeekSeconds &&
          other.largeSeekSeconds == largeSeekSeconds &&
          other.holdSpeedRate == holdSpeedRate;

  @override
  int get hashCode => Object.hash(
        screenshotDirectory,
        screenshotPathTemplate,
        autoPlayNextEpisode,
        showMiniProgressBar,
        smallSeekSeconds,
        largeSeekSeconds,
        holdSpeedRate,
      );
}

class SettingsRepository {
  SettingsRepository({
    FlutterSecureStorage? storage,
    Future<Directory> Function()? supportDirProvider,
    bool? useLocalFileOnly,
  })  : _storage = storage ??
            const FlutterSecureStorage(
              mOptions: MacOsOptions(
                accountName: 'bangumi_player',
                usesDataProtectionKeychain: false,
              ),
            ),
        _supportDirProvider =
            supportDirProvider ?? getApplicationSupportDirectory,
        // macOS 开源分发版未接入付费开发者签名，每次编译或自动更新都会变更 Mach-O CDHash；
        // 传统登录钥匙串会在每次启动/读取每个键时反复弹出系统密码授权框。
        // 因此 macOS 默认直接读写应用支持目录下仅当前用户可读写的 0600 私有文件
        // `local_credentials.json`（历史版本已同步落盘该文件，零数据丢失、零钥匙串弹窗）。
        _useLocalFileOnly =
            useLocalFileOnly ?? (Platform.isMacOS && storage == null);

  final FlutterSecureStorage _storage;
  final Future<Directory> Function() _supportDirProvider;
  final bool _useLocalFileOnly;

  /// 本地凭据文件内存缓存（首次读取或写入后常驻内存，避免每次网络请求拦截器重复读盘）。
  Map<String, String>? _fallbackMapCache;

  /// 当前实例是否跳过系统钥匙串，仅使用 0600 权限本地私有文件存储凭据。
  bool get usesLocalFileOnly => _useLocalFileOnly;

  @visibleForTesting
  void clearMemoryCache() {
    _fallbackMapCache = null;
  }

  Future<File> _fallbackFile() async {
    final dir = await _supportDirProvider();
    if (!dir.existsSync()) {
      await dir.create(recursive: true);
    }
    return File(p.join(dir.path, 'local_credentials.json'));
  }

  Future<Map<String, String>> _readFallbackMap() async {
    final cached = _fallbackMapCache;
    if (cached != null) {
      return Map<String, String>.from(cached);
    }
    try {
      final file = await _fallbackFile();
      if (!file.existsSync()) {
        _fallbackMapCache = const <String, String>{};
        return <String, String>{};
      }
      final raw = await file.readAsString();
      if (raw.trim().isEmpty) {
        _fallbackMapCache = const <String, String>{};
        return <String, String>{};
      }
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        final parsed = {
          for (final entry in decoded.entries)
            if (entry.key is String && entry.value is String)
              entry.key as String: entry.value as String,
        };
        _fallbackMapCache = Map<String, String>.unmodifiable(parsed);
        return parsed;
      }
    } catch (_) {
      // Fallback file损坏时忽略并返回空映射，不缓存以便后续可恢复。
    }
    return <String, String>{};
  }

  Future<void> _writeFallbackValues(Map<String, String> entries) async {
    final file = await _fallbackFile();
    final map = await _readFallbackMap();
    map.addAll(entries);
    await file.writeAsString(jsonEncode(map), flush: true);
    _fallbackMapCache = Map<String, String>.unmodifiable(map);
    if (!Platform.isWindows) {
      // 仅限当前系统用户读写（0600）。
      try {
        await Process.run('chmod', ['600', file.path]);
      } catch (_) {}
    }
  }

  Future<String?> _readValue(String key) async {
    if (_useLocalFileOnly) {
      final fallback = await _readFallbackMap();
      return fallback[key];
    }
    try {
      final val = await _storage.read(key: key);
      if (val != null && val.isNotEmpty) {
        return val;
      }
      final fallback = await _readFallbackMap();
      return fallback[key] ?? val;
    } on PlatformException {
      final fallback = await _readFallbackMap();
      return fallback[key];
    } on MissingPluginException {
      final fallback = await _readFallbackMap();
      return fallback[key];
    }
  }

  Future<void> _writeValues(Map<String, String> entries) async {
    if (_useLocalFileOnly) {
      await _writeFallbackValues(entries);
      return;
    }

    var allWroteToKeychain = true;
    for (final entry in entries.entries) {
      var wroteToKeychain = false;
      try {
        await _storage.write(key: entry.key, value: entry.value);
        final verify = await _storage.read(key: entry.key);
        wroteToKeychain = (verify == entry.value);
      } on PlatformException {
        wroteToKeychain = false;
      } on MissingPluginException {
        wroteToKeychain = false;
      }
      if (!wroteToKeychain) allWroteToKeychain = false;
    }

    // 若钥匙串因权限或锁定未能落盘，或本地回退文件已存在，同步更新 0600 私有文件避免旧值残留。
    final fallbackExists = (await _fallbackFile()).existsSync();
    if (!allWroteToKeychain || Platform.isMacOS || fallbackExists) {
      await _writeFallbackValues(entries);
    }
  }

  Future<DandanAuthConfig> loadDandanAuthConfig() async {
    if (_useLocalFileOnly) {
      final map = await _readFallbackMap();
      final skipRaw = map[SettingsKeys.dandanSkipSignatureOnProxy];
      return DandanAuthConfig(
        appId: map[SettingsKeys.dandanAppId] ?? '',
        appSecret: map[SettingsKeys.dandanAppSecret] ?? '',
        customProxyUrl: map[SettingsKeys.dandanProxyUrl] ?? '',
        skipSignatureWhenUsingProxy: skipRaw == null ? true : skipRaw == 'true',
      );
    }

    final appId = await _readValue(SettingsKeys.dandanAppId) ?? '';
    final appSecret = await _readValue(SettingsKeys.dandanAppSecret) ?? '';
    final proxyUrl = await _readValue(SettingsKeys.dandanProxyUrl) ?? '';
    final skipRaw = await _readValue(SettingsKeys.dandanSkipSignatureOnProxy);
    final skipSignature = skipRaw == null ? true : skipRaw == 'true';

    return DandanAuthConfig(
      appId: appId,
      appSecret: appSecret,
      customProxyUrl: proxyUrl,
      skipSignatureWhenUsingProxy: skipSignature,
    );
  }

  Future<void> saveDandanAuthConfig(DandanAuthConfig config) async {
    await _writeValues({
      SettingsKeys.dandanAppId: config.appId.trim(),
      SettingsKeys.dandanAppSecret: config.appSecret.trim(),
      SettingsKeys.dandanProxyUrl: config.customProxyUrl.trim(),
      SettingsKeys.dandanSkipSignatureOnProxy:
          config.skipSignatureWhenUsingProxy.toString(),
    });
  }

  Future<String> loadBangumiToken() async {
    return (await _readValue(SettingsKeys.bangumiPat)) ?? '';
  }

  Future<BangumiSettingsConfig> loadBangumiConfig() async {
    if (_useLocalFileOnly) {
      final map = await _readFallbackMap();
      final token = map[SettingsKeys.bangumiPat] ?? '';
      final threshold =
          double.tryParse(map[SettingsKeys.syncThreshold] ?? '') ??
              AppConstants.defaultSyncThreshold;
      final apiMode = BangumiApiMode.fromString(
        map[SettingsKeys.bangumiApiMode],
      );
      return BangumiSettingsConfig(
        personalAccessToken: token,
        syncThreshold: threshold.clamp(0.5, 0.98),
        apiMode: apiMode,
      );
    }

    final token = await loadBangumiToken();
    final thresholdRaw = await _readValue(SettingsKeys.syncThreshold);
    final threshold =
        double.tryParse(thresholdRaw ?? '') ?? AppConstants.defaultSyncThreshold;
    final apiMode = BangumiApiMode.fromString(
      await _readValue(SettingsKeys.bangumiApiMode),
    );
    return BangumiSettingsConfig(
      personalAccessToken: token,
      syncThreshold: threshold.clamp(0.5, 0.98),
      apiMode: apiMode,
    );
  }

  Future<void> saveBangumiConfig(BangumiSettingsConfig config) async {
    await _writeValues({
      SettingsKeys.bangumiPat: config.personalAccessToken.trim(),
      SettingsKeys.syncThreshold:
          config.syncThreshold.clamp(0.5, 0.98).toStringAsFixed(2),
      SettingsKeys.bangumiApiMode: config.apiMode.storageValue,
    });
  }

  Future<File> _videoEnhancementFile() async {
    final dir = await _supportDirProvider();
    if (!dir.existsSync()) {
      await dir.create(recursive: true);
    }
    return File(p.join(dir.path, 'video_enhancement.json'));
  }

  /// 画质增强偏好属于非敏感 UI 配置，直接异步读写独立 JSON 文件：
  /// 彻底避免播放中点击热切换时触发 macOS 钥匙串 `SecItemCopyMatching` IPC 与 `chmod` 子进程阻塞主线程。
  Future<VideoEnhancementConfig> loadVideoEnhancementConfig() async {
    String? shaderRaw;
    String? interpRaw;
    String? hwdecRaw;
    String vpyPath = '';

    try {
      final file = await _videoEnhancementFile();
      if (file.existsSync()) {
        final raw = await file.readAsString();
        if (raw.trim().isNotEmpty) {
          final decoded = jsonDecode(raw);
          if (decoded is Map) {
            shaderRaw = decoded[SettingsKeys.videoShaderPreset] as String?;
            interpRaw =
                decoded[SettingsKeys.videoInterpolationMode] as String?;
            hwdecRaw = decoded[SettingsKeys.videoHwdecMode] as String?;
            vpyPath =
                (decoded[SettingsKeys.videoVapourSynthPath] as String?) ?? '';
          }
        }
      } else {
        // 兼容迁移旧版曾写入 local_credentials.json 的画质字段（不触发钥匙串 IPC）
        final legacy = await _readFallbackMap();
        shaderRaw = legacy[SettingsKeys.videoShaderPreset];
        interpRaw = legacy[SettingsKeys.videoInterpolationMode];
        hwdecRaw = legacy[SettingsKeys.videoHwdecMode];
        vpyPath = legacy[SettingsKeys.videoVapourSynthPath] ?? '';
      }
    } catch (_) {}

    return VideoEnhancementConfig(
      shaderPreset: ShaderPreset.fromName(shaderRaw),
      interpolationMode: InterpolationMode.fromName(interpRaw),
      hardwareDecodeMode: HardwareDecodeMode.fromName(hwdecRaw),
      vapourSynthScriptPath: vpyPath,
    );
  }

  Future<void> saveVideoEnhancementConfig(VideoEnhancementConfig config) async {
    try {
      final file = await _videoEnhancementFile();
      final payload = <String, String>{
        SettingsKeys.videoShaderPreset: config.shaderPreset.name,
        SettingsKeys.videoInterpolationMode: config.interpolationMode.name,
        SettingsKeys.videoHwdecMode: config.hardwareDecodeMode.name,
        SettingsKeys.videoVapourSynthPath: config.vapourSynthScriptPath.trim(),
      };
      await file.writeAsString(jsonEncode(payload), flush: true);
    } catch (_) {}
  }

  Future<File> _danmakuConfigFile() async {
    final dir = await _supportDirProvider();
    if (!dir.existsSync()) {
      await dir.create(recursive: true);
    }
    return File(p.join(dir.path, 'danmaku_settings.json'));
  }

  /// 弹幕显示样式与过滤规则持久化（独立 JSON 文件，零钥匙串 IPC，播放中热修改零卡顿）。
  Future<DanmakuDisplayConfig> loadDanmakuDisplayConfig() async {
    try {
      final file = await _danmakuConfigFile();
      if (!file.existsSync()) return const DanmakuDisplayConfig();
      final raw = await file.readAsString();
      if (raw.trim().isEmpty) return const DanmakuDisplayConfig();
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        return DanmakuDisplayConfig.fromPersistentJson(decoded);
      }
    } catch (_) {}
    return const DanmakuDisplayConfig();
  }

  Future<void> saveDanmakuDisplayConfig(DanmakuDisplayConfig config) async {
    try {
      final file = await _danmakuConfigFile();
      await file.writeAsString(
        jsonEncode(config.toPersistentJson()),
        flush: true,
      );
    } catch (_) {}
  }

  Future<File> _playbackPreferencesFile() async {
    final dir = await _supportDirProvider();
    if (!dir.existsSync()) {
      await dir.create(recursive: true);
    }
    return File(p.join(dir.path, 'playback_preferences.json'));
  }

  /// 截图目录、自动连播、细进度条、大小跳时长与长按倍速持久化。
  Future<PlaybackPreferencesConfig> loadPlaybackPreferences() async {
    try {
      final file = await _playbackPreferencesFile();
      if (!file.existsSync()) return const PlaybackPreferencesConfig();
      final raw = await file.readAsString();
      if (raw.trim().isEmpty) return const PlaybackPreferencesConfig();
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        final rawSmall = (decoded['smallSeekSeconds'] as num?)?.round();
        final rawLarge = (decoded['largeSeekSeconds'] as num?)?.round();
        final rawHold = (decoded['holdSpeedRate'] as num?)?.toDouble();
        final rawTemplate =
            (decoded['screenshotPathTemplate'] as String?)?.trim() ?? '';
        return PlaybackPreferencesConfig(
          screenshotDirectory:
              (decoded['screenshotDirectory'] as String?)?.trim() ?? '',
          screenshotPathTemplate: rawTemplate.isNotEmpty
              ? rawTemplate
              : PlaybackPreferencesConfig.defaultScreenshotPathTemplate,
          autoPlayNextEpisode: decoded['autoPlayNextEpisode'] != false,
          showMiniProgressBar: decoded['showMiniProgressBar'] != false,
          smallSeekSeconds: rawSmall != null
              ? PlaybackPreferencesConfig.clampSmallSeek(rawSmall)
              : PlaybackPreferencesConfig.defaultSmallSeekSeconds,
          largeSeekSeconds: rawLarge != null
              ? PlaybackPreferencesConfig.clampLargeSeek(rawLarge)
              : PlaybackPreferencesConfig.defaultLargeSeekSeconds,
          holdSpeedRate: rawHold != null
              ? PlaybackPreferencesConfig.clampHoldSpeedRate(rawHold)
              : PlaybackPreferencesConfig.defaultHoldSpeedRate,
        );
      }
    } catch (_) {}
    return const PlaybackPreferencesConfig();
  }

  Future<void> savePlaybackPreferences(PlaybackPreferencesConfig config) async {
    try {
      final file = await _playbackPreferencesFile();
      final rawTemplate = config.screenshotPathTemplate.trim();
      final payload = <String, Object>{
        'screenshotDirectory': config.screenshotDirectory.trim(),
        'screenshotPathTemplate': rawTemplate.isNotEmpty
            ? rawTemplate
            : PlaybackPreferencesConfig.defaultScreenshotPathTemplate,
        'autoPlayNextEpisode': config.autoPlayNextEpisode,
        'showMiniProgressBar': config.showMiniProgressBar,
        'smallSeekSeconds':
            PlaybackPreferencesConfig.clampSmallSeek(config.smallSeekSeconds),
        'largeSeekSeconds':
            PlaybackPreferencesConfig.clampLargeSeek(config.largeSeekSeconds),
        'holdSpeedRate':
            PlaybackPreferencesConfig.clampHoldSpeedRate(config.holdSpeedRate),
      };
      await file.writeAsString(jsonEncode(payload), flush: true);
    } catch (_) {}
  }

  Future<File> _shortcutsFile() async {
    final dir = await _supportDirProvider();
    if (!dir.existsSync()) {
      await dir.create(recursive: true);
    }
    return File(p.join(dir.path, 'shortcuts_config.json'));
  }

  /// 应用全局与播放器快捷键配置持久化（独立 JSON 文件，零钥匙串 IPC）。
  Future<AppShortcutsConfig> loadShortcutsConfig({
    bool? isMacOSOverride,
  }) async {
    try {
      final file = await _shortcutsFile();
      if (!file.existsSync()) {
        return AppShortcutsConfig.defaults(isMacOSOverride: isMacOSOverride);
      }
      final raw = await file.readAsString();
      if (raw.trim().isEmpty) {
        return AppShortcutsConfig.defaults(isMacOSOverride: isMacOSOverride);
      }
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        return AppShortcutsConfig.fromJson(
          decoded,
          isMacOSOverride: isMacOSOverride,
        );
      }
    } catch (_) {}
    return AppShortcutsConfig.defaults(isMacOSOverride: isMacOSOverride);
  }

  Future<void> saveShortcutsConfig(AppShortcutsConfig config) async {
    try {
      final file = await _shortcutsFile();
      await file.writeAsString(jsonEncode(config.toJson()), flush: true);
    } catch (_) {}
  }

  Future<File> _subtitlePreferencesFile() async {
    final dir = await _supportDirProvider();
    if (!dir.existsSync()) {
      await dir.create(recursive: true);
    }
    return File(p.join(dir.path, 'subtitle_preferences.json'));
  }

  /// 按番剧所在目录读取上次记住的字幕开关/轨道偏好（切集与重启应用后自动延续）。
  Future<SubtitleTrackPreference?> loadSubtitlePreferenceForDirectory(
    String directoryPath,
  ) async {
    final normDir = p.normalize(directoryPath);
    try {
      final file = await _subtitlePreferencesFile();
      if (!file.existsSync()) return null;
      final raw = await file.readAsString();
      if (raw.trim().isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      return SubtitleTrackPreference.fromJson(decoded[normDir]);
    } catch (_) {
      return null;
    }
  }

  /// 持久化单个番剧目录的字幕开关/轨道偏好（按最近使用时间最多保留 200 个目录）。
  Future<void> saveSubtitlePreferenceForDirectory(
    String directoryPath,
    SubtitleTrackPreference preference,
  ) async {
    final normDir = p.normalize(directoryPath);
    try {
      final file = await _subtitlePreferencesFile();
      final map = <String, Map<String, Object?>>{};
      if (file.existsSync()) {
        final raw = await file.readAsString();
        if (raw.trim().isNotEmpty) {
          final decoded = jsonDecode(raw);
          if (decoded is Map) {
            for (final entry in decoded.entries) {
              if (entry.key is String && entry.value is Map) {
                map[entry.key as String] = Map<String, Object?>.from(
                  entry.value as Map,
                );
              }
            }
          }
        }
      }
      map[normDir] = {
        ...preference.toJson(),
        'updatedAt': DateTime.now().millisecondsSinceEpoch,
      };
      if (map.length > 200) {
        final sortedKeys = map.keys.toList()
          ..sort((a, b) {
            final ta = (map[a]?['updatedAt'] as num?)?.toInt() ?? 0;
            final tb = (map[b]?['updatedAt'] as num?)?.toInt() ?? 0;
            return tb.compareTo(ta);
          });
        for (final stale in sortedKeys.skip(200)) {
          map.remove(stale);
        }
      }
      await file.writeAsString(jsonEncode(map), flush: true);
    } catch (_) {}
  }
}

final settingsRepositoryProvider = Provider<SettingsRepository>((ref) {
  return SettingsRepository();
});
