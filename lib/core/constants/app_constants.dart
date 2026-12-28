class AppConstants {
  const AppConstants._();

  static const String appName = 'Bangumi Player';

  /// 编译期可通过 `--dart-define=APP_VERSION=x.y.z` 覆盖，使 CI Tag Release 与包内版本号严格一致。
  static const String appVersion = String.fromEnvironment(
    'APP_VERSION',
    defaultValue: '0.1.4',
  );
  static const String githubRepoSlug = 'SumilerJR/bangumi-player';
  static const String githubRepoUrl = 'https://github.com/$githubRepoSlug';

  /// 编译期注入的平台资产后缀（例如 `macos.dmg`、`windows-x64.zip`），供自动更新精准匹配 GitHub Release 产物。
  static const String buildAssetSuffix = String.fromEnvironment(
    'APP_ASSET_SUFFIX',
  );

  static const String dandanDefaultBaseUrl = 'https://api.dandanplay.net';
  static const String bangumiBaseUrl = 'https://api.bgm.tv';
  static const String bangumiNextBaseUrl = 'https://next.bgm.tv';
  static const String bangumiUserAgent =
      'SumilerJR/bangumi-player/$appVersion ($githubRepoUrl)';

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
