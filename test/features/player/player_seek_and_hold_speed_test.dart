import 'dart:async';
import 'dart:io';

import 'package:bangumi_player/core/database/app_database.dart';
import 'package:bangumi_player/core/player/mpv_player_engine.dart';
import 'package:bangumi_player/core/player/player_engine.dart';
import 'package:bangumi_player/features/bangumi/data/bangumi_repository.dart';
import 'package:bangumi_player/features/bangumi/domain/bangumi_models.dart';
import 'package:bangumi_player/features/danmaku/data/danmaku_repository.dart';
import 'package:bangumi_player/features/player/presentation/player_controller.dart';
import 'package:bangumi_player/features/player/presentation/player_page.dart';
import 'package:bangumi_player/features/settings/data/settings_repository.dart';
import 'package:bangumi_player/features/settings/domain/app_shortcuts.dart';
import 'package:bangumi_player/features/settings/presentation/settings_controller.dart';
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../../helpers/desktop_drop.dart';

class _SeekHoldFakeEngine extends Fake implements MpvPlayerEngine {
  final positionCtrl = StreamController<Duration>.broadcast();
  final durationCtrl = StreamController<Duration>.broadcast();
  final playingCtrl = StreamController<bool>.broadcast();
  final completedCtrl = StreamController<bool>.broadcast();
  final rateCtrl = StreamController<double>.broadcast();
  final volumeCtrl = StreamController<double>.broadcast();
  final _vcNotifier = ValueNotifier<VideoController?>(null);

  final List<Duration> seekHistory = <Duration>[];
  final List<double> rateHistory = <double>[];

  Duration _position = const Duration(minutes: 5);
  Duration _duration = const Duration(minutes: 24);
  bool _playing = false;
  double _rate = 1.0;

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
  double get currentRate => _rate;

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
    _position = startPosition ?? const Duration(minutes: 5);
    _duration = const Duration(minutes: 24);
    _playing = autoPlay;
    durationCtrl.add(_duration);
    positionCtrl.add(_position);
    playingCtrl.add(_playing);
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
  Future<void> playOrPause() async {
    if (_playing) {
      await pause();
    } else {
      await play();
    }
  }

  @override
  Future<void> seek(Duration position) async {
    _position = position;
    seekHistory.add(position);
    positionCtrl.add(position);
  }

  @override
  Future<void> setRate(double rate) async {
    _rate = rate;
    rateHistory.add(rate);
    rateCtrl.add(rate);
  }

  @override
  Future<void> hibernate() async {}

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
  @override
  Future<BangumiSyncOutcome> trySyncEpisodeWatched({
    required String filePath,
    required double progressRatio,
  }) async =>
      BangumiSyncOutcome.skippedNoMapping;

  @override
  Future<int> replaySyncQueue() async => 0;
}

void main() {
  setUpDesktopDropForTests();

  group('PlaybackPreferencesConfig 持久化与边界钳制', () {
    test('保存并读取细进度条、大小跳时长与长按倍速，自动钳制越界值', () async {
      final tempDir = Directory.systemTemp.createTempSync('playback_prefs_');
      addTearDown(() {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });

      final repo = SettingsRepository(
        supportDirProvider: () async => tempDir,
        useLocalFileOnly: true,
      );

      final defaults = await repo.loadPlaybackPreferences();
      expect(defaults.showMiniProgressBar, isTrue);
      expect(defaults.smallSeekSeconds, 5);
      expect(defaults.largeSeekSeconds, 85);
      expect(defaults.holdSpeedRate, 3.0);

      await repo.savePlaybackPreferences(
        const PlaybackPreferencesConfig(
          screenshotDirectory: '/tmp/shots',
          autoPlayNextEpisode: false,
          showMiniProgressBar: false,
          smallSeekSeconds: 12,
          largeSeekSeconds: 95,
          holdSpeedRate: 4.0,
        ),
      );
      final loaded = await repo.loadPlaybackPreferences();
      expect(loaded.screenshotDirectory, '/tmp/shots');
      expect(loaded.autoPlayNextEpisode, isFalse);
      expect(loaded.showMiniProgressBar, isFalse);
      expect(loaded.smallSeekSeconds, 12);
      expect(loaded.largeSeekSeconds, 95);
      expect(loaded.holdSpeedRate, 4.0);

      // 越界值应安全钳制
      await repo.savePlaybackPreferences(
        const PlaybackPreferencesConfig(
          smallSeekSeconds: 999,
          largeSeekSeconds: 2,
          holdSpeedRate: 99.0,
        ),
      );
      final clamped = await repo.loadPlaybackPreferences();
      expect(clamped.smallSeekSeconds, 60);
      expect(clamped.largeSeekSeconds, 10);
      expect(clamped.holdSpeedRate, 5.0);
    });
  });

  group('底部细进度条、大小跳快捷键、长按临时倍速与 5x 播放速度', () {
    testWidgets('完整验证细进度条显隐、短按小跳、大跳快捷键、长按 3x 临时快进复原及 5x 倍速菜单', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(1280, 760);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final tempDir = Directory.systemTemp.createTempSync('seek_hold_');
      addTearDown(() {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });
      final ep1 = File('${tempDir.path}/TestAnime - 01.mkv')
        ..writeAsBytesSync(List<int>.filled(1024, 7));

      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(() async {
        await tester.runAsync(db.close);
      });

      final engine = _SeekHoldFakeEngine();
      addTearDown(engine.closeAll);
      final settingsRepo = SettingsRepository(
        supportDirProvider: () async => tempDir,
        useLocalFileOnly: true,
      );

      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          playerEngineProvider.overrideWithValue(engine),
          danmakuRepositoryProvider.overrideWithValue(_NoopDanmakuRepo()),
          bangumiRepositoryProvider.overrideWithValue(_NoopBangumiRepo()),
          settingsRepositoryProvider.overrideWithValue(settingsRepo),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(home: PlayerPage(initialFilePath: ep1.path)),
        ),
      );

      Future<void> waitUntil(
        bool Function() condition, {
        String reason = 'timeout',
      }) async {
        final deadline = DateTime.now().add(const Duration(seconds: 10));
        while (!condition()) {
          if (DateTime.now().isAfter(deadline)) fail(reason);
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 50)),
          );
          await tester.pump();
        }
      }

      await waitUntil(
        () =>
            engine.isPlaying &&
            !container.read(playerControllerProvider).isPreparing,
        reason: '视频初始化与起播超时',
      );
      await tester.pump(const Duration(milliseconds: 250));

      // 1. 非 hover 隐藏状态栏时，底部常驻细进度条可见（opacity == 1.0）
      final miniBarFinder = find.byKey(
        const Key('player_mini_bottom_progress_bar'),
      );
      expect(miniBarFinder, findsOneWidget);
      AnimatedOpacity miniOpacity() => tester.widget<AnimatedOpacity>(
            find
                .ancestor(
                  of: miniBarFinder,
                  matching: find.byType(AnimatedOpacity),
                )
                .first,
          );
      expect(miniOpacity().opacity, 1.0);

      // 鼠标移入唤出控制栏 -> 细进度条淡出（opacity == 0.0）
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: const Offset(400, 380));
      await mouse.moveTo(const Offset(420, 380));
      await tester.pump();
      expect(miniOpacity().opacity, 0.0);

      // 检查倍速弹窗已扩展至 5.0x
      await tester.tap(find.text('1.0x'));
      await tester.pumpAndSettle();
      expect(find.text('2.5x'), findsOneWidget);
      expect(find.text('3.0x'), findsOneWidget);
      expect(find.text('4.0x'), findsOneWidget);
      expect(find.text('5.0x'), findsOneWidget);
      // 选 1.25x 作为常规倍速，后续用来验证长按松手能否精准复原为 1.25x
      await tester.tap(find.text('1.25x'));
      await tester.pumpAndSettle();
      // 点击顶栏空白处收起倍速弹窗并移出鼠标让控制栏重新隐藏
      await tester.tapAt(const Offset(240, 36));
      await tester.pumpAndSettle();
      await mouse.moveTo(const Offset(10, 10));
      await tester.pumpAndSettle();
      expect(engine.currentRate, 1.25);
      expect(miniOpacity().opacity, 1.0);

      // 确保播放舞台持焦
      await tester.tapAt(const Offset(420, 380));
      await tester.pump();
      // 刚才单击暂停了，再点一次恢复播放
      await tester.tapAt(const Offset(420, 380));
      await tester.pump();
      expect(engine.isPlaying, isTrue);

      // 2. 短按右键（< 250ms 松手）-> 默认小跳 +5 秒
      final posBeforeSmallFwd = engine.currentPosition;
      await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump(const Duration(milliseconds: 80));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(
        engine.currentPosition,
        equals(posBeforeSmallFwd + const Duration(seconds: 5)),
      );
      // 键盘方向键快进不弹出操作面板（细进度条保持可见）
      expect(miniOpacity().opacity, 1.0);

      // 按左键 -> 默认小跳 -5 秒
      await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pump();
      expect(engine.currentPosition, equals(posBeforeSmallFwd));

      // 3. 大跳快捷键（按当前平台默认：macOS ⌘+→ / 非 macOS Ctrl+→）-> 默认 +85 秒
      final largeFwdBinding = container
          .read(appShortcutsProvider)
          .bindingOf(AppShortcutAction.seekLargeForward);
      final modifierKey = largeFwdBinding.meta
          ? LogicalKeyboardKey.metaLeft
          : LogicalKeyboardKey.controlLeft;
      await tester.sendKeyDownEvent(modifierKey);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowRight);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowRight);
      await tester.sendKeyUpEvent(modifierKey);
      await tester.pump();
      expect(
        engine.currentPosition,
        equals(posBeforeSmallFwd + const Duration(seconds: 85)),
      );
      expect(miniOpacity().opacity, 1.0);

      // 动态更新自定义时长（小跳 12s / 大跳 90s / 长按 4.0x），无需重启立即生效
      container.read(playerControllerProvider.notifier).applyPlaybackPreferences(
            const PlaybackPreferencesConfig(
              smallSeekSeconds: 12,
              largeSeekSeconds: 90,
              holdSpeedRate: 4.0,
              showMiniProgressBar: true,
            ),
          );
      await tester.pump();
      expect(find.text('+90s 跳OP'), findsOneWidget);

      final posBeforeCustomSmall = engine.currentPosition;
      await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump(const Duration(milliseconds: 60));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(
        engine.currentPosition,
        equals(posBeforeCustomSmall + const Duration(seconds: 12)),
      );

      // 4. 长按右键超过 250ms（含 repeat 事件）-> 临时切至 4.0x 且不触发额外小跳；松手立刻恢复原速 1.25x
      final posBeforeHold = engine.currentPosition;
      await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.sendKeyRepeatEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();

      expect(engine.currentRate, 4.0);
      expect(engine.currentPosition, equals(posBeforeHold));
      expect(find.text('4.0x 临时快进中'), findsOneWidget);

      await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(engine.currentRate, 1.25);
      expect(engine.currentPosition, equals(posBeforeHold));
      expect(find.text('4.0x 临时快进中'), findsNothing);

      // 5. 关闭细进度条开关后立即消失
      container.read(playerControllerProvider.notifier).applyPlaybackPreferences(
            const PlaybackPreferencesConfig(showMiniProgressBar: false),
          );
      await tester.pump();
      expect(miniBarFinder, findsNothing);

      await tester.pump(const Duration(seconds: 4));
    });
  });
}
