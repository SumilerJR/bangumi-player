import 'dart:async';
import 'dart:io';

import 'package:bangumi_player/core/database/app_database.dart';
import 'package:bangumi_player/core/player/mpv_player_engine.dart';
import 'package:bangumi_player/core/player/player_engine.dart';
import 'package:bangumi_player/features/bangumi/data/bangumi_collection_service.dart';
import 'package:bangumi_player/features/bangumi/data/bangumi_repository.dart';
import 'package:bangumi_player/features/bangumi/data/bangumi_subject_detail_service.dart';
import 'package:bangumi_player/features/bangumi/domain/bangumi_models.dart';
import 'package:bangumi_player/features/bangumi/presentation/collection_providers.dart';
import 'package:bangumi_player/features/danmaku/data/danmaku_repository.dart';
import 'package:bangumi_player/features/player/presentation/player_controller.dart';
import 'package:bangumi_player/features/settings/data/settings_repository.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit_video/media_kit_video.dart';

class _StateMachineFakeEngine extends Fake implements MpvPlayerEngine {
  final positionCtrl = StreamController<Duration>.broadcast();
  final durationCtrl = StreamController<Duration>.broadcast();
  final playingCtrl = StreamController<bool>.broadcast();
  final completedCtrl = StreamController<bool>.broadcast();
  final rateCtrl = StreamController<double>.broadcast();
  final volumeCtrl = StreamController<double>.broadcast();
  final _vcNotifier = ValueNotifier<VideoController?>(null);

  Duration _position = Duration.zero;
  Duration _duration = const Duration(minutes: 24);
  bool _playing = false;
  bool resetPositionOnHibernate = false;

  @override
  ValueListenable<VideoController?> get videoControllerListenable =>
      _vcNotifier;

  @override
  Stream<Duration> get positionStream => positionCtrl.stream;

  @override
  Stream<Duration> get durationStream => durationCtrl.stream;

  @override
  Stream<bool> get playingStream => playingCtrl.stream;

  @override
  Stream<bool> get completedStream => completedCtrl.stream;

  @override
  Stream<double> get rateStream => rateCtrl.stream;

  @override
  Stream<double> get volumeStream => volumeCtrl.stream;

  @override
  Duration get currentPosition => _position;

  @override
  Duration get currentDuration => _duration;

  @override
  bool get isPlaying => _playing;

  @override
  double get currentRate => 1.0;

  @override
  double get currentVolume => 100.0;

  @override
  List<PlayerSubtitleOption> get currentSubtitleTracks =>
      const [PlayerSubtitleOption.off];

  @override
  String get activeSubtitleId => 'no';

  @override
  Stream<List<PlayerSubtitleOption>> get subtitleTracksStream =>
      const Stream.empty();

  @override
  Stream<String> get activeSubtitleIdStream => const Stream.empty();

  @override
  Future<void> applyHardwareDecode(HardwareDecodeMode mode) async {}

  @override
  Future<void> applyShaderPreset(ShaderPreset preset) async {}

  @override
  Future<void> applyInterpolation(
    InterpolationMode mode, {
    String? customVfScript,
  }) async {}

  @override
  Future<void> open(
    String filePath, {
    Duration? startPosition,
    bool autoPlay = true,
  }) async {
    _position = startPosition ?? Duration.zero;
    _duration = const Duration(minutes: 24);
    _playing = autoPlay;
  }

  @override
  Future<void> play() async {
    _playing = true;
    playingCtrl.add(true);
  }

  @override
  Future<void> pause() async {
    _playing = false;
    playingCtrl.add(false);
  }

  @override
  Future<void> hibernate() async {
    if (resetPositionOnHibernate) {
      _position = Duration.zero;
      _duration = Duration.zero;
    }
  }

  void emitPosition(Duration pos) {
    _position = pos;
    positionCtrl.add(pos);
  }

  void emitCompleted() {
    completedCtrl.add(true);
  }

  Future<void> closeAll() async {
    _vcNotifier.dispose();
    await positionCtrl.close();
    await durationCtrl.close();
    await playingCtrl.close();
    await completedCtrl.close();
    await rateCtrl.close();
    await volumeCtrl.close();
  }
}

class _StubDanmakuRepo extends Fake implements DanmakuRepository {
  int? dandanAnimeId;

  @override
  Future<DanmakuLoadResult?> loadForLocalFile({
    required String filePath,
    required String fileHash16mb,
    required int durationSeconds,
    double? parsedEpisode,
    bool forceRefreshComments = false,
    DanmakuTracksProgressCallback? onProgress,
  }) async {
    return DanmakuLoadResult(
      dandanEpisodeId: dandanAnimeId == null ? 0 : 9001,
      dandanAnimeId: dandanAnimeId,
      comments: const [],
      fromCache: false,
      matchSource: dandanAnimeId == null ? 'none' : 'hash',
      skippedUnconfigured: dandanAnimeId == null,
    );
  }
}

class _SpyBangumiRepo extends Fake implements BangumiRepository {
  final List<({String filePath, double ratio})> syncCalls = [];
  int replayCalls = 0;

  Future<BangumiSyncOutcome> Function(String filePath, double ratio)? onSync;
  Future<void> Function(String filePath, int dandanAnimeId, double? sort)?
  onResolveMapping;

  @override
  Future<BangumiSyncOutcome> trySyncEpisodeWatched({
    required String filePath,
    required double progressRatio,
  }) async {
    syncCalls.add((filePath: filePath, ratio: progressRatio));
    if (onSync != null) {
      return onSync!(filePath, progressRatio);
    }
    return BangumiSyncOutcome.synced;
  }

  @override
  Future<void> resolveAndCacheMapping({
    required String filePath,
    required int dandanAnimeId,
    double? episodeSort,
  }) async {
    if (onResolveMapping != null) {
      await onResolveMapping!(filePath, dandanAnimeId, episodeSort);
    }
  }

  @override
  Future<int> replaySyncQueue() async {
    replayCalls++;
    return 0;
  }
}

void main() {
  group('EpisodeSyncTracker 状态机纯逻辑', () {
    const dur = Duration(minutes: 24);

    test('从 00:00 正常连续播放跨越 85% 时立即放行，无多余等待', () {
      final tracker = EpisodeSyncTracker(session: 1, filePath: '/tmp/ep1.mkv');
      expect(tracker.isPendingPostJumpSettle, isFalse);

      // 连续播放（每 4 秒推进一次，始终 <= 5s）
      var pos = Duration.zero;
      var triggeredAt = Duration.zero;
      while (pos < dur) {
        pos += const Duration(seconds: 4);
        if (tracker.recordPositionAndCheckThreshold(
          position: pos,
          duration: dur,
          threshold: 0.85,
        )) {
          triggeredAt = pos;
          break;
        }
      }
      // 24min * 0.85 = 1224s (20:24)
      expect(triggeredAt, equals(const Duration(minutes: 20, seconds: 24)));
    });

    test('拖拽进度条超过 5 秒跳入高进度区需连续正向播放满 3 秒才放行，防误点格子', () {
      final tracker = EpisodeSyncTracker(session: 1, filePath: '/tmp/ep1.mkv');

      expect(
        tracker.recordPositionAndCheckThreshold(
          position: const Duration(minutes: 1),
          duration: dur,
          threshold: 0.85,
        ),
        isFalse,
      );

      // 直接拖到 22:00 (91.7%)
      expect(
        tracker.recordPositionAndCheckThreshold(
          position: const Duration(minutes: 22),
          duration: dur,
          threshold: 0.85,
        ),
        isFalse,
      );
      expect(tracker.isPendingPostJumpSettle, isTrue);
      // 刚拖入未满 3 秒立刻离开也不应误点格子
      expect(
        tracker.canAttemptLeave(
          position: const Duration(minutes: 22),
          duration: dur,
          threshold: 0.85,
        ),
        isFalse,
      );

      // 1 秒、2 秒仍不触发
      expect(
        tracker.recordPositionAndCheckThreshold(
          position: const Duration(minutes: 22, seconds: 1),
          duration: dur,
          threshold: 0.85,
        ),
        isFalse,
      );
      expect(
        tracker.recordPositionAndCheckThreshold(
          position: const Duration(minutes: 22, seconds: 2),
          duration: dur,
          threshold: 0.85,
        ),
        isFalse,
      );

      // 累计满 3 秒稳态放行
      expect(
        tracker.recordPositionAndCheckThreshold(
          position: const Duration(minutes: 22, seconds: 3),
          duration: dur,
          threshold: 0.85,
        ),
        isTrue,
      );
      expect(tracker.isPendingPostJumpSettle, isFalse);
    });

    test('从高进度续播打开（如回看截图）默认进入稳态保护，未连续播满 3 秒不触发', () {
      final tracker = EpisodeSyncTracker(
        session: 1,
        filePath: '/tmp/ep1.mkv',
        initialPosition: const Duration(minutes: 22),
      );
      expect(tracker.isPendingPostJumpSettle, isTrue);
      expect(
        tracker.canAttemptLeave(
          position: const Duration(minutes: 22),
          duration: dur,
          threshold: 0.85,
        ),
        isFalse,
      );
      expect(
        tracker.recordPositionAndCheckThreshold(
          position: const Duration(minutes: 22, seconds: 1),
          duration: dur,
          threshold: 0.85,
        ),
        isFalse,
      );
      expect(
        tracker.recordPositionAndCheckThreshold(
          position: const Duration(minutes: 22, seconds: 3),
          duration: dur,
          threshold: 0.85,
        ),
        isTrue,
      );
    });

    test('skippedRetryable 屏蔽高频 threshold 刷接口，仅允许低频离散触发源重试；syncing/终态严格互斥', () {
      final tracker = EpisodeSyncTracker(session: 1, filePath: '/tmp/ep1.mkv');

      tracker.markSyncing(EpisodeSyncTrigger.threshold);
      for (final trigger in EpisodeSyncTrigger.values) {
        expect(tracker.canAttempt(trigger), isFalse);
      }

      tracker.applyOutcome(BangumiSyncOutcome.skippedNoMapping);
      expect(tracker.phase, equals(EpisodeSyncPhase.skippedRetryable));
      expect(tracker.canAttempt(EpisodeSyncTrigger.threshold), isFalse);
      expect(tracker.canAttempt(EpisodeSyncTrigger.mappingReady), isTrue);
      expect(tracker.canAttempt(EpisodeSyncTrigger.completed), isTrue);
      expect(tracker.canAttempt(EpisodeSyncTrigger.leave), isTrue);

      // completed 执行失败后抑制紧随其后的自动切集 leave 双发
      tracker.markSyncing(EpisodeSyncTrigger.completed);
      tracker.applyOutcome(BangumiSyncOutcome.skippedNotWatching);
      expect(tracker.canAttempt(EpisodeSyncTrigger.leave), isFalse);
      expect(tracker.canAttempt(EpisodeSyncTrigger.mappingReady), isTrue);

      // 终态后彻底锁死
      tracker.markSyncing(EpisodeSyncTrigger.mappingReady);
      tracker.applyOutcome(BangumiSyncOutcome.synced);
      expect(tracker.isTerminal, isTrue);
      for (final trigger in EpisodeSyncTrigger.values) {
        expect(tracker.canAttempt(trigger), isFalse);
      }
    });
  });

  group('PlayerController 自动点格子状态机集成行为', () {
    late Directory tempDir;
    late File ep1;
    late File ep2;
    late AppDatabase db;
    late _StateMachineFakeEngine engine;
    late _StubDanmakuRepo danmakuRepo;
    late _SpyBangumiRepo bangumiSpy;
    late SettingsRepository settingsRepo;

    setUp(() async {
      tempDir = Directory.systemTemp.createTempSync('sync_sm_');
      ep1 = File('${tempDir.path}/Anime - 01.mkv')
        ..writeAsBytesSync(List<int>.filled(1024, 1));
      ep2 = File('${tempDir.path}/Anime - 02.mkv')
        ..writeAsBytesSync(List<int>.filled(1024, 2));
      db = AppDatabase(NativeDatabase.memory());
      engine = _StateMachineFakeEngine();
      danmakuRepo = _StubDanmakuRepo();
      bangumiSpy = _SpyBangumiRepo();
      settingsRepo = SettingsRepository(
        supportDirProvider: () async => tempDir,
        useLocalFileOnly: true,
      );
    });

    tearDown(() async {
      await engine.closeAll();
      await db.close();
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });

    ProviderContainer createContainer({
      void Function()? onCollectionsDoingBuilt,
    }) {
      return ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          playerEngineProvider.overrideWithValue(engine),
          danmakuRepositoryProvider.overrideWithValue(danmakuRepo),
          bangumiRepositoryProvider.overrideWithValue(bangumiSpy),
          settingsRepositoryProvider.overrideWithValue(settingsRepo),
          if (onCollectionsDoingBuilt != null)
            collectionsProvider(BangumiCollectionType.doing).overrideWith((_) {
              onCollectionsDoingBuilt();
              return const <AnimeCollection>[];
            }),
        ],
      );
    }

    Future<void> seedMedia(File file, {int? subjectId, int? episodeId, double ep = 1}) {
      return db.into(db.localMediaFiles).insert(
            LocalMediaFilesCompanion.insert(
              filePath: file.path,
              fileName: file.uri.pathSegments.last,
              fileSize: 1024,
              fileHash16mb: 'h_${ep.toInt()}',
              bgmSubjectId: Value(subjectId),
              bgmEpisodeId: Value(episodeId),
              episodeSort: Value(ep),
            ),
          );
    }

    test('skippedRetryable 不会被后续高频 position tick 刷接口，但播完 completed 会重试并顺带重放队列', () async {
      await seedMedia(ep1, subjectId: 400, episodeId: 4001, ep: 1);
      final container = createContainer();
      addTearDown(container.dispose);

      var callIndex = 0;
      bangumiSpy.onSync = (_, _) async {
        callIndex++;
        return callIndex == 1
            ? BangumiSyncOutcome.skippedNotWatching
            : BangumiSyncOutcome.synced;
      };

      final controller = container.read(playerControllerProvider.notifier);
      await controller.openFile(ep1.path);
      expect(container.read(playerControllerProvider).isPreparing, isFalse);

      // 跳至 21:00 并连续播满 3 秒触发首次 threshold
      engine.emitPosition(const Duration(minutes: 21));
      engine.emitPosition(const Duration(minutes: 21, seconds: 1));
      engine.emitPosition(const Duration(minutes: 21, seconds: 2));
      engine.emitPosition(const Duration(minutes: 21, seconds: 3));
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(bangumiSpy.syncCalls, hasLength(1));
      expect(
        controller.activeSyncTrackerForTesting?.phase,
        equals(EpisodeSyncPhase.skippedRetryable),
      );

      // 后续高频 tick 绝不重复刷接口
      for (var s = 4; s <= 10; s++) {
        engine.emitPosition(Duration(minutes: 21, seconds: s));
      }
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(bangumiSpy.syncCalls, hasLength(1));

      // 播完 completed 离散节点重试成功，并顺带触发 replaySyncQueue
      engine.emitCompleted();
      await Future<void>.delayed(const Duration(milliseconds: 30));

      expect(bangumiSpy.syncCalls, hasLength(2));
      expect(bangumiSpy.syncCalls.last.ratio, equals(1.0));
      expect(
        controller.activeSyncTrackerForTesting?.phase,
        equals(EpisodeSyncPhase.synced),
      );
      expect(bangumiSpy.replayCalls, equals(1));
    });

    test('后台异步映射补齐后回写 state 并自动触发 mappingReady 补偿点格子', () async {
      await seedMedia(ep1, subjectId: null, episodeId: null, ep: 1);
      danmakuRepo.dandanAnimeId = 888;
      final mappingGate = Completer<void>();

      bangumiSpy.onResolveMapping = (filePath, _, _) async {
        await mappingGate.future;
        await (db.update(db.localMediaFiles)
              ..where((t) => t.filePath.equals(filePath)))
            .write(
          const LocalMediaFilesCompanion(
            bgmSubjectId: Value(500),
            bgmEpisodeId: Value(5001),
          ),
        );
      };

      var mapped = false;
      bangumiSpy.onSync = (_, _) async {
        return mapped
            ? BangumiSyncOutcome.synced
            : BangumiSyncOutcome.skippedNoMapping;
      };

      final container = createContainer();
      addTearDown(container.dispose);

      final controller = container.read(playerControllerProvider.notifier);
      await controller.openFile(ep1.path);

      // 尚未落库时越过阈值 -> skippedRetryable
      engine.emitPosition(const Duration(minutes: 21));
      engine.emitPosition(const Duration(minutes: 21, seconds: 1));
      engine.emitPosition(const Duration(minutes: 21, seconds: 2));
      engine.emitPosition(const Duration(minutes: 21, seconds: 3));
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(bangumiSpy.syncCalls, hasLength(1));
      expect(
        controller.activeSyncTrackerForTesting?.phase,
        equals(EpisodeSyncPhase.skippedRetryable),
      );

      // 放行异步映射落库 -> 自动回写 state 并以 mappingReady 补偿同步成功
      mapped = true;
      mappingGate.complete();
      await Future<void>.delayed(const Duration(milliseconds: 40));

      final viewState = container.read(playerControllerProvider);
      expect(viewState.bgmSubjectId, equals(500));
      expect(viewState.bgmEpisodeId, equals(5001));
      expect(bangumiSpy.syncCalls, hasLength(2));
      expect(
        controller.activeSyncTrackerForTesting?.phase,
        equals(EpisodeSyncPhase.synced),
      );
      expect(viewState.syncStatusMessage, contains('已自动在 Bangumi 点亮本集'));
    });

    test('切集旧集 leave 同步回包会刷新上游追番与详情 Provider，但绝不污染新集 Toast 或 tracker', () async {
      await seedMedia(ep1, subjectId: 600, episodeId: 6001, ep: 1);
      await seedMedia(ep2, subjectId: 600, episodeId: 6002, ep: 2);

      var collectionsBuildCount = 0;
      final container = createContainer(
        onCollectionsDoingBuilt: () => collectionsBuildCount++,
      );
      addTearDown(container.dispose);

      // 订阅「在看」列表与番剧详情 Provider，以验证失效触发重拉
      final collectionsSub = container.listen(
        collectionsProvider(BangumiCollectionType.doing),
        (_, _) {},
      );
      addTearDown(collectionsSub.close);
      await container.read(collectionsProvider(BangumiCollectionType.doing).future);
      expect(collectionsBuildCount, equals(1));

      final leaveGate = Completer<BangumiSyncOutcome>();
      var ep1Calls = 0;
      bangumiSpy.onSync = (filePath, _) {
        if (filePath == ep1.path) {
          ep1Calls++;
          if (ep1Calls == 1) {
            return Future.value(BangumiSyncOutcome.skippedNoMapping);
          }
          return leaveGate.future;
        }
        return Future.value(BangumiSyncOutcome.synced);
      };

      final controller = container.read(playerControllerProvider.notifier);
      await controller.openFile(ep1.path);

      // 第 1 话播过阈值并落入 skippedRetryable
      engine.emitPosition(const Duration(minutes: 21));
      engine.emitPosition(const Duration(minutes: 21, seconds: 1));
      engine.emitPosition(const Duration(minutes: 21, seconds: 2));
      engine.emitPosition(const Duration(minutes: 21, seconds: 3));
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(ep1Calls, equals(1));

      // 切至第 2 话：触发第 1 话异步 leave 同步（挂起在 leaveGate）
      await controller.openFile(ep2.path);
      expect(ep1Calls, equals(2));
      expect(container.read(playerControllerProvider).filePath, equals(ep2.path));

      // 切集完成后放行第 1 话 leave 回包（synced）
      leaveGate.complete(BangumiSyncOutcome.synced);
      await Future<void>.delayed(const Duration(milliseconds: 40));

      // 上游「在看」列表已被 invalidate 并重拉
      expect(collectionsBuildCount, greaterThanOrEqualTo(2));
      expect(bangumiSpy.replayCalls, equals(1));

      // 但第 2 话的 syncStatusMessage 未被第 1 话污染，且第 2 话 tracker 仍为 idle
      final ep2State = container.read(playerControllerProvider);
      expect(ep2State.filePath, equals(ep2.path));
      expect(ep2State.syncStatusMessage, isNull);
      expect(
        controller.activeSyncTrackerForTesting?.phase,
        equals(EpisodeSyncPhase.idle),
      );
      // 确认 subjectDetailProvider 符号也被正常集成（无异常）
      expect(subjectDetailProvider(600), isNotNull);
    });

    test('pauseForNavigationExit 在 hibernate 清空引擎状态前快照进度并完成离场收尾点格子', () async {
      await seedMedia(ep1, subjectId: 700, episodeId: 7001, ep: 1);
      engine.resetPositionOnHibernate = true;

      var calls = 0;
      bangumiSpy.onSync = (_, _) async {
        calls++;
        return calls == 1
            ? BangumiSyncOutcome.skippedNoMapping
            : BangumiSyncOutcome.synced;
      };

      final container = createContainer();
      addTearDown(container.dispose);

      final controller = container.read(playerControllerProvider.notifier);
      await controller.openFile(ep1.path);

      // 播到 90% 且首次返回 skippedRetryable
      engine.emitPosition(const Duration(minutes: 21, seconds: 36));
      engine.emitPosition(const Duration(minutes: 21, seconds: 37));
      engine.emitPosition(const Duration(minutes: 21, seconds: 38));
      engine.emitPosition(const Duration(minutes: 21, seconds: 39));
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(calls, equals(1));

      // 离开播放页（hibernate 会把 engine position/duration 归零）
      await controller.pauseForNavigationExit();
      await Future<void>.delayed(const Duration(milliseconds: 30));

      expect(engine.currentPosition, equals(Duration.zero));
      expect(calls, equals(2));
      expect(bangumiSpy.syncCalls.last.ratio, greaterThanOrEqualTo(0.9));
      expect(
        controller.activeSyncTrackerForTesting?.phase,
        equals(EpisodeSyncPhase.synced),
      );
    });

    test('播放期间点击暂停立即落盘当前精确播放进度，不受 10 秒兜底写盘间隔限制', () async {
      await seedMedia(ep1, subjectId: 800, episodeId: 8001, ep: 1);

      final container = createContainer();
      addTearDown(container.dispose);

      final controller = container.read(playerControllerProvider.notifier);
      await controller.openFile(ep1.path);

      // 先推进一次触发首次进度保存（此时 _lastProgressSave 已刷新为当前时间）
      engine.emitPosition(const Duration(minutes: 5));
      await Future<void>.delayed(const Duration(milliseconds: 20));

      // 紧接着前进到 06:42 并暂停（距离上次定时落盘不足 10 秒），暂停瞬间必须立即保存 06:42
      const pausedAt = Duration(minutes: 6, seconds: 42);
      engine.emitPosition(pausedAt);
      await engine.pause();
      await Future<void>.delayed(const Duration(milliseconds: 40));

      final row = await (db.select(db.localMediaFiles)
            ..where((t) => t.filePath.equals(ep1.path)))
          .getSingle();
      expect(row.lastPositionMs, equals(pausedAt.inMilliseconds));
    });
  });
}
