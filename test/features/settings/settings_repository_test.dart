import 'dart:io';

import 'package:bangumi_player/core/network/dandan_auth_interceptor.dart';
import 'package:bangumi_player/features/settings/data/settings_repository.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

/// 模拟 macOS 无付费开发者签名时 Data Protection Keychain 写入抛 -34018、读取返回 null 的真实场景。
class _UnentitledMacKeychainStorage extends Fake
    implements FlutterSecureStorage {
  @override
  Future<void> write({
    required String key,
    required String? value,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    throw PlatformException(
      code: 'Unexpected security result code',
      message: 'Code: -34018, Message: A required entitlement isn\'t present.',
      details: -34018,
    );
  }

  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    return null;
  }
}

/// 统计钥匙串调用次数的替身，用于验证 macOS 默认模式下零钥匙串调用（彻底不弹系统密码框）。
class _SpySecureStorage extends Fake implements FlutterSecureStorage {
  int readCalls = 0;
  int writeCalls = 0;

  @override
  Future<void> write({
    required String key,
    required String? value,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    writeCalls += 1;
  }

  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    readCalls += 1;
    return null;
  }
}

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('settings_repo_test_');
  });

  tearDown(() async {
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('macOS 钥匙串抛 -34018 权限异常时自动回退 0600 本地存储，保存、读取与清空均一致', () async {
    final repo = SettingsRepository(
      storage: _UnentitledMacKeychainStorage(),
      supportDirProvider: () async => tempDir,
    );

    const savedConfig = DandanAuthConfig(
      customProxyUrl: 'https://bangumi-danmu-api.vercel.app/m2gZ68LndKZDM0dUZI9mJy15',
      skipSignatureWhenUsingProxy: true,
    );
    await repo.saveDandanAuthConfig(savedConfig);

    final loaded = await repo.loadDandanAuthConfig();
    expect(loaded.isConfigured, isTrue);
    expect(
      loaded.customProxyUrl,
      equals('https://bangumi-danmu-api.vercel.app/m2gZ68LndKZDM0dUZI9mJy15'),
    );

    // 清空后应准确读回空串，不残留旧值
    await repo.saveDandanAuthConfig(const DandanAuthConfig());
    final cleared = await repo.loadDandanAuthConfig();
    expect(cleared.isConfigured, isFalse);
    expect(cleared.customProxyUrl, isEmpty);
  });

  test('macOS 默认跳过系统钥匙串，零 Keychain 调用直接读写 0600 本地私有文件', () async {
    if (Platform.isMacOS) {
      final defaultRepo = SettingsRepository(
        supportDirProvider: () async => tempDir,
      );
      expect(defaultRepo.usesLocalFileOnly, isTrue);
    }

    final spy = _SpySecureStorage();
    final repo = SettingsRepository(
      storage: spy,
      supportDirProvider: () async => tempDir,
      useLocalFileOnly: true,
    );

    await repo.saveDandanAuthConfig(
      const DandanAuthConfig(
        appId: 'my-id',
        appSecret: 'my-secret',
        customProxyUrl: 'https://proxy.example/token',
        skipSignatureWhenUsingProxy: false,
      ),
    );
    await repo.saveBangumiConfig(
      const BangumiSettingsConfig(
        personalAccessToken: 'bgm-pat-token',
        syncThreshold: 0.9,
      ),
    );

    final dandan = await repo.loadDandanAuthConfig();
    final bangumi = await repo.loadBangumiConfig();
    expect(dandan.appId, 'my-id');
    expect(dandan.appSecret, 'my-secret');
    expect(dandan.customProxyUrl, 'https://proxy.example/token');
    expect(dandan.skipSignatureWhenUsingProxy, isFalse);
    expect(bangumi.personalAccessToken, 'bgm-pat-token');
    expect(bangumi.syncThreshold, closeTo(0.9, 0.001));

    // 全程不触碰系统钥匙串，彻底杜绝 macOS 密码弹窗
    expect(spy.readCalls, 0);
    expect(spy.writeCalls, 0);
  });

  test('PlaybackPreferencesConfig 正确持久化与回退默认截图路径命名模板', () async {
    final repo = SettingsRepository(
      storage: _SpySecureStorage(),
      supportDirProvider: () async => tempDir,
      useLocalFileOnly: true,
    );

    final initial = await repo.loadPlaybackPreferences();
    expect(
      initial.screenshotPathTemplate,
      PlaybackPreferencesConfig.defaultScreenshotPathTemplate,
    );

    const customTemplate = '{title}-{subject_id}/{ep}_{ep_title}_{pos}_{danmaku}';
    await repo.savePlaybackPreferences(
      initial.copyWith(
        screenshotDirectory: '/tmp/anime-shots',
        screenshotPathTemplate: customTemplate,
      ),
    );

    final loaded = await repo.loadPlaybackPreferences();
    expect(loaded.screenshotDirectory, '/tmp/anime-shots');
    expect(loaded.screenshotPathTemplate, customTemplate);

    // 传入空模板时自动安全回退默认模板
    await repo.savePlaybackPreferences(
      loaded.copyWith(screenshotPathTemplate: '   '),
    );
    final reset = await repo.loadPlaybackPreferences();
    expect(
      reset.screenshotPathTemplate,
      PlaybackPreferencesConfig.defaultScreenshotPathTemplate,
    );
  });
}
