import 'package:bangumi_player/app/browse_shell.dart';
import 'package:bangumi_player/app/vertical_tab_transition.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

GoRouter _buildTestRouter({
  required VerticalTabTransitionObserver observer,
  String initialLocation = '/',
}) {
  return GoRouter(
    initialLocation: initialLocation,
    routes: [
      ShellRoute(
        observers: [observer],
        builder: (context, state, child) =>
            BrowseShell(location: state.uri.path, child: child),
        routes: [
          GoRoute(
            path: '/',
            pageBuilder: (context, state) => VerticalTabTransitionPage<void>(
              key: state.pageKey,
              tabIndex: BrowseShell.tabIndexOf('/'),
              observer: observer,
              child: const _MarkerPage('追番页面', key: ValueKey('page_home')),
            ),
          ),
          GoRoute(
            path: '/season',
            pageBuilder: (context, state) => VerticalTabTransitionPage<void>(
              key: state.pageKey,
              tabIndex: BrowseShell.tabIndexOf('/season'),
              observer: observer,
              child: const _MarkerPage('新番页面', key: ValueKey('page_season')),
            ),
          ),
          GoRoute(
            path: '/search',
            pageBuilder: (context, state) => VerticalTabTransitionPage<void>(
              key: state.pageKey,
              tabIndex: BrowseShell.tabIndexOf('/search'),
              observer: observer,
              child: const _MarkerPage('搜索页面', key: ValueKey('page_search')),
            ),
          ),
          GoRoute(
            path: '/library',
            pageBuilder: (context, state) => VerticalTabTransitionPage<void>(
              key: state.pageKey,
              tabIndex: BrowseShell.tabIndexOf('/library'),
              observer: observer,
              child: const _MarkerPage('本地页面', key: ValueKey('page_library')),
            ),
          ),
          GoRoute(
            path: '/player',
            pageBuilder: (context, state) => VerticalTabTransitionPage<void>(
              key: state.pageKey,
              tabIndex: BrowseShell.tabIndexOf('/player'),
              observer: observer,
              child: const _MarkerPage('播放页面', key: ValueKey('page_player')),
            ),
          ),
          GoRoute(
            path: '/settings',
            pageBuilder: (context, state) => VerticalTabTransitionPage<void>(
              key: state.pageKey,
              tabIndex: BrowseShell.tabIndexOf('/settings'),
              observer: observer,
              child: const _MarkerPage('设置页面', key: ValueKey('page_settings')),
            ),
          ),
        ],
      ),
    ],
  );
}

class _MarkerPage extends StatelessWidget {
  const _MarkerPage(this.label, {super.key});

  final String label;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: Colors.white,
      child: Center(child: Text(label)),
    );
  }
}

void main() {
  group('左侧导航上下切换动效（VerticalTabTransitionPage）', () {
    testWidgets('桌面宽屏向下切换栏目（追番 → 本地）时仅纵向自下而上滑动，无左右偏移', (tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(1280, 760);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final observer = VerticalTabTransitionObserver();
      final router = _buildTestRouter(observer: observer);
      addTearDown(router.dispose);

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp.router(
            theme: ThemeData(platform: TargetPlatform.macOS),
            routerConfig: router,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final homeRestTopLeft = tester.getTopLeft(
        find.byKey(const ValueKey('page_home')),
      );
      expect(observer.activeTabIndex, 0);

      // 点击下方栏目「本地」（index 2 > 0）
      await tester.tap(find.text('本地'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));

      final homeLeaving = tester.getTopLeft(
        find.byKey(const ValueKey('page_home')),
      );
      final libraryEntering = tester.getTopLeft(
        find.byKey(const ValueKey('page_library')),
      );

      // 水平方向保持静止（绝不左右滑动）
      expect(homeLeaving.dx, closeTo(homeRestTopLeft.dx, 0.01));
      expect(libraryEntering.dx, closeTo(homeRestTopLeft.dx, 0.01));
      // 纵向：旧页向上离场（y 变小），新页自下方进入（y 仍大于静止位）
      expect(homeLeaving.dy, lessThan(homeRestTopLeft.dy));
      expect(libraryEntering.dy, greaterThan(homeRestTopLeft.dy));

      await tester.pumpAndSettle();
      expect(
        tester.getTopLeft(find.byKey(const ValueKey('page_library'))),
        homeRestTopLeft,
      );
      expect(observer.activeTabIndex, BrowseShell.tabIndexOf('/library'));
    });

    testWidgets('桌面宽屏向上切换栏目（本地 → 追番）时仅纵向自上而下滑动，无左右偏移', (tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(1280, 760);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final observer = VerticalTabTransitionObserver();
      final router = _buildTestRouter(
        observer: observer,
        initialLocation: '/library',
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp.router(
            theme: ThemeData(platform: TargetPlatform.macOS),
            routerConfig: router,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final restTopLeft = tester.getTopLeft(
        find.byKey(const ValueKey('page_library')),
      );
      expect(observer.activeTabIndex, BrowseShell.tabIndexOf('/library'));

      // 点击上方栏目「追番」（index 0 < 2）
      await tester.tap(find.text('追番'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));

      final libraryLeaving = tester.getTopLeft(
        find.byKey(const ValueKey('page_library')),
      );
      final homeEntering = tester.getTopLeft(
        find.byKey(const ValueKey('page_home')),
      );

      expect(libraryLeaving.dx, closeTo(restTopLeft.dx, 0.01));
      expect(homeEntering.dx, closeTo(restTopLeft.dx, 0.01));
      // 纵向：旧页向下离场（y 变大），新页自上方滑入（y 小于静止位）
      expect(libraryLeaving.dy, greaterThan(restTopLeft.dy));
      expect(homeEntering.dy, lessThan(restTopLeft.dy));

      await tester.pumpAndSettle();
      expect(
        tester.getTopLeft(find.byKey(const ValueKey('page_home'))),
        restTopLeft,
      );
      expect(observer.activeTabIndex, 0);
    });

    testWidgets('从设置（index 4）推入播放（index 3）向上滑入，pop 返回后索引与下次方向完全一致', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(1280, 760);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final observer = VerticalTabTransitionObserver();
      final router = _buildTestRouter(
        observer: observer,
        initialLocation: '/settings',
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp.router(
            theme: ThemeData(platform: TargetPlatform.macOS),
            routerConfig: router,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final restTopLeft = tester.getTopLeft(
        find.byKey(const ValueKey('page_settings')),
      );

      // 从「设置」(4) 点击上方「播放」(3) -> context.push('/player')
      await tester.tap(find.text('播放'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));

      final settingsLeaving = tester.getTopLeft(
        find.byKey(const ValueKey('page_settings')),
      );
      final playerEntering = tester.getTopLeft(
        find.byKey(const ValueKey('page_player')),
      );
      // 向上切：播放页自上方进入，设置页向下滑出
      expect(playerEntering.dy, lessThan(restTopLeft.dy));
      expect(settingsLeaving.dy, greaterThan(restTopLeft.dy));

      await tester.pumpAndSettle();
      expect(observer.activeTabIndex, BrowseShell.tabIndexOf('/player'));

      // 模拟播放页返回按钮执行 pop() 回到「设置」
      router.pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));

      final playerPopping = tester.getTopLeft(
        find.byKey(const ValueKey('page_player')),
      );
      final settingsReturning = tester.getTopLeft(
        find.byKey(const ValueKey('page_settings')),
      );
      // 反向回退：播放页向上滑出，设置页自下方回位
      expect(playerPopping.dy, lessThan(restTopLeft.dy));
      expect(settingsReturning.dy, greaterThan(restTopLeft.dy));

      await tester.pumpAndSettle();
      // observer 准确恢复到「设置」
      expect(observer.activeTabIndex, BrowseShell.tabIndexOf('/settings'));

      // 此时从「设置」(4) 切「新番」(1) 仍识别为向上切换（自上而下进入）
      await tester.tap(find.text('新番'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      expect(
        tester.getTopLeft(find.byKey(const ValueKey('page_season'))).dy,
        lessThan(restTopLeft.dy),
      );
      await tester.pumpAndSettle();
      expect(observer.activeTabIndex, 1);
    });

    testWidgets('从详情页（MaterialPageRoute）推入保留横向动效，再点左侧栏目自动上下衔接', (tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(1280, 760);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final observer = VerticalTabTransitionObserver();
      final router = _buildTestRouter(observer: observer);
      addTearDown(router.dispose);

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp.router(
            theme: ThemeData(platform: TargetPlatform.macOS),
            routerConfig: router,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final restTopLeft = tester.getTopLeft(
        find.byKey(const ValueKey('page_home')),
      );

      // 在追番页内推入番剧详情页（MaterialPageRoute），保持 macOS 原生横向进入
      final homeContext = tester.element(
        find.byKey(const ValueKey('page_home')),
      );
      Navigator.of(homeContext, rootNavigator: false).push(
        MaterialPageRoute<void>(
          builder: (_) =>
              const _MarkerPage('番剧详情页', key: ValueKey('page_detail')),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));

      final detailEntering = tester.getTopLeft(
        find.byKey(const ValueKey('page_detail')),
      );
      expect(detailEntering.dx, greaterThan(restTopLeft.dx));
      expect(detailEntering.dy, closeTo(restTopLeft.dy, 0.01));

      await tester.pumpAndSettle();
      // 底层激活栏目仍为追番（0）
      expect(observer.activeTabIndex, 0);

      // 从详情页直接点击左侧「新番」(index 1 > 0) -> 详情页协同向上离场，新番页自下方滑入
      await tester.tap(find.text('新番'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));

      final detailLeaving = tester.getTopLeft(
        find.byKey(const ValueKey('page_detail')),
      );
      final seasonEntering = tester.getTopLeft(
        find.byKey(const ValueKey('page_season')),
      );
      expect(detailLeaving.dx, closeTo(restTopLeft.dx, 0.01));
      expect(detailLeaving.dy, lessThan(restTopLeft.dy));
      expect(seasonEntering.dx, closeTo(restTopLeft.dx, 0.01));
      expect(seasonEntering.dy, greaterThan(restTopLeft.dy));

      await tester.pumpAndSettle();
      expect(observer.activeTabIndex, 1);
    });

    testWidgets('快速连续切换栏目（追番 → 设置 → 本地）中途转向无异常且方向正确', (tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(1280, 760);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final observer = VerticalTabTransitionObserver();
      final router = _buildTestRouter(observer: observer);
      addTearDown(router.dispose);

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp.router(
            theme: ThemeData(platform: TargetPlatform.macOS),
            routerConfig: router,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final restTopLeft = tester.getTopLeft(
        find.byKey(const ValueKey('page_home')),
      );

      // 先点「设置」(0 -> 4)，动画刚播 50ms 立即再点「本地」(4 -> 2)
      await tester.tap(find.text('设置'));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(find.text('本地'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      // 从设置(4)回到本地(2)是向上切换，因此本地页自上方进入
      expect(
        tester.getTopLeft(find.byKey(const ValueKey('page_library'))).dy,
        lessThan(restTopLeft.dy),
      );

      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(observer.activeTabIndex, BrowseShell.tabIndexOf('/library'));
    });

    testWidgets('窄屏底部横向 NavigationBar 时自动切换为左右滑动，且尊重系统减弱动效设置', (tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(640, 720);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final observer = VerticalTabTransitionObserver();
      final router = _buildTestRouter(observer: observer);
      addTearDown(router.dispose);

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp.router(
            theme: ThemeData(platform: TargetPlatform.macOS),
            routerConfig: router,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(NavigationBar), findsOneWidget);

      final restTopLeft = tester.getTopLeft(
        find.byKey(const ValueKey('page_home')),
      );

      await tester.tap(find.text('新番'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));

      final seasonEntering = tester.getTopLeft(
        find.byKey(const ValueKey('page_season')),
      );
      expect(seasonEntering.dx, greaterThan(restTopLeft.dx));
      expect(seasonEntering.dy, closeTo(restTopLeft.dy, 0.01));

      await tester.pumpAndSettle();

      // 开启系统减弱动效（disableAnimations: true）后不产生位移偏移
      await tester.pumpWidget(
        ProviderScope(
          child: MediaQuery(
            data: const MediaQueryData(
              size: Size(1280, 760),
              disableAnimations: true,
            ),
            child: MaterialApp.router(
              theme: ThemeData(platform: TargetPlatform.macOS),
              routerConfig: router,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final staticRest = tester.getTopLeft(
        find.byKey(const ValueKey('page_season')),
      );
      await tester.tap(find.text('本地'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      expect(
        tester.getTopLeft(find.byKey(const ValueKey('page_library'))),
        staticRest,
      );
      await tester.pumpAndSettle();
    });

    testWidgets('Esc 关闭栏目内的详情页；再次点击当前栏目回到栏目首页', (tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(1280, 760);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final observer = VerticalTabTransitionObserver();
      final router = _buildTestRouter(
        observer: observer,
        initialLocation: '/library',
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp.router(
            theme: ThemeData(platform: TargetPlatform.macOS),
            routerConfig: router,
          ),
        ),
      );
      await tester.pumpAndSettle();

      void pushDetail(String label) {
        final ctx = tester.element(find.byKey(const ValueKey('page_library')));
        Navigator.of(
          ctx,
        ).push(MaterialPageRoute<void>(builder: (_) => _MarkerPage(label)));
      }

      // Esc 等同返回按钮：关闭详情页
      pushDetail('番剧详情页');
      await tester.pumpAndSettle();
      expect(find.text('番剧详情页'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text('番剧详情页'), findsNothing);
      expect(find.text('本地页面'), findsOneWidget);

      // 叠两层二级页后再次点击「本地」：一次性回到栏目首页
      pushDetail('番剧详情页');
      await tester.pumpAndSettle();
      final detailCtx = tester.element(find.text('番剧详情页'));
      Navigator.of(detailCtx).push(
        MaterialPageRoute<void>(builder: (_) => const _MarkerPage('三级页面')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('本地'));
      await tester.pumpAndSettle();
      expect(find.text('三级页面'), findsNothing);
      expect(find.text('番剧详情页'), findsNothing);
      expect(find.text('本地页面'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
