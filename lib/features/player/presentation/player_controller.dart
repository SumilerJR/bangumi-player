import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:window_manager/window_manager.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/database/app_database.dart';
import '../../../core/player/mpv_player_engine.dart';
import '../../../core/player/player_engine.dart';
import '../../../core/utils/episode_parser.dart';
import '../../../core/utils/file_hash_util.dart';
import '../../bangumi/data/bangumi_repository.dart';
import '../../bangumi/domain/bangumi_models.dart';
import '../../danmaku/presentation/danmaku_controller.dart';
import '../../settings/data/settings_repository.dart';

class PlayerViewState {
  const PlayerViewState({
    this.filePath,
    this.fileName,
    this.parsedEpisode,
    this.fileHash16mb,
    this.isHashing = false,
    this.isFullscreen = false,
    this.syncStatusMessage,
    this.errorMessage,
  });

  final String? filePath;
  final String? fileName;
  final double? parsedEpisode;
  final String? fileHash16mb;
  final bool isHashing;
  final bool isFullscreen;
  final String? syncStatusMessage;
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
    String? syncStatusMessage,
    bool clearSyncStatus = false,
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
      syncStatusMessage: clearSyncStatus
          ? null
          : (syncStatusMessage ?? this.syncStatusMessage),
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

  StreamSubscription<Duration>? _positionSub;
  DateTime _lastProgressSave = DateTime.fromMillisecondsSinceEpoch(0);
  bool _syncAttemptedForCurrentFile = false;

  @override
  PlayerViewState build() {
    ref.onDispose(() {
      _positionSub?.cancel();
    });
    return const PlayerViewState();
  }

  static bool isSupportedVideoFile(String filePath) {
    final ext = p.extension(filePath).toLowerCase();
    return AppConstants.supportedVideoExtensions.contains(ext);
  }

  Future<void> openFile(String filePath, {Duration? startPosition}) async {
    await saveCurrentPlaybackPosition();

    final fileName = p.basename(filePath);
    final parsedEpisode = EpisodeParser.parse(fileName);
    _syncAttemptedForCurrentFile = false;

    ref.read(danmakuControllerProvider.notifier).resetForNewFile();

    // Look up saved resume position if caller did not specify one
    var resumePosition = startPosition;
    if (resumePosition == null) {
      final db = ref.read(appDatabaseProvider);
      final cached = await (db.select(db.localMediaFiles)
            ..where((t) => t.filePath.equals(filePath)))
          .getSingleOrNull();
      if (cached != null && cached.lastPositionMs > 3000) {
        resumePosition = Duration(milliseconds: cached.lastPositionMs);
      }
    }

    state = state.copyWith(
      filePath: filePath,
      fileName: fileName,
      parsedEpisode: parsedEpisode,
      clearParsedEpisode: parsedEpisode == null,
      clearFileHash: true,
      isHashing: true,
      clearSyncStatus: true,
      clearError: true,
    );

    try {
      await _engine.open(filePath, startPosition: resumePosition);
    } catch (e) {
      state = state.copyWith(
        isHashing: false,
        errorMessage: '无法打开视频文件: $e',
      );
      return;
    }

    _attachProgressWatcher(filePath);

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

      // Resolve Bangumi subject/episode mapping (read-only metadata pull).
      final dandanAnimeId = ref.read(danmakuControllerProvider).dandanAnimeId;
      if (dandanAnimeId != null && state.filePath == filePath) {
        try {
          await ref.read(bangumiRepositoryProvider).resolveAndCacheMapping(
                filePath: filePath,
                dandanAnimeId: dandanAnimeId,
                episodeSort: parsedEpisode,
              );
        } catch (_) {
          // Non-fatal: playback and danmaku continue normally if Bangumi is unreachable.
        }
      }
    } catch (_) {
      if (state.filePath == filePath) {
        state = state.copyWith(isHashing: false);
      }
    }
  }

  void _attachProgressWatcher(String filePath) {
    _positionSub?.cancel();
    _positionSub = _engine.positionStream.listen((position) async {
      if (state.filePath != filePath) return;
      final duration = _engine.currentDuration;
      if (duration <= Duration.zero) return;

      // Persist local resume position at most every 5 seconds.
      final now = DateTime.now();
      if (now.difference(_lastProgressSave) >= const Duration(seconds: 5)) {
        _lastProgressSave = now;
        await _persistPosition(filePath, position, duration);
      }

      // Check Bangumi watching-only auto-sync threshold once per playback session.
      if (!_syncAttemptedForCurrentFile) {
        final ratio = position.inMilliseconds / duration.inMilliseconds;
        final threshold =
            (await ref.read(settingsRepositoryProvider).loadBangumiConfig())
                .syncThreshold;
        if (ratio >= threshold) {
          _syncAttemptedForCurrentFile = true;
          final outcome = await ref
              .read(bangumiRepositoryProvider)
              .trySyncEpisodeWatched(
                filePath: filePath,
                progressRatio: ratio,
              );

          if (state.filePath != filePath) return;
          final msg = switch (outcome) {
            BangumiSyncOutcome.synced => '已自动在 Bangumi 点亮本集（看过）',
            BangumiSyncOutcome.queuedOffline => '网络异常，本集已加入离线点格子队列',
            BangumiSyncOutcome.skippedNotWatching =>
              '该番剧在 Bangumi 非「在看」状态，已跳过点格子',
            _ => null,
          };
          if (msg != null) {
            state = state.copyWith(syncStatusMessage: msg);
          }
        }
      }
    });
  }

  Future<void> saveCurrentPlaybackPosition() async {
    final filePath = state.filePath;
    if (filePath == null) return;
    await _persistPosition(
      filePath,
      _engine.currentPosition,
      _engine.currentDuration,
    );
  }

  Future<void> _persistPosition(
    String filePath,
    Duration position,
    Duration duration,
  ) async {
    try {
      final db = ref.read(appDatabaseProvider);
      await (db.update(db.localMediaFiles)
            ..where((t) => t.filePath.equals(filePath)))
          .write(
        LocalMediaFilesCompanion(
          lastPositionMs: Value(position.inMilliseconds),
          durationMs: duration.inMilliseconds > 0
              ? Value(duration.inMilliseconds)
              : const Value.absent(),
          lastPlayedAt: Value(DateTime.now()),
        ),
      );
    } catch (_) {
      // Ignore transient DB write failures during shutdown.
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
