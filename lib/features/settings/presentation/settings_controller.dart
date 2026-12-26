import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/dandan_auth_interceptor.dart';
import '../../bangumi/domain/bangumi_models.dart';
import '../data/settings_repository.dart';
import '../domain/app_shortcuts.dart';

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

/// 启动阶段预加载的初始 Bangumi API 模式（默认 `v0`，可在 `main.dart` 或测试中覆写）。
final initialBangumiApiModeProvider = Provider<BangumiApiMode>(
  (_) => BangumiApiMode.v0,
);

/// 全局生效的 Bangumi API 模式（`v0` 默认 / `p1` 新站接口），切换后所有 Bangumi 服务实时重建生效。
final bangumiApiModeProvider =
    NotifierProvider<BangumiApiModeNotifier, BangumiApiMode>(
  BangumiApiModeNotifier.new,
);

class BangumiApiModeNotifier extends Notifier<BangumiApiMode> {
  @override
  BangumiApiMode build() {
    return ref.watch(initialBangumiApiModeProvider);
  }

  void setMode(BangumiApiMode mode) {
    if (state != mode) {
      state = mode;
    }
  }
}

final bangumiSettingsProvider =
    AsyncNotifierProvider<BangumiSettingsNotifier, BangumiSettingsConfig>(
  BangumiSettingsNotifier.new,
);

class BangumiSettingsNotifier extends AsyncNotifier<BangumiSettingsConfig> {
  @override
  Future<BangumiSettingsConfig> build() async {
    final loaded =
        await ref.read(settingsRepositoryProvider).loadBangumiConfig();
    if (ref.mounted) {
      ref.read(bangumiApiModeProvider.notifier).setMode(loaded.apiMode);
    }
    return loaded;
  }

  Future<void> save(BangumiSettingsConfig config) async {
    state = const AsyncLoading();
    try {
      await ref.read(settingsRepositoryProvider).saveBangumiConfig(config);
      ref.read(bangumiApiModeProvider.notifier).setMode(config.apiMode);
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

final appShortcutsProvider =
    NotifierProvider<AppShortcutsNotifier, AppShortcutsConfig>(
  AppShortcutsNotifier.new,
);

class AppShortcutsNotifier extends Notifier<AppShortcutsConfig> {
  bool _loaded = false;
  bool _mutatedLocally = false;

  @override
  AppShortcutsConfig build() {
    _loaded = false;
    _mutatedLocally = false;
    if (!Platform.environment.containsKey('FLUTTER_TEST')) {
      unawaited(ensureLoaded());
    }
    return AppShortcutsConfig.defaults();
  }

  Future<void> ensureLoaded() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final loaded =
          await ref.read(settingsRepositoryProvider).loadShortcutsConfig();
      if (!ref.mounted || _mutatedLocally) return;
      if (loaded != state) {
        state = loaded;
      }
    } catch (_) {}
  }

  Future<void> setBinding(
    AppShortcutAction action,
    ShortcutBinding binding,
  ) async {
    _mutatedLocally = true;
    final next = state.withBinding(action, binding);
    state = next;
    await ref.read(settingsRepositoryProvider).saveShortcutsConfig(next);
  }

  Future<void> resetAction(AppShortcutAction action) async {
    _mutatedLocally = true;
    final next = state.resetAction(action);
    state = next;
    await ref.read(settingsRepositoryProvider).saveShortcutsConfig(next);
  }

  Future<void> resetAll() async {
    _mutatedLocally = true;
    final next = AppShortcutsConfig.defaults();
    state = next;
    await ref.read(settingsRepositoryProvider).saveShortcutsConfig(next);
  }
}
