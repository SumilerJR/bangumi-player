import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:package_info_plus/package_info_plus.dart';

import '../logging/app_logger.dart';

class AppConstants {
  const AppConstants._();

  static const String appName = 'Bangumi Player';

  /// CI 通过 `--dart-define=APP_VERSION=x.y.z` 注入发布版本。
  static const String _compiledAppVersion = String.fromEnvironment(
    'APP_VERSION',
  );

  // 预发布标识中的纯数字不能补零，构建元数据允许补零。
  static const _preReleaseId = r'(?:0|[1-9]\d*|\d*[A-Za-z-][0-9A-Za-z-]*)';
  static final _versionPattern = RegExp(
    r'^(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)'
    '(?:-$_preReleaseId(?:[.]$_preReleaseId)*)?'
    r'(?:\+[0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*)?$',
  );
  static String? _resolvedVersion = _parseVersion(
    _compiledAppVersion,
    compiled: true,
  );

  /// 请求头可以使用兜底值，判断更新时须区分真实的 0.0.0 和未知版本。
  static String get appVersion => _resolvedVersion ?? '0.0.0';
  static bool get hasResolvedVersion => _resolvedVersion != null;

  static String? _parseVersion(String raw, {bool compiled = false}) {
    if (compiled && raw.isEmpty) return null;
    final version = raw.trim();
    final match = _versionPattern.firstMatch(version);
    // compareSemVer 会把超出 int 范围的版本段当作 0，提前排除这类输入。
    if (match != null &&
        match.groups([1, 2, 3]).every((part) => int.tryParse(part!) != null)) {
      return version;
    }

    final reason = version.isEmpty ? '为空' : '格式无效';
    AppLogger.w(
      'app.version',
      () => compiled ? 'APP_VERSION $reason，回退到平台版本' : '平台包元数据中的版本号$reason',
    );
    return null;
  }

  @visibleForTesting
  static void resetVersionForTesting({
    String compiledVersionOverride = _compiledAppVersion,
  }) {
    _resolvedVersion = _parseVersion(compiledVersionOverride, compiled: true);
  }

  static const String githubRepoSlug = 'SumilerJR/bangumi-player';
  static const String githubRepoUrl = 'https://github.com/$githubRepoSlug';

  /// 编译期注入的平台资产后缀（例如 `macos.dmg`、`windows-x64.zip`），供自动更新精准匹配 GitHub Release 产物。
  static const String buildAssetSuffix = String.fromEnvironment(
    'APP_ASSET_SUFFIX',
  );

  static const String dandanDefaultBaseUrl = 'https://api.dandanplay.net';
  static const String bangumiBaseUrl = 'https://api.bgm.tv';
  static const String bangumiNextBaseUrl = 'https://next.bgm.tv';

  static String get bangumiUserAgent =>
      'SumilerJR/bangumi-player/$appVersion ($githubRepoUrl)';

  /// 缺少有效的编译期版本时，PackageInfo.fromPlatform() 读取构建时生成的平台包元数据。
  /// 修改 `pubspec.yaml` 中的版本号后需要重新构建才能同步。
  static Future<void> ensureVersionInitialized({
    Future<String> Function()? versionLoader,
  }) async {
    if (hasResolvedVersion) return;
    try {
      final raw = versionLoader != null
          ? await versionLoader()
          : (await PackageInfo.fromPlatform()).version;
      _resolvedVersion ??= _parseVersion(raw);
    } catch (error) {
      AppLogger.w('app.version', () => '读取平台包版本号失败', error: error);
    }
  }

  /// First 16 MiB (16,777,216 bytes) used by DanDanPlay file fingerprint API.
  static const int hashSampleBytes = 16 * 1024 * 1024;

  /// Default watch progress ratio before automatically marking an episode watched.
  static const double defaultSyncThreshold = 0.85;

  /// Default cache TTL for DanDanPlay comment pools.
  static const Duration danmakuCacheTtl = Duration(hours: 24);

  /// 弹幕缓存池最多保留的剧集/弹幕源条目上限（超出按拉取时间淘汰最旧条目）。
  static const int danmakuCacheMaxEntries = 100;

  /// Supported local video file extensions (lowercase, leading dot).
  static const Set<String> supportedVideoExtensions = {
    '.mkv',
    '.mp4',
    '.mov',
    '.avi',
    '.webm',
    '.flv',
    '.m4v',
    '.ts',
  };
}
