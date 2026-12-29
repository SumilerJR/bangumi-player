import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:bangumi_player/app/browse_shell.dart';
import 'package:bangumi_player/core/constants/app_constants.dart';
import 'package:bangumi_player/core/network/dandan_auth_interceptor.dart';
import 'package:bangumi_player/features/settings/data/settings_repository.dart';
import 'package:bangumi_player/features/settings/presentation/settings_controller.dart';
import 'package:bangumi_player/features/settings/presentation/settings_page.dart';
import 'package:bangumi_player/features/update/data/app_updater_service.dart';
import 'package:bangumi_player/features/update/domain/app_update_models.dart';
import 'package:bangumi_player/features/update/presentation/app_update_controller.dart';
import 'package:bangumi_player/features/update/presentation/app_update_dialog.dart';
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

class _FakeHttpClientAdapter implements HttpClientAdapter {
  _FakeHttpClientAdapter(this.handler);

  final Future<ResponseBody> Function(RequestOptions options) handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    return handler(options);
  }

  @override
  void close({bool force = false}) {}
}

class _FakeProcess implements Process {
  @override
  int get pid => 99999;

  @override
  Future<int> get exitCode => Future.value(0);

  @override
  bool kill([ProcessSignal signal = ProcessSignal.sigterm]) => true;

  @override
  Stream<List<int>> get stderr => const Stream.empty();

  @override
  IOSink get stdin => throw UnimplementedError();

  @override
  Stream<List<int>> get stdout => const Stream.empty();
}

class _InMemoryPrefsStore extends AppUpdatePreferencesStore {
  AppUpdatePreferences _prefs = const AppUpdatePreferences();
  int saveCount = 0;

  @override
  Future<AppUpdatePreferences> load() async => _prefs;

  @override
  Future<void> save(AppUpdatePreferences prefs) async {
    _prefs = prefs;
    saveCount += 1;
  }
}

class _StubUpdaterService extends AppUpdaterService {
  _StubUpdaterService({
    super.currentVersion = '0.1.0',
    this.nextRelease,
    this.downloadedFile,
  }) : super(operatingSystemOverride: 'macos');

  AppReleaseInfo? nextRelease;
  File? downloadedFile;
  int checkCalls = 0;
  int removeCacheCalls = 0;
  int downloadCalls = 0;
  int installCalls = 0;
  Completer<File>? pendingDownload;

  @override
  Future<AppReleaseInfo?> checkForUpdate() async {
    checkCalls += 1;
    return nextRelease;
  }

  @override
  Future<File?> findCachedPackage(String tagName) async => null;

  @override
  Future<void> removeCurrentVersionCache() async {
    removeCacheCalls += 1;
  }

  @override
  Future<File> downloadAndVerify(
    AppReleaseInfo release, {
    required DownloadProgressCallback onProgress,
    VoidCallback? onVerifying,
  }) async {
    downloadCalls += 1;
    onProgress(progress: 0.4, receivedBytes: 4000, totalBytes: 10000);
    if (pendingDownload != null) {
      final result = await pendingDownload!.future;
      onVerifying?.call();
      return result;
    }
    onProgress(progress: 1.0, receivedBytes: 10000, totalBytes: 10000);
    onVerifying?.call();
    return downloadedFile!;
  }

  @override
  Future<AppInstallOutcome> installDownloadedPackage(
    File packageFile, {
    String? resolvedExecutableOverride,
    int? currentPidOverride,
  }) async {
    installCalls += 1;
    return AppInstallOutcome.openedInstallerFallback;
  }
}

class _StaticDandanNotifier extends DandanAuthConfigNotifier {
  @override
  Future<DandanAuthConfig> build() async => const DandanAuthConfig();
}

class _StaticBangumiNotifier extends BangumiSettingsNotifier {
  @override
  Future<BangumiSettingsConfig> build() async => const BangumiSettingsConfig();
}

class _StaticEnhancementNotifier extends VideoEnhancementNotifier {
  @override
  Future<VideoEnhancementConfig> build() async =>
      const VideoEnhancementConfig();
}

class _StaticPlaybackPrefsNotifier extends PlaybackPreferencesNotifier {
  @override
  Future<PlaybackPreferencesConfig> build() async =>
      const PlaybackPreferencesConfig();
}

void main() {
  group('版本比较与校验和解析（app_update_models）', () {
    test('normalizeVersionString 与 compareSemVer 正确处理前导 v、+build 与预发布版本', () {
      expect(normalizeVersionString('v0.2.0'), '0.2.0');
      expect(normalizeVersionString('V1.2.3+45'), '1.2.3');
      expect(normalizeVersionString('0.2.0-rc.1+9'), '0.2.0-rc.1');

      expect(compareSemVer('v0.2.0', '0.1.0'), greaterThan(0));
      expect(compareSemVer('v0.10.0', '0.2.9'), greaterThan(0));
      expect(compareSemVer('v0.2.0', '0.2.0+1'), 0);
      expect(compareSemVer('v0.1.0', '0.2.0'), lessThan(0));
      expect(compareSemVer('v0.2.0', '0.2.0-beta.1'), greaterThan(0));
      expect(compareSemVer('v0.2.0-beta.2', '0.2.0-beta.1'), greaterThan(0));
      expect(compareSemVer('v0.2.0-beta.10', '0.2.0-beta.2'), greaterThan(0));
    });

    test('parseSha256Checksum 解析 GNU sha256sum 标准格式与二进制星号格式', () {
      final hashA = 'a' * 64;
      final hashB = 'B' * 64;
      final content = '''
# comment line
$hashA  bangumi-player-0.2.0-macos.dmg
$hashB *dist/bangumi-player-0.2.0-windows-x64.zip
short_hash  broken.dmg
''';
      expect(
        parseSha256Checksum(content, 'bangumi-player-0.2.0-macos.dmg'),
        hashA,
      );
      expect(
        parseSha256Checksum(content, 'bangumi-player-0.2.0-windows-x64.zip'),
        hashB.toLowerCase(),
      );
      expect(parseSha256Checksum(content, 'broken.dmg'), isNull);
      expect(parseSha256Checksum(content, 'missing.dmg'), isNull);
    });

    test('formatByteSize 格式化 B / KB / MB', () {
      expect(formatByteSize(0), '0 B');
      expect(formatByteSize(512), '512 B');
      expect(formatByteSize(2048), '2.0 KB');
      expect(formatByteSize(15 * 1024 * 1024), '15.0 MB');
    });

    test('AppUpdatePreferencesStore 支持落盘持久化与读取回环', () async {
      final tempDir = await Directory.systemTemp.createTemp('upd_prefs_');
      addTearDown(() => tempDir.deleteSync(recursive: true));

      final store = AppUpdatePreferencesStore(
        supportDirProvider: () async => tempDir,
      );
      expect(await store.load(), const AppUpdatePreferences());

      const updated = AppUpdatePreferences(
        autoCheckOnStartup: false,
        autoDownloadInBackground: true,
        ignoredTagName: 'v0.2.0',
        lastCheckedAtMs: 1735000000000,
      );
      await store.save(updated);
      expect(await store.load(), updated);
    });
  });

  group('本地版本解析与更新检查', () {
    setUp(() {
      AppConstants.resetVersionForTesting(compiledVersionOverride: '');
    });
    tearDown(AppConstants.resetVersionForTesting);

    // 显式传入的 0.0.0 与请求头兜底值相同，启动逻辑只能根据解析状态判断。
    for (final (version, calls) in [(null, 0), ('0.0.0', 1)]) {
      test('本地版本为 ${version ?? '未知'} 时启动检查和缓存清理各执行 $calls 次', () async {
        final service = _StubUpdaterService(currentVersion: version);
        final container = ProviderContainer(
          overrides: [
            appUpdaterServiceProvider.overrideWithValue(service),
            appUpdatePreferencesStoreProvider.overrideWithValue(
              _InMemoryPrefsStore(),
            ),
          ],
        );
        addTearDown(container.dispose);

        final notifier = container.read(appUpdateControllerProvider.notifier);
        await notifier.scheduleStartupCheck(forceInDebug: true);
        expect(service.checkCalls, calls);
        expect(service.removeCacheCalls, calls);
      });
    }

    test('版本未知时手动检查报错，版本恢复后不会推荐较旧的远端版本', () async {
      final dio = Dio();
      addTearDown(dio.close);
      var requestCount = 0;
      dio.httpClientAdapter = _FakeHttpClientAdapter((options) async {
        requestCount++;
        return ResponseBody.fromString(
          '',
          302,
          headers: {
            'location': ['${AppConstants.githubRepoUrl}/releases/tag/v9.8.6'],
          },
        );
      });
      final service = AppUpdaterService(
        dio: dio,
        operatingSystemOverride: 'macos',
        tempDirProvider: () => fail('版本未知时不应访问缓存目录'),
      );
      expect(service.hasResolvedVersion, isFalse);
      await service.removeCurrentVersionCache();
      await expectLater(service.checkForUpdate(), throwsStateError);

      final prefsStore = _InMemoryPrefsStore();
      final container = ProviderContainer(
        overrides: [
          appUpdaterServiceProvider.overrideWithValue(service),
          appUpdatePreferencesStoreProvider.overrideWithValue(prefsStore),
        ],
      );
      addTearDown(container.dispose);
      final notifier = container.read(appUpdateControllerProvider.notifier);
      await notifier.checkForUpdate(manual: true);
      final state = container.read(appUpdateControllerProvider);
      expect(state.status, AppUpdateStatus.error);
      expect(state.errorMessage, contains('无法获取本地版本'));
      expect(state.hasActionableUpdate, isFalse);
      expect(prefsStore.saveCount, 0);
      expect(requestCount, 0);

      await AppConstants.ensureVersionInitialized(
        versionLoader: () async => '9.8.7',
      );
      await notifier.checkForUpdate();
      expect(service.currentVersion, '9.8.7');
      expect(requestCount, 1);
      expect(
        container.read(appUpdateControllerProvider).status,
        AppUpdateStatus.upToDate,
      );
    });
  });

  group('AppUpdaterService 零限流检查与断点续传下载校验', () {
    test('checkForUpdate 从 302 Location 提取最新 Tag 并匹配平台文件名', () async {
      final dio = Dio();
      dio.httpClientAdapter = _FakeHttpClientAdapter((options) async {
        expect(options.followRedirects, isFalse);
        expect(options.uri.path, '/SumilerJR/bangumi-player/releases/latest');
        return ResponseBody.fromString(
          '',
          302,
          headers: {
            'location': [
              'https://github.com/SumilerJR/bangumi-player/releases/tag/v0.3.0',
            ],
          },
        );
      });

      final service = AppUpdaterService(
        dio: dio,
        currentVersion: '0.1.0',
        operatingSystemOverride: 'windows',
      );
      final release = await service.checkForUpdate();
      expect(release, isNotNull);
      expect(release!.tagName, 'v0.3.0');
      expect(release.assetFileName, 'bangumi-player-0.3.0-windows-x64.zip');
      expect(
        release.releaseUrl,
        'https://github.com/SumilerJR/bangumi-player/releases/tag/v0.3.0',
      );
    });

    test('checkForUpdate 在已是最新或尚未发布 Release（404 / 无 tag 重定向）时返回 null', () async {
      for (final scenario in [
        (
          302,
          'https://github.com/SumilerJR/bangumi-player/releases/tag/v0.1.0',
        ),
        (
          302,
          'https://github.com/SumilerJR/bangumi-player/releases',
        ),
        (404, null),
      ]) {
        final dio = Dio();
        dio.httpClientAdapter = _FakeHttpClientAdapter((options) async {
          return ResponseBody.fromString(
            '',
            scenario.$1,
            headers: {
              if (scenario.$2 != null) 'location': [scenario.$2!],
            },
          );
        });
        final service = AppUpdaterService(
          dio: dio,
          currentVersion: '0.1.0',
          operatingSystemOverride: 'macos',
        );
        expect(await service.checkForUpdate(), isNull);
      }
    });

    test('downloadAndVerify 支持首次完整下载、Range 206 断点续传、缓存复用与校验失败清理', () async {
      final tempDir = await Directory.systemTemp.createTemp('upd_dl_');
      addTearDown(() => tempDir.deleteSync(recursive: true));

      final payload = Uint8List.fromList(
        utf8.encode('bangumi-player-release-binary-payload-0123456789'),
      );
      final expectedSha = sha256.convert(payload).toString();
      const assetName = 'bangumi-player-0.2.0-macos.dmg';
      final checksumsText = '$expectedSha  $assetName\n';
      const release = AppReleaseInfo(
        tagName: 'v0.2.0',
        releaseUrl:
            'https://github.com/SumilerJR/bangumi-player/releases/tag/v0.2.0',
        assetFileName: assetName,
      );

      // 1) 断点续传（预先写入前 10 字节到 .part，验证发送 Range: bytes=10- 并拼接成功）
      final cacheDir = Directory(p.join(tempDir.path, 'bangumi_player_update'))
        ..createSync(recursive: true);
      final partFile = File(p.join(cacheDir.path, '$assetName.part'))
        ..writeAsBytesSync(payload.sublist(0, 10));

      String? capturedRange;
      var binaryRequests = 0;
      final dio = Dio();
      dio.httpClientAdapter = _FakeHttpClientAdapter((options) async {
        if (options.uri.path.endsWith('sha256sums.txt')) {
          return ResponseBody.fromString(checksumsText, 200);
        }
        binaryRequests += 1;
        capturedRange = options.headers['Range'] as String?;
        final tail = payload.sublist(10);
        return ResponseBody(
          Stream.fromIterable([tail]),
          206,
          headers: {
            Headers.contentLengthHeader: ['${tail.length}'],
          },
        );
      });

      final service = AppUpdaterService(
        dio: dio,
        currentVersion: '0.1.0',
        operatingSystemOverride: 'macos',
        tempDirProvider: () async => tempDir,
      );

      final progressEvents = <double>[];
      var verifiedCalled = false;
      final file = await service.downloadAndVerify(
        release,
        onProgress: ({
          required progress,
          required receivedBytes,
          required totalBytes,
        }) {
          progressEvents.add(progress);
        },
        onVerifying: () => verifiedCalled = true,
      );

      expect(capturedRange, 'bytes=10-');
      expect(verifiedCalled, isTrue);
      expect(progressEvents, isNotEmpty);
      expect(progressEvents.last, closeTo(1.0, 0.001));
      expect(file.existsSync(), isTrue);
      expect(partFile.existsSync(), isFalse);
      expect(file.readAsBytesSync(), payload);
      expect(binaryRequests, 1);

      // 2) 再次调用应直接命中已验证缓存，不再发起二进制下载请求
      final reused = await service.downloadAndVerify(
        release,
        onProgress: ({
          required progress,
          required receivedBytes,
          required totalBytes,
        }) {},
      );
      expect(reused.path, file.path);
      expect(binaryRequests, 1);

      // 3) SHA-256 不匹配时删除损坏 .part 并抛出 FormatException
      file.deleteSync();
      final corruptDio = Dio();
      corruptDio.httpClientAdapter = _FakeHttpClientAdapter((options) async {
        if (options.uri.path.endsWith('sha256sums.txt')) {
          return ResponseBody.fromString(checksumsText, 200);
        }
        return ResponseBody(
          Stream.fromIterable([Uint8List.fromList(utf8.encode('corrupted!'))]),
          200,
          headers: {Headers.contentLengthHeader: ['10']},
        );
      });
      final corruptService = AppUpdaterService(
        dio: corruptDio,
        currentVersion: '0.1.0',
        operatingSystemOverride: 'macos',
        tempDirProvider: () async => tempDir,
      );
      await expectLater(
        corruptService.downloadAndVerify(
          release,
          onProgress: ({
            required progress,
            required receivedBytes,
            required totalBytes,
          }) {},
        ),
        throwsA(isA<FormatException>()),
      );
      expect(partFile.existsSync(), isFalse);
    });
  });

  group('AppUpdaterService 双端安全安装与降级策略', () {
    test('macOS 可写 .app 触发 hdiutil 挂载与脱离父进程 sh 原地替换脚本', () async {
      final tempDir = await Directory.systemTemp.createTemp('upd_mac_');
      addTearDown(() => tempDir.deleteSync(recursive: true));

      final dmgFile = File(p.join(tempDir.path, 'bangumi-player-0.2.0-macos.dmg'))
        ..writeAsBytesSync([1, 2, 3]);

      final runCalls = <(String, List<String>)>[];
      final startCalls = <(String, List<String>, ProcessStartMode)>[];

      final service = AppUpdaterService(
        operatingSystemOverride: 'macos',
        allowInPlaceInDebug: true,
        tempDirProvider: () async => tempDir,
        processRunner: (exe, args) async {
          runCalls.add((exe, args));
          if (exe == 'test') return ProcessResult(0, 0, '', '');
          if (exe == 'hdiutil' && args.first == 'attach') {
            final mpIdx = args.indexOf('-mountpoint');
            final mountPath = args[mpIdx + 1];
            Directory(p.join(mountPath, 'BangumiPlayer.app'))
                .createSync(recursive: true);
            return ProcessResult(0, 0, '', '');
          }
          return ProcessResult(0, 0, '', '');
        },
        processStarter: (exe, args, {mode = ProcessStartMode.normal}) async {
          startCalls.add((exe, args, mode));
          return _FakeProcess();
        },
      );

      final outcome = await service.installDownloadedPackage(
        dmgFile,
        resolvedExecutableOverride:
            '/Applications/BangumiPlayer.app/Contents/MacOS/bangumi_player',
        currentPidOverride: 4321,
      );

      expect(outcome, AppInstallOutcome.restartingForInPlaceUpdate);
      expect(runCalls.any((c) => c.$1 == 'hdiutil' && c.$2.first == 'attach'), isTrue);
      expect(startCalls, hasLength(1));
      expect(startCalls.single.$1, 'sh');
      expect(startCalls.single.$3, ProcessStartMode.detached);
      expect(startCalls.single.$2[1], AppUpdaterService.macInstallScript);
      expect(startCalls.single.$2[3], '4321');
      expect(startCalls.single.$2[4], endsWith('BangumiPlayer.app'));
      expect(startCalls.single.$2[5], '/Applications/BangumiPlayer.app');
    });

    test('macOS 位于 /AppTranslocation/ 时安全降级为 open .dmg', () async {
      final tempDir = await Directory.systemTemp.createTemp('upd_mac_fb_');
      addTearDown(() => tempDir.deleteSync(recursive: true));

      final dmgFile = File(p.join(tempDir.path, 'bangumi-player-0.2.0-macos.dmg'))
        ..writeAsBytesSync([1, 2, 3]);
      final runCalls = <(String, List<String>)>[];

      final service = AppUpdaterService(
        operatingSystemOverride: 'macos',
        allowInPlaceInDebug: true,
        tempDirProvider: () async => tempDir,
        processRunner: (exe, args) async {
          runCalls.add((exe, args));
          return ProcessResult(0, 0, '', '');
        },
      );

      final outcome = await service.installDownloadedPackage(
        dmgFile,
        resolvedExecutableOverride:
            '/private/var/folders/xx/AppTranslocation/UUID/d/BangumiPlayer.app/Contents/MacOS/bangumi_player',
        currentPidOverride: 4321,
      );

      expect(outcome, AppInstallOutcome.openedInstallerFallback);
      expect(runCalls, hasLength(1));
      expect(runCalls.single.$1, '/usr/bin/open');
      expect(runCalls.single.$2, [dmgFile.path]);
    });

    test('Windows 便携版 .zip 在可写目录启动脱离父进程 PowerShell 替换脚本（支持回滚并保留用户目录）', () async {
      final tempDir = await Directory.systemTemp.createTemp('upd_win_');
      addTearDown(() => tempDir.deleteSync(recursive: true));

      final installDir = Directory(p.join(tempDir.path, 'portable_app'))
        ..createSync(recursive: true);
      final fakeExe = File(p.join(installDir.path, 'bangumi_player.exe'))
        ..writeAsBytesSync([0]);
      final zipFile = File(
        p.join(tempDir.path, 'bangumi-player-0.2.0-windows-x64.zip'),
      )..writeAsBytesSync([1, 2, 3]);

      final startCalls = <(String, List<String>, ProcessStartMode)>[];

      final service = AppUpdaterService(
        operatingSystemOverride: 'windows',
        allowInPlaceInDebug: true,
        tempDirProvider: () async => tempDir,
        processRunner: (exe, args) async {
          if (exe == 'tar') {
            final destIdx = args.indexOf('-C');
            final stagedPath = args[destIdx + 1];
            File(p.join(stagedPath, 'bangumi_player.exe'))
                .writeAsBytesSync([9, 9]);
            return ProcessResult(0, 0, '', '');
          }
          return ProcessResult(0, 0, '', '');
        },
        processStarter: (exe, args, {mode = ProcessStartMode.normal}) async {
          startCalls.add((exe, args, mode));
          return _FakeProcess();
        },
      );

      final outcome = await service.installDownloadedPackage(
        zipFile,
        resolvedExecutableOverride: fakeExe.path,
        currentPidOverride: 8888,
      );

      expect(outcome, AppInstallOutcome.restartingForInPlaceUpdate);
      expect(startCalls, hasLength(1));
      expect(startCalls.single.$1, 'powershell');
      expect(startCalls.single.$3, ProcessStartMode.detached);
      final psArgs = startCalls.single.$2;
      expect(psArgs, contains('-TargetPid'));
      expect(psArgs, contains('8888'));
      expect(psArgs, contains('-InstallDir'));
      expect(psArgs, contains(installDir.path));
      expect(psArgs, contains('-ExeName'));
      expect(psArgs, contains('bangumi_player.exe'));

      // 确认脚本已落盘且仅移动 staged 中存在的条目（保留用户自置 vapoursynth64/）
      final scriptPath = psArgs[psArgs.indexOf('-File') + 1];
      final scriptBody = File(scriptPath).readAsStringSync();
      expect(scriptBody, contains('Get-ChildItem -LiteralPath \$StagedDir'));
      expect(scriptBody, contains('.update_backup'));
      expect(scriptBody, contains('catch'));
    });

    test('Windows 便携版在调试模式或只读目录安全降级为 explorer 打开解压目录', () async {
      final tempDir = await Directory.systemTemp.createTemp('upd_win_fb_');
      addTearDown(() => tempDir.deleteSync(recursive: true));

      final zipFile = File(
        p.join(tempDir.path, 'bangumi-player-0.2.0-windows-x64.zip'),
      )..writeAsBytesSync([1, 2, 3]);
      final runCalls = <(String, List<String>)>[];

      final service = AppUpdaterService(
        operatingSystemOverride: 'windows',
        allowInPlaceInDebug: false, // 触发调试/不可原地覆盖降级路径
        tempDirProvider: () async => tempDir,
        processRunner: (exe, args) async {
          runCalls.add((exe, args));
          if (exe == 'tar') {
            final destIdx = args.indexOf('-C');
            final stagedPath = args[destIdx + 1];
            File(p.join(stagedPath, 'bangumi_player.exe'))
                .writeAsBytesSync([9, 9]);
            return ProcessResult(0, 0, '', '');
          }
          return ProcessResult(0, 1, '', ''); // explorer 常见返回码 1
        },
      );

      final outcome = await service.installDownloadedPackage(
        zipFile,
        resolvedExecutableOverride: p.join(tempDir.path, 'bangumi_player.exe'),
        currentPidOverride: 8888,
      );

      expect(outcome, AppInstallOutcome.openedInstallerFallback);
      expect(runCalls.last.$1, 'explorer');
    });
  });

  group('AppUpdateNotifier 与 UI 组件交互', () {
    test('Notifier 完整状态流转：检查 → 下载 → 校验就绪 → 跳过版本消除徽标', () async {
      final tempDir = await Directory.systemTemp.createTemp('upd_ctrl_');
      addTearDown(() => tempDir.deleteSync(recursive: true));
      final readyFile = File(p.join(tempDir.path, 'bangumi-player-0.2.0-macos.dmg'))
        ..writeAsBytesSync([1, 2, 3]);

      final stubService = _StubUpdaterService(
        nextRelease: const AppReleaseInfo(
          tagName: 'v0.2.0',
          releaseUrl:
              'https://github.com/SumilerJR/bangumi-player/releases/tag/v0.2.0',
          assetFileName: 'bangumi-player-0.2.0-macos.dmg',
        ),
        downloadedFile: readyFile,
      );
      final prefsStore = _InMemoryPrefsStore();

      final container = ProviderContainer(
        overrides: [
          appUpdaterServiceProvider.overrideWithValue(stubService),
          appUpdatePreferencesStoreProvider.overrideWithValue(prefsStore),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(appUpdateControllerProvider.notifier);
      final found = await notifier.checkForUpdate(manual: true);
      expect(found?.tagName, 'v0.2.0');
      expect(
        container.read(appUpdateControllerProvider).status,
        AppUpdateStatus.available,
      );
      expect(
        container.read(appUpdateControllerProvider).hasActionableUpdate,
        isTrue,
      );

      final ok = await notifier.downloadUpdate();
      expect(ok, isTrue);
      final readyState = container.read(appUpdateControllerProvider);
      expect(readyState.status, AppUpdateStatus.ready);
      expect(readyState.downloadedFilePath, readyFile.path);

      // 跳过此版本后，hasActionableUpdate 立即变为 false
      await notifier.ignoreCurrentRelease();
      expect(
        container.read(appUpdateControllerProvider).hasActionableUpdate,
        isFalse,
      );
      expect(
        container.read(appUpdateControllerProvider).preferences.ignoredTagName,
        'v0.2.0',
      );
    });

    testWidgets('BrowseShell 在发现可更新版本时在「设置」图标展示樱花粉红点，跳过后消失', (tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(1280, 760);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final stubService = _StubUpdaterService(
        nextRelease: const AppReleaseInfo(
          tagName: 'v0.2.0',
          releaseUrl:
              'https://github.com/SumilerJR/bangumi-player/releases/tag/v0.2.0',
          assetFileName: 'bangumi-player-0.2.0-macos.dmg',
        ),
      );
      final prefsStore = _InMemoryPrefsStore();
      final container = ProviderContainer(
        overrides: [
          appUpdaterServiceProvider.overrideWithValue(stubService),
          appUpdatePreferencesStoreProvider.overrideWithValue(prefsStore),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: BrowseShell(
              location: '/',
              immersiveMacTitleBar: false,
              child: SizedBox.expand(),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.byKey(const Key('settings_update_badge_dot')), findsNothing);

      await container
          .read(appUpdateControllerProvider.notifier)
          .checkForUpdate(manual: true);
      await tester.pump();
      expect(find.byKey(const Key('settings_update_badge_dot')), findsOneWidget);

      await container
          .read(appUpdateControllerProvider.notifier)
          .ignoreCurrentRelease();
      await tester.pump();
      expect(find.byKey(const Key('settings_update_badge_dot')), findsNothing);
    });

    testWidgets('AppUpdateDialog 正确呈现发现新版本 → 下载进度 → 校验就绪全流程', (tester) async {
      final tempDir = Directory.systemTemp.createTempSync('upd_dlg_');
      addTearDown(() => tempDir.deleteSync(recursive: true));
      final readyFile = File(p.join(tempDir.path, 'bangumi-player-0.2.0-macos.dmg'))
        ..writeAsBytesSync([1, 2, 3]);

      final pendingDownload = Completer<File>();
      final stubService = _StubUpdaterService(
        nextRelease: const AppReleaseInfo(
          tagName: 'v0.2.0',
          releaseUrl:
              'https://github.com/SumilerJR/bangumi-player/releases/tag/v0.2.0',
          assetFileName: 'bangumi-player-0.2.0-macos.dmg',
        ),
        downloadedFile: readyFile,
      )..pendingDownload = pendingDownload;
      final prefsStore = _InMemoryPrefsStore();

      final container = ProviderContainer(
        overrides: [
          appUpdaterServiceProvider.overrideWithValue(stubService),
          appUpdatePreferencesStoreProvider.overrideWithValue(prefsStore),
        ],
      );
      addTearDown(container.dispose);

      await container
          .read(appUpdateControllerProvider.notifier)
          .checkForUpdate(manual: true);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: Scaffold(body: AppUpdateDialog()),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('发现新版本'), findsOneWidget);
      expect(find.text('v0.1.0  →  v0.2.0'), findsOneWidget);
      expect(find.text('立即下载'), findsOneWidget);

      await tester.tap(find.text('立即下载'));
      await tester.pump();

      expect(find.text('正在下载新版本'), findsOneWidget);
      expect(find.text('后台下载'), findsOneWidget);
      expect(find.text('40%'), findsOneWidget);

      pendingDownload.complete(readyFile);
      await tester.pump();
      await tester.pump();

      expect(find.text('更新包已就绪'), findsOneWidget);
      expect(find.text('立即安装并重启'), findsOneWidget);
    });

    testWidgets('SettingsPage 展示自动更新卡片，支持切换后台下载开关与手动检查弹出更新框', (tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(1280, 900);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final stubService = _StubUpdaterService(
        nextRelease: const AppReleaseInfo(
          tagName: 'v0.2.0',
          releaseUrl:
              'https://github.com/SumilerJR/bangumi-player/releases/tag/v0.2.0',
          assetFileName: 'bangumi-player-0.2.0-macos.dmg',
        ),
      );
      final prefsStore = _InMemoryPrefsStore();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appUpdaterServiceProvider.overrideWithValue(stubService),
            appUpdatePreferencesStoreProvider.overrideWithValue(prefsStore),
            dandanAuthConfigProvider.overrideWith(_StaticDandanNotifier.new),
            bangumiSettingsProvider.overrideWith(_StaticBangumiNotifier.new),
            videoEnhancementConfigProvider
                .overrideWith(_StaticEnhancementNotifier.new),
            playbackPreferencesProvider
                .overrideWith(_StaticPlaybackPrefsNotifier.new),
          ],
          child: const MaterialApp(home: SettingsPage()),
        ),
      );
      await tester.pumpAndSettle();

      // 切换至「关于与更新」顶部 Tab 展示自动更新卡片
      await tester.tap(find.text('关于与更新'));
      await tester.pumpAndSettle();

      expect(find.text('应用版本与自动更新'), findsOneWidget);
      expect(find.text('检查更新'), findsOneWidget);

      // 切换「发现新版本时后台静默下载」开关并持久化
      await tester.tap(find.text('发现新版本时后台静默下载'));
      await tester.pumpAndSettle();
      expect((await prefsStore.load()).autoDownloadInBackground, isTrue);

      // 点击「检查更新」自动弹出 AppUpdateDialog
      await tester.tap(find.text('检查更新'));
      await tester.pumpAndSettle();
      expect(find.byType(AppUpdateDialog), findsOneWidget);
      expect(find.text('v0.1.0  →  v0.2.0'), findsOneWidget);
    });
  });
}
