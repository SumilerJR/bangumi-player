import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/utils/external_url_launcher.dart';
import '../domain/app_update_models.dart';

/// 更新包安装动作结果。
enum AppInstallOutcome {
  /// 已启动后台原地替换与重启脚本，主程序应立即退出释放文件锁。
  restartingForInPlaceUpdate,

  /// 因处于只读卷 / AppTranslocation / 无写权限目录，已安全降级为打开安装包或解压目录供用户手动替换。
  openedInstallerFallback,

  /// 安装准备失败。
  failed,
}

typedef DownloadProgressCallback = void Function({
  required double progress,
  required int receivedBytes,
  required int totalBytes,
});

/// 参考 Bettbox 架构实现的纯 Dart 跨平台自更新引擎（0 原生第三方更新框架依赖）：
///
/// 1. **零限流检查**：请求 `github.com/<repo>/releases/latest` 的 `302 Location` 重定向头提取最新 Tag，
///    完全绕开 `api.github.com` 匿名 60 次/小时限流；
/// 2. **断点续传 + 后台校验**：通过 `Dio`（自动复用全局 `SystemProxyResolver` 代理）支持 HTTP `Range`
///    断点续传下载到 `.part` 临时文件，下载完成后在独立 `Isolate` 校验 `sha256sums.txt` 再原子重命名；
/// 3. **双端安全安装与自动回滚**：
///    - **macOS (`.dmg`)**：可写 `.app` 且非 `/AppTranslocation/` 时，静默挂载 `.dmg` 并启动脱离父进程的
///      `sh` 脚本（等待旧 PID 退出 → `mv` 备份旧版 → `ditto` 拷贝新版，失败自动回滚 → 清理隔离属性 → 卸载镜像并 `open` 重启）；
///      不可写时自动降级 `open <dmg>` 弹出安装镜像；
///    - **Windows 便携版 (`.zip`)**：先解压至临时暂存目录并校验主程序存在；若当前目录可写，启动脱离父进程的
///      PowerShell 更新脚本（等待旧 PID 退出释放 `libmpv` 句柄 → 仅备份并替换安装包内对应文件，完整保留用户自放的
///      `vapoursynth64/` 插件目录，失败自动回滚 → 自动重启新版）；不可写时降级在资源管理器打开已解压的新版目录。
class AppUpdaterService {
  AppUpdaterService({
    Dio? dio,
    String? repoSlug,
    String? currentVersion,
    String? assetSuffixOverride,
    String? operatingSystemOverride,
    Future<Directory> Function()? tempDirProvider,
    Future<ProcessResult> Function(String executable, List<String> arguments)?
        processRunner,
    Future<Process> Function(
      String executable,
      List<String> arguments, {
      ProcessStartMode mode,
    })? processStarter,
    bool allowInPlaceInDebug = false,
  })  : _dio = dio ??
            Dio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 15),
                receiveTimeout: const Duration(seconds: 45),
                headers: {
                  'User-Agent': AppConstants.bangumiUserAgent,
                },
              ),
            ),
        _repoSlug = repoSlug ?? AppConstants.githubRepoSlug,
        _currentVersionOverride = currentVersion,
        _assetSuffixOverride = assetSuffixOverride,
        _operatingSystemOverride = operatingSystemOverride,
        _tempDirProvider = tempDirProvider ?? getTemporaryDirectory,
        _processRunner = processRunner ?? Process.run,
        _processStarter = processStarter ?? _defaultProcessStarter,
        _allowInPlaceInDebug = allowInPlaceInDebug;

  static Future<Process> _defaultProcessStarter(
    String executable,
    List<String> arguments, {
    ProcessStartMode mode = ProcessStartMode.normal,
  }) {
    return Process.start(executable, arguments, mode: mode);
  }

  static const String checksumsFileName = 'sha256sums.txt';

  /// macOS 脱离父进程后的原地替换与回滚重启脚本（参考 Bettbox `updater.dart`）。
  static const String macInstallScript = r'''
while kill -0 "$1" 2>/dev/null; do sleep 0.2; done
rm -rf "$3.old"
if mv "$3" "$3.old"; then
  if ditto "$2" "$3"; then
    xattr -dr com.apple.quarantine "$3" 2>/dev/null || true
    rm -rf "$3.old"
  else
    rm -rf "$3"
    mv "$3.old" "$3"
  fi
fi
hdiutil detach "$4" -quiet -force 2>/dev/null || true
rmdir "$4" 2>/dev/null || true
open "$3"
''';

  /// Windows 便携版原地替换与回滚重启 PowerShell 脚本（保留用户自置 `vapoursynth64/` 等目录）。
  static const String windowsPortableInstallScript = r'''
param(
  [Parameter(Mandatory=$true)][int]$TargetPid,
  [Parameter(Mandatory=$true)][string]$StagedDir,
  [Parameter(Mandatory=$true)][string]$InstallDir,
  [Parameter(Mandatory=$true)][string]$ExeName
)
$ErrorActionPreference = 'Stop'
$deadline = (Get-Date).AddSeconds(30)
while ((Get-Process -Id $TargetPid -ErrorAction SilentlyContinue) -and ((Get-Date) -lt $deadline)) {
  Start-Sleep -Milliseconds 200
}
Start-Sleep -Milliseconds 450

$backupDir = Join-Path $InstallDir '.update_backup'
if (Test-Path $backupDir) { Remove-Item -LiteralPath $backupDir -Recurse -Force -ErrorAction SilentlyContinue }
New-Item -ItemType Directory -Path $backupDir -Force | Out-Null

$stagedEntries = Get-ChildItem -LiteralPath $StagedDir -Force
$movedEntries = @()
try {
  foreach ($entry in $stagedEntries) {
    $destPath = Join-Path $InstallDir $entry.Name
    if (Test-Path -LiteralPath $destPath) {
      Move-Item -LiteralPath $destPath -Destination (Join-Path $backupDir $entry.Name) -Force
      $movedEntries += $entry.Name
    }
  }
  foreach ($entry in $stagedEntries) {
    $destPath = Join-Path $InstallDir $entry.Name
    Copy-Item -LiteralPath $entry.FullName -Destination $destPath -Recurse -Force
  }
  Remove-Item -LiteralPath $backupDir -Recurse -Force -ErrorAction SilentlyContinue
  Remove-Item -LiteralPath $StagedDir -Recurse -Force -ErrorAction SilentlyContinue
} catch {
  foreach ($name in $movedEntries) {
    $destPath = Join-Path $InstallDir $name
    $bakPath = Join-Path $backupDir $name
    if (Test-Path -LiteralPath $destPath) { Remove-Item -LiteralPath $destPath -Recurse -Force -ErrorAction SilentlyContinue }
    if (Test-Path -LiteralPath $bakPath) { Move-Item -LiteralPath $bakPath -Destination $destPath -Force -ErrorAction SilentlyContinue }
  }
  Remove-Item -LiteralPath $backupDir -Recurse -Force -ErrorAction SilentlyContinue
}
$exePath = Join-Path $InstallDir $ExeName
if (Test-Path -LiteralPath $exePath) {
  Start-Process -FilePath $exePath -WorkingDirectory $InstallDir
}
''';

  final Dio _dio;
  final String _repoSlug;
  final String? _currentVersionOverride;
  final String? _assetSuffixOverride;
  final String? _operatingSystemOverride;
  final Future<Directory> Function() _tempDirProvider;
  final Future<ProcessResult> Function(String executable, List<String> arguments)
      _processRunner;
  final Future<Process> Function(
    String executable,
    List<String> arguments, {
    ProcessStartMode mode,
  }) _processStarter;
  final bool _allowInPlaceInDebug;

  CancelToken? _activeCancelToken;

  String get currentVersion => _currentVersionOverride ?? AppConstants.appVersion;

  bool get hasResolvedVersion =>
      _currentVersionOverride != null || AppConstants.hasResolvedVersion;

  String get _os => _operatingSystemOverride ?? Platform.operatingSystem;

  bool get isWindowsPlatform => _os == 'windows';
  bool get isMacOsPlatform => _os == 'macos';

  /// 当前运行平台匹配的 Release 资产后缀（优先读取 CI `--dart-define=APP_ASSET_SUFFIX`）。
  String? get resolvedAssetSuffix {
    final override = _assetSuffixOverride?.trim();
    if (override != null && override.isNotEmpty) return override;
    if (AppConstants.buildAssetSuffix.trim().isNotEmpty) {
      return AppConstants.buildAssetSuffix.trim();
    }
    switch (_os) {
      case 'macos':
        return 'macos.dmg';
      case 'windows':
        return 'windows-x64.zip';
      default:
        return null;
    }
  }

  /// 当前平台是否支持应用内自动下载与安装。
  bool get isInAppDownloadSupported => resolvedAssetSuffix != null;

  String releasePageUrl([String? tagName]) {
    if (tagName == null || tagName.trim().isEmpty) {
      return 'https://github.com/$_repoSlug/releases';
    }
    return 'https://github.com/$_repoSlug/releases/tag/${tagName.trim()}';
  }

  String buildAssetFileName(String tagName) {
    final suffix = resolvedAssetSuffix;
    if (suffix == null) {
      throw UnsupportedError('当前平台不支持自动匹配更新包');
    }
    final version = normalizeVersionString(tagName);
    return 'bangumi-player-$version-$suffix';
  }

  String buildDownloadUrl(String tagName, String fileName) =>
      'https://github.com/$_repoSlug/releases/download/${tagName.trim()}/$fileName';

  Future<Directory> _updateCacheDir() async {
    final temp = await _tempDirProvider();
    return Directory(p.join(temp.path, 'bangumi_player_update'));
  }

  /// 零限流检查 GitHub 最新正式 Release：
  /// 请求 `/releases/latest` 的 `302 Location` 重定向头提取 Tag，并与当前版本号做 SemVer 比对。
  /// 返回 `null` 表示当前已是最新或仓库尚未发布正式 Release。
  Future<AppReleaseInfo?> checkForUpdate() async {
    if (!hasResolvedVersion) {
      throw StateError('无法获取本地版本，请重启应用后再检查更新');
    }
    final ts = DateTime.now().millisecondsSinceEpoch;
    final url = 'https://github.com/$_repoSlug/releases/latest?t=$ts';
    final response = await _dio.get<void>(
      url,
      options: Options(
        followRedirects: false,
        validateStatus: (status) =>
            status != null && (status == 404 || (status >= 200 && status < 400)),
      ),
    );

    if (response.statusCode == 404) {
      return null;
    }

    final location = response.headers.value('location')?.trim();
    if (location == null || !location.contains('/releases/tag/')) {
      return null;
    }

    final uri = Uri.tryParse(location);
    final segments = uri?.pathSegments ?? location.split('/');
    final tagIdx = segments.indexOf('tag');
    if (tagIdx < 0 || tagIdx + 1 >= segments.length) {
      return null;
    }
    final remoteTag = Uri.decodeComponent(segments[tagIdx + 1]).trim();
    if (remoteTag.isEmpty) return null;

    if (compareSemVer(remoteTag, currentVersion) <= 0) {
      return null;
    }

    return AppReleaseInfo(
      tagName: remoteTag,
      releaseUrl: releasePageUrl(remoteTag),
      assetFileName: isInAppDownloadSupported
          ? buildAssetFileName(remoteTag)
          : null,
    );
  }

  /// 查找本地缓存中是否已下载过目标版本安装包。
  Future<File?> findCachedPackage(String tagName) async {
    if (!isInAppDownloadSupported) return null;
    final dir = await _updateCacheDir();
    final file = File(p.join(dir.path, buildAssetFileName(tagName)));
    return file.existsSync() ? file : null;
  }

  /// 清理旧版本下载残留与已失效的 `.part` 文件。
  Future<void> cleanupCache({String? keepFileName}) async {
    final dir = await _updateCacheDir();
    if (!dir.existsSync()) return;
    for (final entity in dir.listSync()) {
      final name = p.basename(entity.path);
      if (keepFileName != null &&
          (name == keepFileName || name == '$keepFileName.part')) {
        continue;
      }
      try {
        entity.deleteSync(recursive: true);
      } catch (_) {}
    }
  }

  /// 清理当前已运行版本对应的历史安装包缓存。
  Future<void> removeCurrentVersionCache() async {
    if (!hasResolvedVersion || !isInAppDownloadSupported) return;
    final dir = await _updateCacheDir();
    if (!dir.existsSync()) return;
    final name = buildAssetFileName('v$currentVersion');
    for (final file in [
      File(p.join(dir.path, name)),
      File(p.join(dir.path, '$name.part')),
    ]) {
      if (file.existsSync()) {
        try {
          await file.delete();
        } catch (_) {}
      }
    }
  }

  void cancelActiveDownload() {
    _activeCancelToken?.cancel('用户取消下载');
    _activeCancelToken = null;
  }

  /// 流式下载更新包（支持 HTTP `Range` 断点续传）并在独立 `Isolate` 校验 `sha256sums.txt`。
  Future<File> downloadAndVerify(
    AppReleaseInfo release, {
    required DownloadProgressCallback onProgress,
    VoidCallback? onVerifying,
  }) async {
    cancelActiveDownload();
    final cancelToken = _activeCancelToken = CancelToken();

    final fileName = release.assetFileName ?? buildAssetFileName(release.tagName);
    final dir = await _updateCacheDir();
    await dir.create(recursive: true);
    await cleanupCache(keepFileName: fileName);

    final targetFile = File(p.join(dir.path, fileName));
    final expectedHash = await _fetchExpectedSha256(
      release.tagName,
      fileName,
      cancelToken: cancelToken,
    );

    // 若本地已有完整缓存且校验一致，直接复用
    if (targetFile.existsSync()) {
      onVerifying?.call();
      final existingHash = await computeFileSha256(targetFile.path);
      if (existingHash == expectedHash) {
        return targetFile;
      }
      await targetFile.delete();
    }

    final partFile = File('${targetFile.path}.part');
    final existingOffset = partFile.existsSync() ? partFile.lengthSync() : 0;

    final response = await _dio.get<ResponseBody>(
      buildDownloadUrl(release.tagName, fileName),
      cancelToken: cancelToken,
      options: Options(
        responseType: ResponseType.stream,
        headers: {
          if (existingOffset > 0) 'Range': 'bytes=$existingOffset-',
        },
        validateStatus: (status) =>
            status == 200 || status == 206 || status == 416,
      ),
    );

    final body = response.data;
    if (response.statusCode != 416 && body != null) {
      final isResume = response.statusCode == 206;
      var received = isResume ? existingOffset : 0;
      final contentLen = body.contentLength;
      final total = contentLen > 0 ? received + contentLen : 0;
      final sink = partFile.openWrite(
        mode: isResume ? FileMode.append : FileMode.write,
      );
      try {
        await for (final chunk in body.stream.timeout(
          const Duration(seconds: 45),
        )) {
          sink.add(chunk);
          received += chunk.length;
          onProgress(
            progress: total > 0 ? (received / total).clamp(0.0, 1.0) : 0.0,
            receivedBytes: received,
            totalBytes: total,
          );
        }
      } finally {
        await sink.close();
      }
    }

    onVerifying?.call();
    final actualHash = await computeFileSha256(partFile.path);
    if (actualHash != expectedHash) {
      if (partFile.existsSync()) {
        await partFile.delete();
      }
      throw FormatException('安装包 SHA-256 完整性校验失败（文件可能损坏，请重试下载）');
    }

    if (identical(_activeCancelToken, cancelToken)) {
      _activeCancelToken = null;
    }
    return partFile.rename(targetFile.path);
  }

  Future<String> _fetchExpectedSha256(
    String tagName,
    String assetName, {
    CancelToken? cancelToken,
  }) async {
    final response = await _dio.get<String>(
      buildDownloadUrl(tagName, checksumsFileName),
      cancelToken: cancelToken,
      options: Options(responseType: ResponseType.plain),
    );
    final hash = parseSha256Checksum(response.data ?? '', assetName);
    if (hash == null) {
      throw FormatException('Release 中未找到 $assetName 对应的 SHA-256 校验值');
    }
    return hash;
  }

  /// 在独立 Isolate 中流式计算文件 SHA-256，防止大文件校验阻塞 UI 渲染帧。
  static Future<String> computeFileSha256(String filePath) {
    return Isolate.run(() async {
      final digest = await sha256.bind(File(filePath).openRead()).first;
      return digest.toString().toLowerCase();
    });
  }

  /// 安装已下载并校验通过的更新包：
  /// - macOS：可写 `.app` 时后台 `hdiutil + ditto` 原地替换并重启，否则降级打开 `.dmg`；
  /// - Windows：`.zip` 便携版先解压，当前目录可写时启动后台 PowerShell 备份替换并重启，否则降级打开解压目录；
  ///   `.exe` 安装器则走静默安装参数。
  Future<AppInstallOutcome> installDownloadedPackage(
    File packageFile, {
    String? resolvedExecutableOverride,
    int? currentPidOverride,
  }) async {
    if (!packageFile.existsSync()) return AppInstallOutcome.failed;
    final currentExe =
        resolvedExecutableOverride ?? Platform.resolvedExecutable;
    final currentPid = currentPidOverride ?? pid;

    switch (_os) {
      case 'macos':
        return _installMacOs(
          packageFile,
          resolvedExecutable: currentExe,
          currentPid: currentPid,
        );
      case 'windows':
        return _installWindows(
          packageFile,
          resolvedExecutable: currentExe,
          currentPid: currentPid,
        );
      default:
        final opened = await ExternalUrlLauncher.openLocalDirectory(
          p.dirname(packageFile.path),
          platformOverride: _os,
          processRunner: _processRunner,
        );
        return opened
            ? AppInstallOutcome.openedInstallerFallback
            : AppInstallOutcome.failed;
    }
  }

  Future<bool> _isDirectoryWritable(String dirPath) async {
    if (_os != 'windows') {
      try {
        final probe = await _processRunner('test', ['-w', dirPath]);
        return probe.exitCode == 0;
      } catch (_) {}
    }
    try {
      final probeFile = File(
        p.join(
          dirPath,
          '.bangumi_update_probe_${DateTime.now().microsecondsSinceEpoch}',
        ),
      );
      await probeFile.writeAsString('ok', flush: true);
      await probeFile.delete();
      return true;
    } catch (_) {
      return false;
    }
  }

  /// 探测当前路径是否满足 macOS 原地替换条件（用于 UI 展示准确按钮文案与单元测试）。
  static bool isMacBundlePathReplaceable(String bundlePath) {
    return bundlePath.endsWith('.app') &&
        !bundlePath.contains('/AppTranslocation/') &&
        !bundlePath.startsWith('/Volumes/');
  }

  Future<AppInstallOutcome> _installMacOs(
    File dmgFile, {
    required String resolvedExecutable,
    required int currentPid,
  }) async {
    final bundlePath = p.dirname(p.dirname(p.dirname(resolvedExecutable)));
    final canReplace =
        (!kDebugMode || _allowInPlaceInDebug) &&
        isMacBundlePathReplaceable(bundlePath) &&
        await _isDirectoryWritable(p.dirname(bundlePath));

    if (!canReplace) {
      final res = await _processRunner('/usr/bin/open', [dmgFile.path]);
      return res.exitCode == 0
          ? AppInstallOutcome.openedInstallerFallback
          : AppInstallOutcome.failed;
    }

    final cacheDir = await _updateCacheDir();
    await cacheDir.create(recursive: true);
    final mountDir = Directory(
      p.join(
        cacheDir.path,
        'dmg_mount_${DateTime.now().millisecondsSinceEpoch}',
      ),
    );
    await mountDir.create(recursive: true);
    final attach = await _processRunner('hdiutil', [
      'attach',
      dmgFile.path,
      '-nobrowse',
      '-readonly',
      '-quiet',
      '-mountpoint',
      mountDir.path,
    ]);

    String? sourceAppPath;
    if (attach.exitCode == 0 && mountDir.existsSync()) {
      for (final entity in mountDir.listSync()) {
        if (entity is Directory && entity.path.endsWith('.app')) {
          sourceAppPath = entity.path;
          break;
        }
      }
    }

    if (attach.exitCode != 0 || sourceAppPath == null) {
      await _processRunner('hdiutil', [
        'detach',
        mountDir.path,
        '-quiet',
        '-force',
      ]);
      try {
        mountDir.deleteSync(recursive: true);
      } catch (_) {}
      final res = await _processRunner('/usr/bin/open', [dmgFile.path]);
      return res.exitCode == 0
          ? AppInstallOutcome.openedInstallerFallback
          : AppInstallOutcome.failed;
    }

    await _processStarter(
      'sh',
      [
        '-c',
        macInstallScript,
        '--',
        '$currentPid',
        sourceAppPath,
        bundlePath,
        mountDir.path,
      ],
      mode: ProcessStartMode.detached,
    );
    return AppInstallOutcome.restartingForInPlaceUpdate;
  }

  Future<AppInstallOutcome> _installWindows(
    File packageFile, {
    required String resolvedExecutable,
    required int currentPid,
  }) async {
    final lowerPath = packageFile.path.toLowerCase();

    // 兼容未来 Inno Setup `.exe` 安装器
    if (lowerPath.endsWith('.exe')) {
      if (kDebugMode && !_allowInPlaceInDebug) {
        final opened = await ExternalUrlLauncher.openLocalDirectory(
          p.dirname(packageFile.path),
          platformOverride: _os,
          processRunner: _processRunner,
        );
        return opened
            ? AppInstallOutcome.openedInstallerFallback
            : AppInstallOutcome.failed;
      }
      await _processStarter(
        packageFile.path,
        const ['/SILENT', '/SUPPRESSMSGBOXES', '/NORESTART'],
        mode: ProcessStartMode.detached,
      );
      return AppInstallOutcome.restartingForInPlaceUpdate;
    }

    // Windows 便携版 `.zip`：先解压至临时暂存目录
    if (!lowerPath.endsWith('.zip')) {
      final opened = await ExternalUrlLauncher.openLocalDirectory(
        p.dirname(packageFile.path),
        platformOverride: _os,
        processRunner: _processRunner,
      );
      return opened
          ? AppInstallOutcome.openedInstallerFallback
          : AppInstallOutcome.failed;
    }

    final cacheDir = await _updateCacheDir();
    final stagedDir = Directory(
      p.join(
        cacheDir.path,
        'staged_${DateTime.now().millisecondsSinceEpoch}',
      ),
    );
    await stagedDir.create(recursive: true);

    var extracted = false;
    try {
      final tarRes = await _processRunner('tar', [
        '-xf',
        packageFile.path,
        '-C',
        stagedDir.path,
      ]);
      extracted = tarRes.exitCode == 0;
    } catch (_) {
      extracted = false;
    }
    if (!extracted) {
      final psExtract = await _processRunner('powershell', [
        '-NoProfile',
        '-ExecutionPolicy',
        'Bypass',
        '-Command',
        'Expand-Archive -LiteralPath "${packageFile.path}" -DestinationPath "${stagedDir.path}" -Force',
      ]);
      extracted = psExtract.exitCode == 0;
    }
    if (!extracted) {
      return AppInstallOutcome.failed;
    }

    // 定位解压后的应用根目录（兼容压缩包内直接平铺或套一层子目录）
    final effectiveStagedRoot = _resolveExtractedWindowsRoot(stagedDir);
    if (effectiveStagedRoot == null) {
      final opened = await ExternalUrlLauncher.openLocalDirectory(
        stagedDir.path,
        platformOverride: _os,
        processRunner: _processRunner,
      );
      return opened
          ? AppInstallOutcome.openedInstallerFallback
          : AppInstallOutcome.failed;
    }

    final installDir = p.dirname(resolvedExecutable);
    final exeName = p.basename(resolvedExecutable);
    final canReplace =
        (!kDebugMode || _allowInPlaceInDebug) &&
        await _isDirectoryWritable(installDir);

    if (!canReplace) {
      final opened = await ExternalUrlLauncher.openLocalDirectory(
        effectiveStagedRoot.path,
        platformOverride: _os,
        processRunner: _processRunner,
      );
      return opened
          ? AppInstallOutcome.openedInstallerFallback
          : AppInstallOutcome.failed;
    }

    final scriptFile = File(p.join(cacheDir.path, 'apply_portable_update.ps1'));
    await scriptFile.writeAsString(windowsPortableInstallScript, flush: true);

    await _processStarter(
      'powershell',
      [
        '-NoProfile',
        '-ExecutionPolicy',
        'Bypass',
        '-WindowStyle',
        'Hidden',
        '-File',
        scriptFile.path,
        '-TargetPid',
        '$currentPid',
        '-StagedDir',
        effectiveStagedRoot.path,
        '-InstallDir',
        installDir,
        '-ExeName',
        exeName,
      ],
      mode: ProcessStartMode.detached,
    );
    return AppInstallOutcome.restartingForInPlaceUpdate;
  }

  Directory? _resolveExtractedWindowsRoot(Directory stagedDir) {
    bool hasExe(Directory dir) {
      for (final entity in dir.listSync()) {
        if (entity is File &&
            entity.path.toLowerCase().endsWith('.exe')) {
          return true;
        }
      }
      return false;
    }

    if (hasExe(stagedDir)) return stagedDir;
    final subDirs = stagedDir.listSync().whereType<Directory>().toList();
    if (subDirs.length == 1 && hasExe(subDirs.single)) {
      return subDirs.single;
    }
    return null;
  }
}
