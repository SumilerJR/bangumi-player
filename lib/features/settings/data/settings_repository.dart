import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/network/dandan_auth_interceptor.dart';
import '../../../core/player/player_engine.dart';
import '../../danmaku/domain/danmaku_models.dart';

class SettingsKeys {
  const SettingsKeys._();

  static const dandanAppId = 'dandan_app_id';
  static const dandanAppSecret = 'dandan_app_secret';
  static const dandanProxyUrl = 'dandan_proxy_url';
  static const dandanSkipSignatureOnProxy = 'dandan_skip_signature_on_proxy';

  static const bangumiPat = 'bangumi_pat';
  static const syncThreshold = 'bangumi_sync_threshold';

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
  });

  final String personalAccessToken;
  final double syncThreshold;

  bool get hasToken => personalAccessToken.trim().isNotEmpty;
}

/// 播放器通用体验偏好（截图保存目录与播完自动连播下一集开关），异步落盘至独立 JSON 文件。
class PlaybackPreferencesConfig {
  const PlaybackPreferencesConfig({
    this.screenshotDirectory = '',
    this.autoPlayNextEpisode = true,
  });

  /// 自定义截图保存目录；为空时自动解析系统默认图片目录（`Pictures/BangumiPlayer`）。
  final String screenshotDirectory;

  /// 当前集播放完毕后是否自动连播下一集（默认开启）。
  final bool autoPlayNextEpisode;

  PlaybackPreferencesConfig copyWith({
    String? screenshotDirectory,
    bool? autoPlayNextEpisode,
  }) {
    return PlaybackPreferencesConfig(
      screenshotDirectory: screenshotDirectory ?? this.screenshotDirectory,
      autoPlayNextEpisode: autoPlayNextEpisode ?? this.autoPlayNextEpisode,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PlaybackPreferencesConfig &&
          other.screenshotDirectory == screenshotDirectory &&
          other.autoPlayNextEpisode == autoPlayNextEpisode;

  @override
  int get hashCode => Object.hash(screenshotDirectory, autoPlayNextEpisode);
}

class SettingsRepository {
  SettingsRepository({
    FlutterSecureStorage? storage,
    Future<Directory> Function()? supportDirProvider,
  })  : _storage = storage ??
            const FlutterSecureStorage(
              // macOS 默认的 Data Protection Keychain 要求付费开发者证书与
              // keychain-access-groups 签名权限，本地开源构建会触发 OSStatus -34018 写入失败；
              // 关闭 usesDataProtectionKeychain 改用传统登录钥匙串。
              mOptions: MacOsOptions(
                accountName: 'bangumi_player',
                usesDataProtectionKeychain: false,
              ),
            ),
        _supportDirProvider =
            supportDirProvider ?? getApplicationSupportDirectory;

  final FlutterSecureStorage _storage;
  final Future<Directory> Function() _supportDirProvider;

  Future<File> _fallbackFile() async {
    final dir = await _supportDirProvider();
    if (!dir.existsSync()) {
      await dir.create(recursive: true);
    }
    return File(p.join(dir.path, 'local_credentials.json'));
  }

  Future<Map<String, String>> _readFallbackMap() async {
    try {
      final file = await _fallbackFile();
      if (!file.existsSync()) return <String, String>{};
      final raw = await file.readAsString();
      if (raw.trim().isEmpty) return <String, String>{};
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        return {
          for (final entry in decoded.entries)
            if (entry.key is String && entry.value is String)
              entry.key as String: entry.value as String,
        };
      }
    } catch (_) {
      // Fallback file损坏时忽略并返回空映射。
    }
    return <String, String>{};
  }

  Future<void> _writeFallbackValue(String key, String value) async {
    final file = await _fallbackFile();
    final map = await _readFallbackMap();
    map[key] = value;
    await file.writeAsString(jsonEncode(map), flush: true);
    if (!Platform.isWindows) {
      // 仅限当前系统用户读写（0600）。
      try {
        await Process.run('chmod', ['600', file.path]);
      } catch (_) {}
    }
  }

  Future<String?> _readValue(String key) async {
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

  Future<void> _writeValue(String key, String value) async {
    var wroteToKeychain = false;
    try {
      await _storage.write(key: key, value: value);
      final verify = await _storage.read(key: key);
      wroteToKeychain = (verify == value);
    } on PlatformException {
      wroteToKeychain = false;
    } on MissingPluginException {
      wroteToKeychain = false;
    }

    // 若钥匙串因未签名权限（如 -34018）或锁定未能落盘，回退写入 0600 权限的应用支持目录文件；
    // 若本地回退文件已存在或处于 macOS 开发环境，同步更新避免旧值残留或重编译 CDHash 变化。
    final fallbackExists = (await _fallbackFile()).existsSync();
    if (!wroteToKeychain || Platform.isMacOS || fallbackExists) {
      await _writeFallbackValue(key, value);
    }
  }

  Future<DandanAuthConfig> loadDandanAuthConfig() async {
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
    await _writeValue(SettingsKeys.dandanAppId, config.appId.trim());
    await _writeValue(SettingsKeys.dandanAppSecret, config.appSecret.trim());
    await _writeValue(
      SettingsKeys.dandanProxyUrl,
      config.customProxyUrl.trim(),
    );
    await _writeValue(
      SettingsKeys.dandanSkipSignatureOnProxy,
      config.skipSignatureWhenUsingProxy.toString(),
    );
  }

  Future<String> loadBangumiToken() async {
    return (await _readValue(SettingsKeys.bangumiPat)) ?? '';
  }

  Future<BangumiSettingsConfig> loadBangumiConfig() async {
    final token = await loadBangumiToken();
    final thresholdRaw = await _readValue(SettingsKeys.syncThreshold);
    final threshold =
        double.tryParse(thresholdRaw ?? '') ?? AppConstants.defaultSyncThreshold;
    return BangumiSettingsConfig(
      personalAccessToken: token,
      syncThreshold: threshold.clamp(0.5, 0.98),
    );
  }

  Future<void> saveBangumiConfig(BangumiSettingsConfig config) async {
    await _writeValue(
      SettingsKeys.bangumiPat,
      config.personalAccessToken.trim(),
    );
    await _writeValue(
      SettingsKeys.syncThreshold,
      config.syncThreshold.clamp(0.5, 0.98).toStringAsFixed(2),
    );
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

  /// 截图目录与自动连播开关持久化。
  Future<PlaybackPreferencesConfig> loadPlaybackPreferences() async {
    try {
      final file = await _playbackPreferencesFile();
      if (!file.existsSync()) return const PlaybackPreferencesConfig();
      final raw = await file.readAsString();
      if (raw.trim().isEmpty) return const PlaybackPreferencesConfig();
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        return PlaybackPreferencesConfig(
          screenshotDirectory:
              (decoded['screenshotDirectory'] as String?)?.trim() ?? '',
          autoPlayNextEpisode: decoded['autoPlayNextEpisode'] != false,
        );
      }
    } catch (_) {}
    return const PlaybackPreferencesConfig();
  }

  Future<void> savePlaybackPreferences(PlaybackPreferencesConfig config) async {
    try {
      final file = await _playbackPreferencesFile();
      final payload = <String, Object>{
        'screenshotDirectory': config.screenshotDirectory.trim(),
        'autoPlayNextEpisode': config.autoPlayNextEpisode,
      };
      await file.writeAsString(jsonEncode(payload), flush: true);
    } catch (_) {}
  }
}

final settingsRepositoryProvider = Provider<SettingsRepository>((ref) {
  return SettingsRepository();
});
