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

  /// 在系统文件管理器（macOS Finder / Windows 资源管理器 / Linux 文件管理器）中打开指定本地目录。
  static Future<bool> openLocalDirectory(
    String directoryPath, {
    String? platformOverride,
    Future<ProcessResult> Function(String executable, List<String> arguments)?
        processRunner,
  }) async {
    final trimmed = directoryPath.trim();
    if (trimmed.isEmpty) return false;

    final runner = processRunner ?? Process.run;
    final os = platformOverride ?? Platform.operatingSystem;

    try {
      final ProcessResult result;
      switch (os) {
        case 'macos':
          result = await runner('/usr/bin/open', [trimmed]);
        case 'windows':
          result = await runner('explorer', [trimmed]);
        case 'linux':
          result = await runner('xdg-open', [trimmed]);
        default:
          return false;
      }
      // Windows explorer 在成功唤起窗口时有时返回退出码 1，允许 0 或 Windows 下的 1。
      return result.exitCode == 0 || (os == 'windows' && result.exitCode == 1);
    } catch (_) {
      return false;
    }
  }

  /// 唤起系统原生单文件选择器选取本地视频文件（取消或不支持时返回 `null`）。
  static Future<String?> pickLocalVideoFile({
    String prompt = '选择本地番剧视频文件',
    String? platformOverride,
    Future<ProcessResult> Function(String executable, List<String> arguments)?
        processRunner,
  }) async {
    final runner = processRunner ?? Process.run;
    final os = platformOverride ?? Platform.operatingSystem;
    final safePrompt = prompt.replaceAll('"', '').replaceAll("'", '');

    try {
      final ProcessResult result;
      switch (os) {
        case 'macos':
          result = await runner('osascript', [
            '-e',
            'POSIX path of (choose file with prompt "$safePrompt")',
          ]);
        case 'windows':
          result = await runner('powershell', [
            '-NoProfile',
            '-STA',
            '-Command',
            'Add-Type -AssemblyName System.Windows.Forms; '
                r'$d = New-Object System.Windows.Forms.OpenFileDialog; '
                '\$d.Title = "$safePrompt"; '
                r'$d.Filter = "Video Files|*.mkv;*.mp4;*.mov;*.avi;*.webm;*.flv;*.m4v;*.ts|All Files|*.*"; '
                r'if ($d.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) { Write-Output $d.FileName }',
          ]);
        default:
          return null;
      }
      if (result.exitCode != 0) return null;
      final picked = (result.stdout as String?)?.trim() ?? '';
      return picked.isEmpty ? null : picked;
    } catch (_) {
      return null;
    }
  }

  /// 唤起系统原生文件夹选择器选取本地番剧目录（取消或不支持时返回 `null`）。
  static Future<String?> pickLocalDirectory({
    String prompt = '选择本地番剧文件夹',
    String? platformOverride,
    Future<ProcessResult> Function(String executable, List<String> arguments)?
        processRunner,
  }) async {
    final runner = processRunner ?? Process.run;
    final os = platformOverride ?? Platform.operatingSystem;
    final safePrompt = prompt.replaceAll('"', '').replaceAll("'", '');

    try {
      final ProcessResult result;
      switch (os) {
        case 'macos':
          result = await runner('osascript', [
            '-e',
            'POSIX path of (choose folder with prompt "$safePrompt")',
          ]);
        case 'windows':
          result = await runner('powershell', [
            '-NoProfile',
            '-STA',
            '-Command',
            'Add-Type -AssemblyName System.Windows.Forms; '
                r'$d = New-Object System.Windows.Forms.FolderBrowserDialog; '
                '\$d.Description = "$safePrompt"; '
                r'if ($d.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) { Write-Output $d.SelectedPath }',
          ]);
        default:
          return null;
      }
      if (result.exitCode != 0) return null;
      var picked = (result.stdout as String?)?.trim() ?? '';
      if (picked.length > 1 &&
          (picked.endsWith('/') || picked.endsWith('\\'))) {
        picked = picked.substring(0, picked.length - 1);
      }
      return picked.isEmpty ? null : picked;
    } catch (_) {
      return null;
    }
  }
}
