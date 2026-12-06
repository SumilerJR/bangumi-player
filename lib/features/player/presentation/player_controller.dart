import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:window_manager/window_manager.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/player/mpv_player_engine.dart';
import '../../../core/player/player_engine.dart';
import '../../../core/utils/episode_parser.dart';
import '../../../core/utils/file_hash_util.dart';
import '../../danmaku/presentation/danmaku_controller.dart';

class PlayerViewState {
  const PlayerViewState({
    this.filePath,
    this.fileName,
    this.parsedEpisode,
    this.fileHash16mb,
    this.isHashing = false,
    this.isFullscreen = false,
    this.errorMessage,
  });

  final String? filePath;
  final String? fileName;
  final double? parsedEpisode;
  final String? fileHash16mb;
  final bool isHashing;
  final bool isFullscreen;
  final String? errorMessage;

  PlayerViewState copyWith({
    String? filePath,
    String? fileName,
    double? parsedEpisode,
    bool clearParsedEpisode = false,
    String? fileHash16mb,
    bool clearFileHash = false,
    bool? isHashing,
    bool? isFullscreen,
    String? errorMessage,
    bool clearError = false,
  }) {
    return PlayerViewState(
      filePath: filePath ?? this.filePath,
      fileName: fileName ?? this.fileName,
      parsedEpisode:
          clearParsedEpisode ? null : (parsedEpisode ?? this.parsedEpisode),
      fileHash16mb:
          clearFileHash ? null : (fileHash16mb ?? this.fileHash16mb),
      isHashing: isHashing ?? this.isHashing,
      isFullscreen: isFullscreen ?? this.isFullscreen,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

final playerEngineProvider = Provider<MpvPlayerEngine>((ref) {
  final engine = MpvPlayerEngine();
  ref.onDispose(engine.dispose);
  return engine;
});

final playerControllerProvider =
    NotifierProvider<PlayerController, PlayerViewState>(PlayerController.new);

class PlayerController extends Notifier<PlayerViewState> {
  PlayerEngine get _engine => ref.read(playerEngineProvider);

  @override
  PlayerViewState build() => const PlayerViewState();

  static bool isSupportedVideoFile(String filePath) {
    final ext = p.extension(filePath).toLowerCase();
    return AppConstants.supportedVideoExtensions.contains(ext);
  }

  Future<void> openFile(String filePath, {Duration? startPosition}) async {
    final fileName = p.basename(filePath);
    final parsedEpisode = EpisodeParser.parse(fileName);

    ref.read(danmakuControllerProvider.notifier).resetForNewFile();

    state = state.copyWith(
      filePath: filePath,
      fileName: fileName,
      parsedEpisode: parsedEpisode,
      clearParsedEpisode: parsedEpisode == null,
      clearFileHash: true,
      isHashing: true,
      clearError: true,
    );

    try {
      await _engine.open(filePath, startPosition: startPosition);
    } catch (e) {
      state = state.copyWith(
        isHashing: false,
        errorMessage: '无法打开视频文件: $e',
      );
      return;
    }

    // Compute 16MB MD5 in background Isolate without blocking playback or UI.
    try {
      final hash = await FileHashUtil.computeFirst16MbMd5(filePath);
      if (state.filePath != filePath) return;

      state = state.copyWith(fileHash16mb: hash, isHashing: false);

      // Automatically trigger DanDanPlay match & danmaku loading.
      await ref.read(danmakuControllerProvider.notifier).loadForFile(
            filePath: filePath,
            fileHash16mb: hash,
            durationSeconds: _engine.currentDuration.inSeconds,
            parsedEpisode: parsedEpisode,
          );
    } catch (_) {
      if (state.filePath == filePath) {
        state = state.copyWith(isHashing: false);
      }
    }
  }

  Future<void> togglePlayOrPause() => _engine.playOrPause();

  Future<void> seekRelative(Duration delta) async {
    final target = _engine.currentPosition + delta;
    final duration = _engine.currentDuration;
    if (target.isNegative) {
      await _engine.seek(Duration.zero);
    } else if (duration > Duration.zero && target > duration) {
      await _engine.seek(duration);
    } else {
      await _engine.seek(target);
    }
  }

  Future<void> adjustVolume(double delta) {
    return _engine.setVolume(_engine.currentVolume + delta);
  }

  Future<void> setVolume(double volume) => _engine.setVolume(volume);

  Future<void> setRate(double rate) => _engine.setRate(rate);

  Future<void> toggleFullscreen() async {
    if (!kIsWeb && (Platform.isMacOS || Platform.isWindows || Platform.isLinux)) {
      final window = WindowManager.instance.getCurrent();
      final next = !state.isFullscreen;
      if (window != null) {
        window.isFullScreen = next;
      }
      state = state.copyWith(isFullscreen: next);
    }
  }

  Future<void> exitFullscreen() async {
    if (state.isFullscreen &&
        !kIsWeb &&
        (Platform.isMacOS || Platform.isWindows || Platform.isLinux)) {
      final window = WindowManager.instance.getCurrent();
      if (window != null) {
        window.isFullScreen = false;
      }
      state = state.copyWith(isFullscreen: false);
    }
  }
}
