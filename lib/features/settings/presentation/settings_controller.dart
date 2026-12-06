import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/dandan_auth_interceptor.dart';
import '../data/settings_repository.dart';

final dandanAuthConfigProvider =
    AsyncNotifierProvider<DandanAuthConfigNotifier, DandanAuthConfig>(
  DandanAuthConfigNotifier.new,
);

class DandanAuthConfigNotifier extends AsyncNotifier<DandanAuthConfig> {
  @override
  Future<DandanAuthConfig> build() {
    return ref.read(settingsRepositoryProvider).loadDandanAuthConfig();
  }

  Future<void> save(DandanAuthConfig config) async {
    state = const AsyncLoading();
    state = await AsyncValue.guard(() async {
      await ref.read(settingsRepositoryProvider).saveDandanAuthConfig(config);
      return config;
    });
  }
}

final bangumiSettingsProvider =
    AsyncNotifierProvider<BangumiSettingsNotifier, BangumiSettingsConfig>(
  BangumiSettingsNotifier.new,
);

class BangumiSettingsNotifier extends AsyncNotifier<BangumiSettingsConfig> {
  @override
  Future<BangumiSettingsConfig> build() {
    return ref.read(settingsRepositoryProvider).loadBangumiConfig();
  }

  Future<void> save(BangumiSettingsConfig config) async {
    state = const AsyncLoading();
    state = await AsyncValue.guard(() async {
      await ref.read(settingsRepositoryProvider).saveBangumiConfig(config);
      return config;
    });
  }
}
