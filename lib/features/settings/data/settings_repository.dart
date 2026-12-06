import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../../core/network/dandan_auth_interceptor.dart';

class SettingsKeys {
  const SettingsKeys._();

  static const dandanAppId = 'dandan_app_id';
  static const dandanAppSecret = 'dandan_app_secret';
  static const dandanProxyUrl = 'dandan_proxy_url';
  static const dandanSkipSignatureOnProxy = 'dandan_skip_signature_on_proxy';
}

class SettingsRepository {
  SettingsRepository({FlutterSecureStorage? storage})
      : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;

  Future<DandanAuthConfig> loadDandanAuthConfig() async {
    final appId = await _storage.read(key: SettingsKeys.dandanAppId) ?? '';
    final appSecret =
        await _storage.read(key: SettingsKeys.dandanAppSecret) ?? '';
    final proxyUrl =
        await _storage.read(key: SettingsKeys.dandanProxyUrl) ?? '';
    final skipRaw =
        await _storage.read(key: SettingsKeys.dandanSkipSignatureOnProxy);
    final skipSignature = skipRaw == null ? true : skipRaw == 'true';

    return DandanAuthConfig(
      appId: appId,
      appSecret: appSecret,
      customProxyUrl: proxyUrl,
      skipSignatureWhenUsingProxy: skipSignature,
    );
  }

  Future<void> saveDandanAuthConfig(DandanAuthConfig config) async {
    await _storage.write(
      key: SettingsKeys.dandanAppId,
      value: config.appId.trim(),
    );
    await _storage.write(
      key: SettingsKeys.dandanAppSecret,
      value: config.appSecret.trim(),
    );
    await _storage.write(
      key: SettingsKeys.dandanProxyUrl,
      value: config.customProxyUrl.trim(),
    );
    await _storage.write(
      key: SettingsKeys.dandanSkipSignatureOnProxy,
      value: config.skipSignatureWhenUsingProxy.toString(),
    );
  }
}

final settingsRepositoryProvider = Provider<SettingsRepository>((ref) {
  return SettingsRepository();
});
