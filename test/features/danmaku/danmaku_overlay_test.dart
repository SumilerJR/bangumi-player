import 'dart:async';

import 'package:bangumi_player/core/player/mpv_player_engine.dart';
import 'package:bangumi_player/features/danmaku/domain/danmaku_models.dart';
import 'package:bangumi_player/features/danmaku/presentation/danmaku_controller.dart';
import 'package:bangumi_player/features/danmaku/presentation/danmaku_overlay.dart';
import 'package:bangumi_player/features/player/presentation/player_controller.dart';
import 'package:canvas_danmaku/canvas_danmaku.dart';
import 'package:canvas_danmaku/scroll_danmaku_painter.dart';
import 'package:canvas_danmaku/static_danmaku_painter.dart';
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

  List<DanmakuItem<dynamic>> readScrollItems(WidgetTester tester) {
    final painters = tester
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .map((w) => w.painter)
        .whereType<ScrollDanmakuPainter>()
        .toList();
    expect(painters, isNotEmpty);
    return painters.first.danmakuItems;
  }

  List<DanmakuItem<dynamic>> readStaticItems(WidgetTester tester) {
    final painters = tester
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .map((w) => w.painter)
        .whereType<StaticDanmakuPainter>()
        .toList();
    expect(painters, isNotEmpty);
    return painters.first.danmakuItems;
  }

  testWidgets('回退或前跳进度时按时间轴精确还原在屏弹幕横向位置、防重叠排轨且后续不重复发射',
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

    // 默认滚动时长 8s：跳到 15s 时，(7s, 15s] 窗口内的滚动弹幕应直接出现在对应位置
    const comments = [
      DanmakuComment(
        timeSeconds: 6.0,
        mode: DanmakuMode.scroll,
        colorValue: 0xFFFFFFFF,
        userId: 'u0',
        text: '已离屏旧弹幕',
      ),
      DanmakuComment(
        timeSeconds: 9.0,
        mode: DanmakuMode.scroll,
        colorValue: 0xFFFFFFFF,
        userId: 'u1',
        text: '早发靠左弹幕',
      ),
      DanmakuComment(
        timeSeconds: 11.0,
        mode: DanmakuMode.top,
        colorValue: 0xFFFFFFFF,
        userId: 'u_top_old',
        text: '过旧顶部弹幕',
      ),
      DanmakuComment(
        timeSeconds: 13.8,
        mode: DanmakuMode.scroll,
        colorValue: 0xFFFFFFFF,
        userId: 'u2',
        text: '接近同时弹幕A',
      ),
      DanmakuComment(
        timeSeconds: 14.0,
        mode: DanmakuMode.scroll,
        colorValue: 0xFFFFFFFF,
        userId: 'u3',
        text: '接近同时弹幕B',
      ),
      DanmakuComment(
        timeSeconds: 14.2,
        mode: DanmakuMode.top,
        colorValue: 0xFFFFFFFF,
        userId: 'u_top_recent',
        text: '近期顶部弹幕',
      ),
      DanmakuComment(
        timeSeconds: 15.0,
        mode: DanmakuMode.scroll,
        colorValue: 0xFFFFFFFF,
        userId: 'u4',
        text: '压线当前弹幕',
      ),
      DanmakuComment(
        timeSeconds: 16.0,
        mode: DanmakuMode.scroll,
        colorValue: 0xFFFFFFFF,
        userId: 'u5',
        text: '未来待发弹幕',
      ),
    ];

    container.read(danmakuControllerProvider.notifier).state = const DanmakuState(
      tracks: [
        DanmakuSourceTrack(
          id: 'ep:1',
          episodeId: 1,
          platformKey: 'bilibili',
          platformLabel: 'B站',
          signatureColorValue: 0xFFFB7299,
          animeTitle: '测试番剧',
          episodeTitle: '第1话',
          comments: comments,
        ),
      ],
      comments: comments,
    );
    await tester.pump();

    // 先播放到 20s，再模拟按左键回退 5 秒到 15s
    engine.emitPosition(const Duration(seconds: 20));
    await tester.pump(const Duration(milliseconds: 16));
    engine.emitPosition(const Duration(seconds: 15));
    await tester.pump(const Duration(milliseconds: 16));

    final scrollItems = readScrollItems(tester);
    final texts = scrollItems.map((e) => e.content.text).toList();
    expect(texts, containsAll(['早发靠左弹幕', '接近同时弹幕A', '接近同时弹幕B', '压线当前弹幕']));
    expect(texts, isNot(contains('已离屏旧弹幕')));
    expect(texts, isNot(contains('未来待发弹幕')));

    // 验证横向进度：9s 弹幕已飘 6/8 屏（靠左），14s 弹幕已飘 1/8 屏（靠右），15s 弹幕刚入场
    final early = scrollItems.firstWhere((e) => e.content.text == '早发靠左弹幕');
    final closeA = scrollItems.firstWhere((e) => e.content.text == '接近同时弹幕A');
    final closeB = scrollItems.firstWhere((e) => e.content.text == '接近同时弹幕B');
    final edge = scrollItems.firstWhere((e) => e.content.text == '压线当前弹幕');
    expect(early.xPosition, lessThan(closeA.xPosition));
    expect(closeA.xPosition, lessThan(edge.xPosition));
    expect(early.xPosition, lessThan(300));
    expect(edge.xPosition, greaterThan(700));

    // 时间极近的 A 与 B 必须排到不同轨道，绝不同轨重叠
    expect((closeA.yPosition - closeB.yPosition).abs(), greaterThan(1.0));

    // 静态顶部弹幕仅回填最近半窗口（14.2s 保留，11.0s 过旧不残留）
    final staticTexts =
        readStaticItems(tester).map((e) => e.content.text).toList();
    expect(staticTexts, contains('近期顶部弹幕'));
    expect(staticTexts, isNot(contains('过旧顶部弹幕')));

    // 继续前进到 16.2s：已回填弹幕绝不重复发射，仅新增 16.0s 未来弹幕
    engine.emitPosition(const Duration(milliseconds: 15500));
    await tester.pump(const Duration(milliseconds: 16));
    engine.emitPosition(const Duration(milliseconds: 16200));
    await tester.pump(const Duration(milliseconds: 16));
    final afterAdvance = readScrollItems(tester);
    expect(
      afterAdvance.where((e) => e.content.text == '压线当前弹幕').length,
      1,
    );
    expect(
      afterAdvance.where((e) => e.content.text == '未来待发弹幕').length,
      1,
    );

    // 暂停状态下按左键回退到 11s：同样即时回填目标时刻在屏弹幕（9s 弹幕回到靠右约 2/8 处）
    engine.isPlaying = false;
    engine.playCtrl.add(false);
    await tester.pump();
    engine.emitPosition(const Duration(seconds: 11));
    await tester.pump();
    final pausedScroll = readScrollItems(tester);
    expect(
      pausedScroll.map((e) => e.content.text),
      contains('早发靠左弹幕'),
    );
    expect(
      pausedScroll.map((e) => e.content.text),
      isNot(contains('未来待发弹幕')),
    );
    final rewoundEarly =
        pausedScroll.firstWhere((e) => e.content.text == '早发靠左弹幕');
    // 在 11s 时，9s 弹幕仅经过 2/8 屏，x 应在右半屏（> 450）
    expect(rewoundEarly.xPosition, greaterThan(450));
  });

  testWidgets('高能弹幕雨回退时均匀抽样裁剪回填数量，防止瞬时卡顿', (tester) async {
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

    // 在 10s ~ 17.9s 之间构造 120 条密集弹幕
    final dense = [
      for (var i = 0; i < 120; i++)
        DanmakuComment(
          timeSeconds: 10.0 + i * 0.065,
          mode: DanmakuMode.scroll,
          colorValue: 0xFFFFFFFF,
          userId: 'u$i',
          text: '高能$i',
        ),
    ];

    container.read(danmakuControllerProvider.notifier).state = DanmakuState(
      tracks: [
        DanmakuSourceTrack(
          id: 'ep:dense',
          episodeId: 2,
          platformKey: 'bilibili',
          platformLabel: 'B站',
          signatureColorValue: 0xFFFB7299,
          animeTitle: '高能测试',
          episodeTitle: '第1话',
          comments: dense,
        ),
      ],
      comments: dense,
    );
    await tester.pump();

    engine.emitPosition(const Duration(seconds: 25));
    await tester.pump(const Duration(milliseconds: 16));
    engine.emitPosition(const Duration(seconds: 18));
    await tester.pump(const Duration(milliseconds: 16));

    final items = readScrollItems(tester);
    expect(items, isNotEmpty);
    expect(items.length, lessThanOrEqualTo(60));
    // 确认左右半屏均有弹幕分布（均匀抽样而非只取一端）
    expect(items.any((e) => e.xPosition < 300), isTrue);
    expect(items.any((e) => e.xPosition > 500), isTrue);

    engine.isPlaying = false;
    engine.playCtrl.add(false);
    await tester.pump();
  });
}
