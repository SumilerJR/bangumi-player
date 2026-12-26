import 'dart:async';
import 'dart:io';

import 'package:bangumi_player/app/browse_shell.dart';
import 'package:bangumi_player/core/database/app_database.dart';
import 'package:bangumi_player/core/player/mpv_player_engine.dart';
import 'package:bangumi_player/core/player/player_engine.dart';
import 'package:bangumi_player/features/bangumi/data/bangumi_repository.dart';
import 'package:bangumi_player/features/bangumi/domain/bangumi_models.dart';
import 'package:bangumi_player/features/danmaku/data/danmaku_repository.dart';
import 'package:bangumi_player/features/player/presentation/player_controller.dart';
import 'package:bangumi_player/features/player/presentation/player_page.dart';
import 'package:bangumi_player/features/settings/data/settings_repository.dart';
import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../../helpers/desktop_drop.dart';

class _AutoNextFakeEngine extends Fake implements MpvPlayerEngine {
  final positionCtrl = StreamController<Duration>.broadcast();
  final durationCtrl = StreamController<Duration>.broadcast();
  final playingCtrl = StreamController<bool>.broadcast();
  final completedCtrl = StreamController<bool>.broadcast();
  final rateCtrl = StreamController<double>.broadcast();
  final volumeCtrl = StreamController<double>.broadcast();
  final _vcNotifier = ValueNotifier<VideoController?>(null);

  final List<String> openedPaths = [];
  Duration _position = Duration.zero;
  Duration _duration = const Duration(minutes: 24);
  bool _playing = false;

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
    openedPaths.add(filePath);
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
  Future<void> hibernate() async {}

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

class _NoopDanmakuRepo extends Fake implements DanmakuRepository {
  @override
  Future<DanmakuLoadResult?> loadForLocalFile({
    required String filePath,
    required String fileHash16mb,
    required int durationSeconds,
    double? parsedEpisode,
    bool forceRefreshComments = false,
    DanmakuTracksProgressCallback? onProgress,
  }) async {
    return const DanmakuLoadResult(
      dandanEpisodeId: 0,
      dandanAnimeId: null,
      comments: [],
      fromCache: false,
      matchSource: 'none',
      skippedUnconfigured: true,
    );
  }
}

class _NoopBangumiRepo extends Fake implements BangumiRepository {
  final List<String> syncedPaths = <String>[];

  @override
  Future<BangumiSyncOutcome> trySyncEpisodeWatched({
    required String filePath,
    required double progressRatio,
  }) async {
    syncedPaths.add(filePath);
    return BangumiSyncOutcome.synced;
  }

  @override
  Future<int> replaySyncQueue() async => 0;
}

void main() {
  setUpDesktopDropForTests();

  group('接近播完切集提示、播完自动连播与切集播报', () {
    test('EpisodeSwitchNotice 区分自动切换与点击切换并播报当前第几集', () {
      const manual = EpisodeSwitchNotice(
        seq: 1,
        fileName: 'anime_04.mkv',
        isAutoNext: false,
        episodeLabel: '第 04 话',
      );
      expect(manual.toastMessage, '已切换到下一集 · 当前是第 04 话');

      const auto = EpisodeSwitchNotice(
        seq: 2,
        fileName: 'anime_05.mkv',
        isAutoNext: true,
        episodeLabel: '第 05 话',
      );
      expect(auto.toastMessage, '已自动切换到下一集 · 当前是第 05 话');
    });

    testWidgets('临近最后 15 秒弹出切集提示，点击切换与播完自动切换均弹出顶部「已切换到下一集」播报', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(1280, 760);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final tempDir = Directory.systemTemp.createTempSync('autonext_');
      addTearDown(() {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });
      final ep1 = File('${tempDir.path}/[Sub] TestAnime - 01.mkv')
        ..writeAsBytesSync(List<int>.filled(1024, 1));
      final ep2 = File('${tempDir.path}/[Sub] TestAnime - 02.mkv')
        ..writeAsBytesSync(List<int>.filled(1024, 2));
      final ep3 = File('${tempDir.path}/[Sub] TestAnime - 03.mkv')
        ..writeAsBytesSync(List<int>.filled(1024, 3));

      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(() async {
        await tester.runAsync(db.close);
      });
      await tester.runAsync(() async {
        for (final (file, ep) in [(ep1, 1.0), (ep2, 2.0), (ep3, 3.0)]) {
          await db.into(db.localMediaFiles).insert(
                LocalMediaFilesCompanion.insert(
                  filePath: file.path,
                  fileName: file.uri.pathSegments.last,
                  fileSize: 1024,
                  fileHash16mb: 'hash_${ep.toInt()}',
                  bgmSubjectId: const Value(100),
                  episodeSort: Value(ep),
                ),
              );
        }
      });

      final engine = _AutoNextFakeEngine();
      addTearDown(engine.closeAll);
      final bangumiSpy = _NoopBangumiRepo();
      final settingsRepo = SettingsRepository(
        supportDirProvider: () async => tempDir,
        useLocalFileOnly: true,
      );

      final router = GoRouter(
        initialLocation: '/player',
        routes: [
          ShellRoute(
            builder: (context, state, child) =>
                BrowseShell(location: state.uri.path, child: child),
            routes: [
              GoRoute(
                path: '/player',
                builder: (_, _) => PlayerPage(initialFilePath: ep1.path),
              ),
            ],
          ),
        ],
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            playerEngineProvider.overrideWithValue(engine),
            danmakuRepositoryProvider.overrideWithValue(_NoopDanmakuRepo()),
            bangumiRepositoryProvider.overrideWithValue(bangumiSpy),
            settingsRepositoryProvider.overrideWithValue(settingsRepo),
            playerPlaylistEpisodesProvider(100).overrideWith(
              (_) async => const [
                BangumiEpisode(
                  id: 1001,
                  subjectId: 100,
                  type: 0,
                  sort: 1,
                  name: 'FXって、なぁに?',
                  nameCn: 'FX…是什么?',
                ),
                BangumiEpisode(
                  id: 1002,
                  subjectId: 100,
                  type: 0,
                  sort: 2,
                  name: '2000万円を取り戻せ',
                ),
              ],
            ),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      // 确定性等待后台 Isolate 计算 16MB MD5 与首集初始化门禁完成（兼容负载较高的 Linux CI）
      Future<void> waitUntil(
        bool Function() condition, {
        String reason = 'condition timed out',
      }) async {
        final deadline = DateTime.now().add(const Duration(seconds: 10));
        while (!condition()) {
          if (DateTime.now().isAfter(deadline)) {
            fail(reason);
          }
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 50)),
          );
          await tester.pump();
        }
      }

      await waitUntil(
        () => engine.openedPaths.contains(ep1.path) && engine.isPlaying,
        reason: 'ep1 未能在预期时间内完成初始化并起播',
      );
      await tester.pump(const Duration(milliseconds: 200));
      expect(engine.openedPaths, [ep1.path]);

      // 0. 验证播放页左上角标题栏直接展示双语集名，且右侧「选集 (3)」页签同时展示中文集名与日文原名
      expect(
        find.textContaining('第 01 话 · FX…是什么? / FXって、なぁに?'),
        findsOneWidget,
      );
      await tester.tap(find.text('选集 (3)'));
      await tester.pumpAndSettle();
      expect(find.text('第 01 话 · FX…是什么?'), findsOneWidget);
      expect(find.text('FXって、なぁに?'), findsOneWidget);
      expect(find.text('第 02 话 · 2000万円を取り戻せ'), findsOneWidget);
      expect(find.text('第 03 话'), findsOneWidget);

      // 1. 推进到本集最后 10 秒 -> 右下角立即弹出「即将播放 · 第 02 话」卡片，
      // 随后连续播放满 3 秒通过防误拖稳态校验并触发第 1 话自动点格子
      engine.emitPosition(const Duration(minutes: 23, seconds: 50));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('即将播放 · 第 02 话'), findsOneWidget);
      expect(find.text('立即播放下一集'), findsOneWidget);

      engine.emitPosition(const Duration(minutes: 23, seconds: 51));
      engine.emitPosition(const Duration(minutes: 23, seconds: 52));
      engine.emitPosition(const Duration(minutes: 23, seconds: 53));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      // 2. 点击「立即播放下一集」 -> 切至第 2 话并弹出顶部 Toast 播报；
      // 模拟旧集切集瞬间仍残留高频 position tick，验证绝不会误吞新集自动点格子！
      await tester.tap(find.text('立即播放下一集'));
      engine.emitPosition(const Duration(minutes: 23, seconds: 54));
      engine.emitPosition(const Duration(minutes: 23, seconds: 55));
      await waitUntil(
        () =>
            engine.openedPaths.isNotEmpty &&
            engine.openedPaths.last == ep2.path &&
            engine.isPlaying,
        reason: '切集至 ep2 初始化并起播超时',
      );
      await tester.pump(const Duration(milliseconds: 200));

      expect(engine.openedPaths.last, ep2.path);
      expect(bangumiSpy.syncedPaths, contains(ep1.path));
      expect(find.text('已切换到下一集 · 当前是第 02 话'), findsOneWidget);

      // 等待 Toast 自动消失并确保第 2 话初始化完成
      await tester.pump(const Duration(seconds: 4));

      // 第 2 话单帧突跳至 88%（21:10 / 24:00）-> 防误拖稳态门禁拦截，不会瞬间误点格子；
      // 继续正向播放 3 秒（21:11 -> 21:13）后必须正常触发第 2 话自动点格子！
      engine.emitPosition(const Duration(minutes: 21, seconds: 10));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(bangumiSpy.syncedPaths, isNot(contains(ep2.path)));

      engine.emitPosition(const Duration(minutes: 21, seconds: 11));
      engine.emitPosition(const Duration(minutes: 21, seconds: 12));
      engine.emitPosition(const Duration(minutes: 21, seconds: 13));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(bangumiSpy.syncedPaths, contains(ep2.path));

      // 3. 第 2 话播放结束触发 completed -> 自动连播第 3 话并弹出自动切集 Toast，且不重复点亮第 2 话
      engine.emitCompleted();
      await waitUntil(
        () =>
            engine.openedPaths.isNotEmpty &&
            engine.openedPaths.last == ep3.path &&
            engine.isPlaying,
        reason: '自动连播 ep3 初始化并起播超时',
      );
      await tester.pump(const Duration(milliseconds: 200));

      expect(engine.openedPaths.last, ep3.path);
      expect(
        bangumiSpy.syncedPaths.where((p) => p == ep2.path),
        hasLength(1),
      );
      expect(find.text('已自动切换到下一集 · 当前是第 03 话'), findsOneWidget);

      // 排空 Toast 内部 3s 定时器，防止测试结束时残留未清理 Timer
      await tester.pump(const Duration(seconds: 4));
    });
  });
}
