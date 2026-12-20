import 'package:bangumi_player/app/browse_shell.dart';
import 'package:bangumi_player/core/player/mpv_player_engine.dart';
import 'package:bangumi_player/features/player/presentation/player_controller.dart';
import 'package:bangumi_player/features/player/presentation/player_controls_overlay.dart';
import 'package:bangumi_player/features/player/presentation/player_page.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind, kDoubleTapTimeout;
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
  Duration get currentDuration => Duration.zero;
  @override
  Duration get currentPosition => Duration.zero;
  @override
  double get currentRate => 1;
  @override
  double get currentVolume => 100;
  @override
  Stream<Duration> get durationStream => const Stream.empty();
  @override
  Stream<Duration> get positionStream => const Stream.empty();
  @override
  Stream<bool> get playingStream => const Stream.empty();
  @override
  Stream<double> get rateStream => const Stream.empty();
  @override
  Stream<double> get volumeStream => const Stream.empty();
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

    // 第一次单击视频舞台 -> 暂停播放
    await tester.tapAt(stageCenter);
    await tester.pump(kDoubleTapTimeout);
    await tester.pumpAndSettle();
    expect(engine.isPlaying, isFalse);
    expect(
      tester.widget<PlayerControlsOverlay>(find.byType(PlayerControlsOverlay)).visible,
      isTrue,
    );

    // 第二次单击视频舞台 -> 恢复播放
    await tester.tapAt(stageCenter);
    await tester.pump(kDoubleTapTimeout);
    await tester.pumpAndSettle();
    expect(engine.isPlaying, isTrue);
  });
}
