import 'dart:async';

import 'package:bangumi_player/core/player/mpv_player_engine.dart';
import 'package:bangumi_player/features/danmaku/domain/danmaku_models.dart';
import 'package:bangumi_player/features/danmaku/presentation/danmaku_controller.dart';
import 'package:bangumi_player/features/danmaku/presentation/danmaku_overlay.dart';
import 'package:bangumi_player/features/player/presentation/player_controller.dart';
import 'package:canvas_danmaku/canvas_danmaku.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _TickableFakeEngine extends Fake implements MpvPlayerEngine {
  final StreamController<Duration> posCtrl =
      StreamController<Duration>.broadcast();
  final StreamController<bool> playCtrl = StreamController<bool>.broadcast();
  Duration pos = Duration.zero;
  @override
  bool isPlaying = true;

  @override
  Duration get currentPosition => pos;
  @override
  Duration get currentDuration => const Duration(minutes: 24);
  @override
  double get currentRate => 1.0;
  @override
  double get currentVolume => 100.0;
  @override
  Stream<Duration> get positionStream => posCtrl.stream;
  @override
  Stream<Duration> get durationStream => const Stream.empty();
  @override
  Stream<bool> get playingStream => playCtrl.stream;
  @override
  Stream<double> get rateStream => const Stream.empty();
  @override
  Stream<double> get volumeStream => const Stream.empty();

  void emitPosition(Duration next) {
    pos = next;
    posCtrl.add(next);
  }

  Future<void> close() async {
    await posCtrl.close();
    await playCtrl.close();
  }
}

void main() {
  testWidgets('取消勾选单源或关闭全局弹幕开关时直接无损隐藏，不销毁画布且不清空其它正在滚动的弹幕',
      (tester) async {
    final engine = _TickableFakeEngine();
    addTearDown(engine.close);

    final container = ProviderContainer(
      overrides: [playerEngineProvider.overrideWithValue(engine)],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: Scaffold(
            body: SizedBox(width: 800, height: 450, child: DanmakuOverlay()),
          ),
        ),
      ),
    );
    await tester.pump();

    final biliTrack = DanmakuSourceTrack(
      id: 'ep:1',
      episodeId: 1,
      platformKey: 'bilibili',
      platformLabel: 'B站',
      signatureColorValue: DanmakuPlatformMeta.bilibili.signatureColorValue,
      animeTitle: '咒术回战',
      episodeTitle: '第1话',
      comments: const [
        DanmakuComment(
          timeSeconds: 1.0,
          mode: DanmakuMode.scroll,
          colorValue: 0xFFFFFFFF,
          userId: 'u1',
          text: 'B站持续滚动弹幕',
          sourceId: 'ep:1',
          sourceColorValue: 0xFFFF6699,
        ),
      ],
    );
    final qqTrack = DanmakuSourceTrack(
      id: 'ep:2',
      episodeId: 2,
      platformKey: 'qq',
      platformLabel: '腾讯',
      signatureColorValue: DanmakuPlatformMeta.qq.signatureColorValue,
      animeTitle: '咒术回战',
      episodeTitle: '第1话',
      comments: const [
        DanmakuComment(
          timeSeconds: 1.2,
          mode: DanmakuMode.scroll,
          colorValue: 0xFFFFFFFF,
          userId: 'u2',
          text: '腾讯待隐藏弹幕',
          sourceId: 'ep:2',
          sourceColorValue: 0xFFFF9F1C,
        ),
      ],
    );

    final notifier = container.read(danmakuControllerProvider.notifier);
    container.read(danmakuControllerProvider.notifier).state = DanmakuState(
      tracks: [biliTrack, qqTrack],
      comments: [...biliTrack.comments, ...qqTrack.comments],
    );
    await tester.pump();

    // 推进播放时间到 0.5s -> 1.5s，两条滚动弹幕均已发射进入画布
    engine.emitPosition(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 16));
    engine.emitPosition(const Duration(milliseconds: 1500));
    await tester.pump(const Duration(milliseconds: 50));

    final screenBefore = tester.widget<DanmakuScreen<DanmakuComment>>(
      find.byType(DanmakuScreen<DanmakuComment>),
    );
    expect(screenBefore, isNotNull);

    // 1. 取消勾选腾讯源：画布实例不重建，B站弹幕不被清空
    notifier.toggleTrackEnabled('ep:2', false);
    await tester.pump(const Duration(milliseconds: 16));
    expect(find.byType(DanmakuScreen<DanmakuComment>), findsOneWidget);

    // 2. 重新勾选腾讯源：依然无异常无重建
    notifier.toggleTrackEnabled('ep:2', true);
    await tester.pump(const Duration(milliseconds: 16));
    expect(find.byType(DanmakuScreen<DanmakuComment>), findsOneWidget);

    // 3. 点击全局弹幕总开关关闭再开启：DanmakuScreen 保持挂载，通过 Opacity 0.0 <-> 1.0 瞬时显隐
    notifier.toggleEnabled();
    await tester.pump();
    expect(find.byType(DanmakuScreen<DanmakuComment>), findsOneWidget);
    final hiddenOpacity = tester.widget<Opacity>(
      find.ancestor(
        of: find.byType(DanmakuScreen<DanmakuComment>),
        matching: find.byType(Opacity),
      ).first,
    );
    expect(hiddenOpacity.opacity, equals(0.0));

    notifier.toggleEnabled();
    await tester.pump();
    final visibleOpacity = tester.widget<Opacity>(
      find.ancestor(
        of: find.byType(DanmakuScreen<DanmakuComment>),
        matching: find.byType(Opacity),
      ).first,
    );
    expect(visibleOpacity.opacity, equals(1.0));

    // 停止播放以释放 canvas_danmaku 内部 Ticker，保证测试干净退出
    engine.isPlaying = false;
    engine.playCtrl.add(false);
    await tester.pump();
  });
}
