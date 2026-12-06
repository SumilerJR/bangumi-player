class AppConstants {
  const AppConstants._();

  static const String appName = 'Bangumi Player';
  static const String appVersion = '0.1.0';
  static const String githubRepoUrl = 'https://github.com/SumilerJR/bangumi-player';

  static const String dandanDefaultBaseUrl = 'https://api.dandanplay.net';
  static const String bangumiBaseUrl = 'https://api.bgm.tv';
  static const String bangumiUserAgent =
      'SumilerJR/bangumi-player/$appVersion ($githubRepoUrl)';

  /// First 16 MiB (16,777,216 bytes) used by DanDanPlay file fingerprint API.
  static const int hashSampleBytes = 16 * 1024 * 1024;

  /// Default watch progress ratio before automatically marking an episode watched.
  static const double defaultSyncThreshold = 0.85;

  /// Default cache TTL for DanDanPlay comment pools.
  static const Duration danmakuCacheTtl = Duration(hours: 24);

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
