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
    try {
      await ref.read(settingsRepositoryProvider).saveDandanAuthConfig(config);
      state = AsyncData(config);
    } catch (e, st) {
      state = AsyncError(e, st);
      rethrow;
    }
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
    try {
      await ref.read(settingsRepositoryProvider).saveBangumiConfig(config);
      state = AsyncData(config);
    } catch (e, st) {
      state = AsyncError(e, st);
      rethrow;
    }
  }
}

final videoEnhancementConfigProvider =
    AsyncNotifierProvider<VideoEnhancementNotifier, VideoEnhancementConfig>(
  VideoEnhancementNotifier.new,
);

class VideoEnhancementNotifier extends AsyncNotifier<VideoEnhancementConfig> {
  @override
  Future<VideoEnhancementConfig> build() {
    return ref.read(settingsRepositoryProvider).loadVideoEnhancementConfig();
  }

  Future<void> save(VideoEnhancementConfig config) async {
    state = const AsyncLoading();
    try {
      await ref
          .read(settingsRepositoryProvider)
          .saveVideoEnhancementConfig(config);
      state = AsyncData(config);
    } catch (e, st) {
      state = AsyncError(e, st);
      rethrow;
    }
  }
}

final playbackPreferencesProvider = AsyncNotifierProvider<
    PlaybackPreferencesNotifier, PlaybackPreferencesConfig>(
  PlaybackPreferencesNotifier.new,
);

class PlaybackPreferencesNotifier
    extends AsyncNotifier<PlaybackPreferencesConfig> {
  @override
  Future<PlaybackPreferencesConfig> build() {
    return ref.read(settingsRepositoryProvider).loadPlaybackPreferences();
  }

  Future<void> save(PlaybackPreferencesConfig config) async {
    state = AsyncData(config);
    await ref.read(settingsRepositoryProvider).savePlaybackPreferences(config);
  }
}
