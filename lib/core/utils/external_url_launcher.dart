import 'dart:io';

/// 桌面端外部浏览器安全跳转工具（无需额外原生插件，热重载即生效）。
abstract final class ExternalUrlLauncher {
  /// Bangumi 官方 Personal Access Token 生成与管理页面。
  static const String bangumiAccessTokenUrl =
      'https://next.bgm.tv/demo/access-token';

  /// Bangumi 官网首页。
  static const String bangumiHomeUrl = 'https://bgm.tv';

  /// 校验并使用系统默认浏览器打开 `http` / `https` 链接。
  static Future<bool> openUrl(
    String rawUrl, {
    String? platformOverride,
    Future<ProcessResult> Function(String executable, List<String> arguments)?
        processRunner,
  }) async {
    final uri = Uri.tryParse(rawUrl.trim());
    if (uri == null ||
        !uri.hasAuthority ||
        uri.host.isEmpty ||
        (uri.scheme != 'https' && uri.scheme != 'http')) {
      return false;
    }

    final safeUrl = uri.toString();
    final runner = processRunner ?? Process.run;
    final os = platformOverride ?? Platform.operatingSystem;

    try {
      final ProcessResult result;
      switch (os) {
        case 'macos':
          result = await runner('/usr/bin/open', [safeUrl]);
        case 'windows':
          result = await runner(
            'rundll32',
            ['url.dll,FileProtocolHandler', safeUrl],
          );
        case 'linux':
          result = await runner('xdg-open', [safeUrl]);
        default:
          return false;
      }
      return result.exitCode == 0;
    } catch (_) {
      return false;
    }
  }
}
