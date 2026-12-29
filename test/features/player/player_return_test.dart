import 'dart:async';

import 'package:bangumi_player/app/browse_shell.dart';
import 'package:bangumi_player/core/player/mpv_player_engine.dart';
import 'package:bangumi_player/features/player/presentation/player_controller.dart';
import 'package:bangumi_player/features/player/presentation/player_controls_overlay.dart';
import 'package:bangumi_player/features/player/presentation/player_page.dart';
import 'package:flutter/gestures.dart'
    show
        PointerDeviceKind,
        PointerPanZoomEndEvent,
        PointerPanZoomStartEvent,
        PointerPanZoomUpdateEvent,
        PointerScrollEvent,
        kDoubleTapTimeout;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/desktop_drop.dart';

class _FakeEngine extends Fake implements MpvPlayerEngine {
  _FakeEngine(this.isPlaying);

  @override
  bool isPlaying;
  int pauses = 0;
  Duration _position = const Duration(seconds: 30);
  double _volume = 80;
  final _volumeCtrl = StreamController<double>.broadcast();

  @override
  Future<void> pause() async {
    pauses++;
    isPlaying = false;
  }

  @override
  Future<void> play() async {
    isPlaying = true;
  }

  @override
  Future<void> playOrPause() async {
    isPlaying = !isPlaying;
  }

  @override
  Future<void> seek(Duration position) async {
    _position = position;
  }

  @override
  Future<void> setVolume(double volume) async {
    _volume = volume.clamp(0.0, 100.0);
    _volumeCtrl.add(_volume);
  }

  @override
  Duration get currentDuration => const Duration(minutes: 24);
  @override
  Duration get currentPosition => _position;
  @override
  double get currentRate => 1;
  @override
  double get currentVolume => _volume;
  @override
  Stream<Duration> get durationStream => const Stream.empty();
  @override
  Stream<Duration> get positionStream => const Stream.empty();
  @override
  Stream<bool> get playingStream => const Stream.empty();
  @override
  Stream<double> get rateStream => const Stream.empty();
  @override
  Stream<double> get volumeStream => _volumeCtrl.stream;

  void closeStreams() {
    _volumeCtrl.close();
  }
}

void main() {
  setUpDesktopDropForTests();

  for (final playing in [true, false]) {
    testWidgets(playing ? '返回追番页时暂停播放' : '已暂停时返回追番页不会误播放', (tester) async {
      final engine = _FakeEngine(playing);
      final router = GoRouter(
        routes: [
          ShellRoute(
            builder: (context, state, child) =>
                BrowseShell(location: state.uri.path, child: child),
            routes: [
              GoRoute(path: '/', builder: (_, _) => const Text('追番内容')),
              GoRoute(path: '/player', builder: (_, _) => const PlayerPage()),
            ],
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [playerEngineProvider.overrideWithValue(engine)],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();
      router.push<void>('/player');
      await tester.pumpAndSettle();

      // 方案 B：进入播放页后左侧常驻导航仍可见
      expect(find.byType(NavigationRail), findsOneWidget);

      await tester.tap(find.byTooltip('返回'));
      await tester.pump(kDoubleTapTimeout);
      await tester.pumpAndSettle();
      expect(find.text('追番内容'), findsOneWidget);
      expect(find.byType(PlayerPage), findsNothing);
      expect(engine.isPlaying, isFalse);
      expect(engine.pauses, playing ? 1 : 0);
    });
  }

  testWidgets('从播放页点击左侧常驻导航切换栏目时同样自动暂停播放', (tester) async {
    final engine = _FakeEngine(true);
    final router = GoRouter(
      initialLocation: '/player',
      routes: [
        ShellRoute(
          builder: (context, state, child) =>
              BrowseShell(location: state.uri.path, child: child),
          routes: [
            GoRoute(path: '/', builder: (_, _) => const Text('追番内容')),
            GoRoute(path: '/library', builder: (_, _) => const Text('本地内容')),
            GoRoute(path: '/player', builder: (_, _) => const PlayerPage()),
            GoRoute(path: '/settings', builder: (_, _) => const Text('设置内容')),
          ],
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [playerEngineProvider.overrideWithValue(engine)],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('追番'));
    await tester.pumpAndSettle();
    expect(find.text('追番内容'), findsOneWidget);
    expect(engine.isPlaying, isFalse);
    expect(engine.pauses, 1);
  });

  testWidgets('点击收起侧栏与展开侧栏过渡动画平滑且中间帧无布局溢出', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 720);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final engine = _FakeEngine(false);
    final router = GoRouter(
      initialLocation: '/player',
      routes: [
        ShellRoute(
          builder: (context, state, child) =>
              BrowseShell(location: state.uri.path, child: child),
          routes: [
            GoRoute(path: '/player', builder: (_, _) => const PlayerPage()),
          ],
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [playerEngineProvider.overrideWithValue(engine)],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('收起侧栏'), findsOneWidget);
    final stageBefore = tester.getSize(find.byType(AspectRatio)).width;

    // 点击收起侧栏，逐帧推进检查无 RenderFlex 溢出异常，且视频舞台平滑变宽
    await tester.tap(find.text('收起侧栏'));
    await tester.pump(const Duration(milliseconds: 80));
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(milliseconds: 120));
    expect(tester.takeException(), isNull);
    await tester.pumpAndSettle();

    expect(find.text('弹幕与选集'), findsOneWidget);
    final stageCollapsed = tester.getSize(find.byType(AspectRatio)).width;
    expect(stageCollapsed, greaterThan(stageBefore));

    // 再次点击展开侧栏，恢复原宽度
    await tester.tap(find.text('弹幕与选集'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.takeException(), isNull);
    await tester.pumpAndSettle();

    expect(find.text('收起侧栏'), findsOneWidget);
    expect(
      tester.getSize(find.byType(AspectRatio)).width,
      closeTo(stageBefore, 0.5),
    );
  });

  testWidgets('开启系统无障碍语义追踪（模拟截图软件探测）时切换页签、收展侧栏与 OSD 自动隐藏均零异常',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 720);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final semanticsHandle = tester.ensureSemantics();
    try {
      final engine = _FakeEngine(true);
      final router = GoRouter(
        initialLocation: '/player',
        routes: [
          ShellRoute(
            builder: (context, state, child) =>
                BrowseShell(location: state.uri.path, child: child),
            routes: [
              GoRoute(path: '/player', builder: (_, _) => const PlayerPage()),
            ],
          ),
        ],
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [playerEngineProvider.overrideWithValue(engine)],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();

      // 切换右侧工作台「选集」「吐槽」与「弹幕」页签
      await tester.tap(find.textContaining('选集'));
      await tester.pump(const Duration(milliseconds: 60));
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('吐槽'));
      await tester.pump(const Duration(milliseconds: 60));
      expect(tester.takeException(), isNull);
      await tester.tap(find.textContaining('弹幕 ('));
      await tester.pump(const Duration(milliseconds: 60));
      expect(tester.takeException(), isNull);

      // 收起并重新展开侧栏
      await tester.tap(find.text('收起侧栏'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      await tester.tap(find.text('弹幕与选集'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // 推进播放中鼠标移入与移出触发 OSD 控制栏即时渐显/渐隐
      final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await gesture.addPointer(location: Offset.zero);
      addTearDown(gesture.removePointer);

      final stageCenter = tester.getCenter(find.byType(AspectRatio));
      await gesture.moveTo(stageCenter);
      await tester.pumpAndSettle();
      final overlayOnHover = tester.widget<PlayerControlsOverlay>(
        find.byType(PlayerControlsOverlay),
      );
      expect(overlayOnHover.visible, isTrue);

      // 鼠标移出视频区域后无需等待 3 秒，立即触发平滑淡出隐藏
      await gesture.moveTo(const Offset(10, 10));
      await tester.pump(const Duration(milliseconds: 50));
      final overlayOnExit = tester.widget<PlayerControlsOverlay>(
        find.byType(PlayerControlsOverlay),
      );
      expect(overlayOnExit.visible, isFalse);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    } finally {
      semanticsHandle.dispose();
    }
  });

  testWidgets('鼠标单击视频画面切换播放与暂停，且保持控制栏可见', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 720);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final engine = _FakeEngine(true);
    final router = GoRouter(
      initialLocation: '/player',
      routes: [
        ShellRoute(
          builder: (context, state, child) =>
              BrowseShell(location: state.uri.path, child: child),
          routes: [
            GoRoute(path: '/player', builder: (_, _) => const PlayerPage()),
          ],
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [playerEngineProvider.overrideWithValue(engine)],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();
    expect(engine.isPlaying, isTrue);

    final stageCenter = tester.getCenter(find.byType(AspectRatio));

    // 第一次单击视频舞台 -> 暂停播放，瞬间可见控制栏，静止满 1.5 秒后同样自动隐藏
    await tester.tapAt(stageCenter);
    await tester.pump(kDoubleTapTimeout);
    await tester.pump();
    expect(engine.isPlaying, isFalse);
    expect(
      tester.widget<PlayerControlsOverlay>(find.byType(PlayerControlsOverlay)).visible,
      isTrue,
    );
    await tester.pump(const Duration(milliseconds: 1500));
    await tester.pumpAndSettle();
    expect(
      tester.widget<PlayerControlsOverlay>(find.byType(PlayerControlsOverlay)).visible,
      isFalse,
    );

    // 第二次单击视频舞台 -> 恢复播放，静止满 1.5 秒后窗口模式下同样自动隐藏 OSD
    await tester.tapAt(stageCenter);
    await tester.pump(kDoubleTapTimeout);
    await tester.pump();
    expect(engine.isPlaying, isTrue);
    expect(
      tester.widget<PlayerControlsOverlay>(find.byType(PlayerControlsOverlay)).visible,
      isTrue,
    );

    await tester.pump(const Duration(milliseconds: 1500));
    await tester.pumpAndSettle();
    expect(
      tester.widget<PlayerControlsOverlay>(find.byType(PlayerControlsOverlay)).visible,
      isFalse,
    );
  });

  testWidgets(
      '窗口与全屏统一：鼠标滑入静止 1.5 秒（含暂停）自动隐藏 OSD，按上下键与滚轮右侧贴边音量 HUD 显隐且不弹出 OSD',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 720);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final engine = _FakeEngine(true);
    addTearDown(engine.closeStreams);
    final router = GoRouter(
      initialLocation: '/player',
      routes: [
        ShellRoute(
          builder: (context, state, child) =>
              BrowseShell(location: state.uri.path, child: child),
          routes: [
            GoRoute(path: '/player', builder: (_, _) => const PlayerPage()),
          ],
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [playerEngineProvider.overrideWithValue(engine)],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();

    // 1. 未移动鼠标时，按空格暂停/恢复、左键快退均直接生效且不弹出 OSD
    bool osdVisible() => tester
        .widget<PlayerControlsOverlay>(find.byType(PlayerControlsOverlay))
        .visible;
    double volumeHudOpacity() => tester
        .widget<AnimatedOpacity>(
          find.byKey(const Key('player_edge_volume_hud')),
        )
        .opacity;
    expect(osdVisible(), isFalse);
    expect(volumeHudOpacity(), 0.0);

    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();
    expect(engine.isPlaying, isFalse);
    expect(osdVisible(), isFalse);

    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();
    expect(engine.isPlaying, isTrue);
    expect(osdVisible(), isFalse);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    expect(engine.currentPosition, const Duration(seconds: 25));
    expect(osdVisible(), isFalse);

    // 2. 按方向上/下键：右侧贴边垂直音量 HUD 显现（偏右不挡中央），不弹出底部 OSD；降至 0% 切换独立静音图标
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump();
    expect(engine.currentVolume, 85);
    expect(osdVisible(), isFalse);
    expect(volumeHudOpacity(), 1.0);
    expect(find.text('85%'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('edge_volume_icon_audible')),
      findsOneWidget,
    );
    final stageRect = tester.getRect(find.byType(AspectRatio));
    final hudRect = tester.getRect(
      find.byKey(const Key('player_edge_volume_hud')),
    );
    expect(hudRect.center.dx, greaterThan(stageRect.center.dx + 100));

    // 在视频画面上滚动鼠标滚轮：向上滚 +5% (90%)，向下滚 -5% (85%)，不弹出底部 OSD
    final stageCenter = stageRect.center;
    tester.binding.handlePointerEvent(
      PointerScrollEvent(
        timeStamp: const Duration(milliseconds: 100),
        position: stageCenter,
        scrollDelta: const Offset(0, -40),
      ),
    );
    await tester.pump();
    expect(engine.currentVolume, 90);
    expect(find.text('90%'), findsOneWidget);
    expect(osdVisible(), isFalse);

    tester.binding.handlePointerEvent(
      PointerScrollEvent(
        timeStamp: const Duration(milliseconds: 200),
        position: stageCenter,
        scrollDelta: const Offset(0, 40),
      ),
    );
    await tester.pump();
    expect(engine.currentVolume, 85);
    expect(osdVisible(), isFalse);

    // 模拟 macOS Retina 单格慢速物理滚轮（小增量 dy=-2.0，间隔 >= 60ms）：首格立即 +5% -> 90%，再降回 85%
    tester.binding.handlePointerEvent(
      PointerScrollEvent(
        timeStamp: const Duration(milliseconds: 320),
        position: stageCenter,
        scrollDelta: const Offset(0, -2),
      ),
    );
    await tester.pump();
    expect(engine.currentVolume, 90);
    expect(osdVisible(), isFalse);

    tester.binding.handlePointerEvent(
      PointerScrollEvent(
        timeStamp: const Duration(milliseconds: 440),
        position: stageCenter,
        scrollDelta: const Offset(0, 2),
      ),
    );
    await tester.pump();
    expect(engine.currentVolume, 85);
    expect(osdVisible(), isFalse);

    // 模拟 macOS 触控板双指上下滑动（PointerPanZoomUpdateEvent）：上滑 +5% (90%)，下滑 -5% (85%)
    tester.binding.handlePointerEvent(
      PointerPanZoomStartEvent(pointer: 99, position: stageCenter),
    );
    tester.binding.handlePointerEvent(
      PointerPanZoomUpdateEvent(
        pointer: 99,
        position: stageCenter,
        pan: const Offset(0, -20),
        panDelta: const Offset(0, -20),
      ),
    );
    await tester.pump();
    expect(engine.currentVolume, 90);
    expect(find.text('90%'), findsOneWidget);
    expect(osdVisible(), isFalse);

    tester.binding.handlePointerEvent(
      PointerPanZoomUpdateEvent(
        pointer: 99,
        position: stageCenter,
        pan: Offset.zero,
        panDelta: const Offset(0, 20),
      ),
    );
    tester.binding.handlePointerEvent(
      PointerPanZoomEndEvent(pointer: 99, position: stageCenter),
    );
    await tester.pump();
    expect(engine.currentVolume, 85);
    expect(osdVisible(), isFalse);

    // 一路降到 0% -> 切换为独立静音图标与「静音」文案
    await engine.setVolume(5);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    expect(engine.currentVolume, 0);
    expect(osdVisible(), isFalse);
    expect(find.text('静音'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('edge_volume_icon_muted')),
      findsOneWidget,
    );

    // 1.1 秒后右侧音量 HUD 自动淡出
    await tester.pump(const Duration(milliseconds: 1200));
    await tester.pumpAndSettle();
    expect(volumeHudOpacity(), 0.0);

    // 3. 鼠标滑入画面 -> 唤出 OSD；1 秒时仍可见，静止满 1.5 秒自动隐藏
    final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await gesture.addPointer(location: Offset.zero);
    addTearDown(gesture.removePointer);

    await gesture.moveTo(stageCenter);
    await tester.pump(const Duration(milliseconds: 1000));
    expect(osdVisible(), isTrue);

    await tester.pump(const Duration(milliseconds: 550));
    await tester.pumpAndSettle();
    expect(osdVisible(), isFalse);

    // 4. 暂停状态下鼠标滑入唤出 OSD，静止满 1.5 秒同样自动隐藏
    await engine.pause();
    await gesture.moveTo(stageCenter + const Offset(12, 0));
    await tester.pump(const Duration(milliseconds: 100));
    expect(osdVisible(), isTrue);
    await tester.pump(const Duration(milliseconds: 1500));
    await tester.pumpAndSettle();
    expect(osdVisible(), isFalse);
  });

  testWidgets('OSD 音量图标点击直接静音切换、悬停弹出竖向滑块（拉到底静音），其余按钮悬停与点击同效并可横向切换', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 720);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final engine = _FakeEngine(true);
    addTearDown(engine.closeStreams);
    final router = GoRouter(
      initialLocation: '/player',
      routes: [
        ShellRoute(
          builder: (context, state, child) =>
              BrowseShell(location: state.uri.path, child: child),
          routes: [
            GoRoute(path: '/player', builder: (_, _) => const PlayerPage()),
          ],
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [playerEngineProvider.overrideWithValue(engine)],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();

    final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await gesture.addPointer(location: Offset.zero);
    addTearDown(gesture.removePointer);

    // 移入画面唤出 OSD，确认底部不再存在横向音量条，仅有单一进度条 Slider
    await gesture.moveTo(tester.getCenter(find.byType(AspectRatio)));
    await tester.pumpAndSettle();
    expect(find.byType(Slider), findsOneWidget);

    // 1. 悬停音量图标 -> 弹出竖向音量条浮窗，且 OSD 期间保持不隐藏
    final volumeBtn = find.byKey(const Key('osd_volume_button'));
    await gesture.moveTo(tester.getCenter(volumeBtn));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('osd_vertical_volume_popover')), findsOneWidget);
    expect(find.byKey(const Key('osd_vertical_volume_slider')), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    expect(
      tester.widget<PlayerControlsOverlay>(find.byType(PlayerControlsOverlay)).visible,
      isTrue,
    );

    // 2. 点击音量图标 -> 直接静音并记住原音量 80%，再点一次恢复 80%
    await tester.tap(volumeBtn);
    await tester.pumpAndSettle();
    expect(engine.currentVolume, 0);
    expect(find.text('静音'), findsWidgets);

    await tester.tap(volumeBtn);
    await tester.pumpAndSettle();
    expect(engine.currentVolume, 80);

    // 3. 在竖向音量滑块上下拖拽，拉到最底部自动静音
    final sliderRect = tester.getRect(
      find.byKey(const Key('osd_vertical_volume_slider')),
    );
    await tester.dragFrom(
      sliderRect.center,
      Offset(0, sliderRect.height),
    );
    await tester.pumpAndSettle();
    expect(engine.currentVolume, 0);

    // 4. 鼠标横向滑到「1.0x」倍速按钮 -> 无缝替换音量浮窗为倍速浮窗（与点击效果一致）
    await gesture.moveTo(tester.getCenter(find.text('1.0x')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('osd_vertical_volume_popover')), findsNothing);
    expect(find.text('倍速播放'), findsOneWidget);

    // 5. 鼠标滑到「画质」按钮 -> 无缝切换为 Anime4K 超分浮窗
    await gesture.moveTo(tester.getCenter(find.text('画质')));
    await tester.pumpAndSettle();
    expect(find.text('倍速播放'), findsNothing);
    expect(find.text('Anime4K 超分'), findsOneWidget);

    // 6. 鼠标移出舞台后浮窗宽限期结束自动收起，并同步隐藏 OSD
    await gesture.moveTo(const Offset(10, 10));
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pumpAndSettle();
    expect(find.text('Anime4K 超分'), findsNothing);
    expect(
      tester.widget<PlayerControlsOverlay>(find.byType(PlayerControlsOverlay)).visible,
      isFalse,
    );
  });
}
