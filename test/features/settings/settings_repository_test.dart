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
}
