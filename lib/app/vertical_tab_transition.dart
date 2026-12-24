import 'package:material_ui/material_ui.dart';

import 'browse_shell.dart';

/// 追踪 `ShellRoute` 内顶层栏目路由栈，为新进入的栏目页准确计算切换方向
/// （兼容 `context.go`、`context.push`、`context.pop`、快速连点以及详情页 `MaterialPageRoute` 叠加场景）。
class VerticalTabTransitionObserver extends NavigatorObserver {
  final List<VerticalTabPageRoute<dynamic>> _liveTabRoutes = [];

  /// 当前位于导航栈最顶端的顶层栏目索引；尚未进入任何栏目时返回 `null`。
  int? get activeTabIndex =>
      _liveTabRoutes.isNotEmpty ? _liveTabRoutes.last.tabIndex : null;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is VerticalTabPageRoute<dynamic>) {
      _liveTabRoutes.add(route);
    }
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is VerticalTabPageRoute<dynamic>) {
      _liveTabRoutes.remove(route);
    }
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is VerticalTabPageRoute<dynamic>) {
      _liveTabRoutes.remove(route);
    }
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    if (oldRoute is VerticalTabPageRoute<dynamic>) {
      final index = _liveTabRoutes.indexOf(oldRoute);
      if (index >= 0) {
        if (newRoute is VerticalTabPageRoute<dynamic>) {
          _liveTabRoutes[index] = newRoute;
        } else {
          _liveTabRoutes.removeAt(index);
        }
        return;
      }
    }
    if (newRoute is VerticalTabPageRoute<dynamic>) {
      _liveTabRoutes.add(newRoute);
    }
  }
}

/// 顶层导航栏目专用的方向感知切换页：
/// - 桌面宽屏（左侧纵向 `NavigationRail`）：按栏目上下顺序执行纵向平滑滑动 + 淡入淡出；
///   点击下方栏目时新页自下而上滑入、旧页向上滑出；点击上方栏目时新页自上而下滑入、旧页向下滑出。
/// - 窄屏（底部横向 `NavigationBar`）：自动切换为与底栏一致的左右方向滑动。
/// - 通过 `delegatedTransition` 与下层 `VerticalTabPageRoute` 及 `MaterialPageRoute`（如番剧详情页）
///   协同离场，同时不干扰番剧详情页自身的横向推入 / 返回动画。
class VerticalTabTransitionPage<T> extends Page<T> {
  const VerticalTabTransitionPage({
    required this.tabIndex,
    required this.observer,
    required this.child,
    this.transitionDuration = const Duration(milliseconds: 260),
    this.reverseTransitionDuration = const Duration(milliseconds: 240),
    this.maintainState = true,
    this.opaque = true,
    super.key,
    super.name,
    super.arguments,
    super.restorationId,
  });

  /// 当前路由在左侧导航栏中的顺序索引（自上而下从 0 递增）。
  final int tabIndex;

  /// 同属当前 `ShellRoute` 的路由观察器，用于读取切换前的激活栏目索引。
  final VerticalTabTransitionObserver observer;

  /// 目标页面子树。
  final Widget child;

  /// 前进切换时长（默认 260ms，贴合桌面端利落手感）。
  final Duration transitionDuration;

  /// 返回（`pop`）切换时长（默认 240ms）。
  final Duration reverseTransitionDuration;

  /// 页面退居后台时是否保留状态。
  final bool maintainState;

  /// 过渡结束后是否遮蔽下层路由以节省重绘开销。
  final bool opaque;

  @override
  Route<T> createRoute(BuildContext context) {
    final previousIndex = observer.activeTabIndex;
    // 目标栏目位于当前栏目下方（或首次加载）取 +1（自下而上进入）；位于上方取 -1（自上而下进入）。
    final enterDirection =
        (previousIndex == null || tabIndex >= previousIndex) ? 1 : -1;
    return VerticalTabPageRoute<T>(
      page: this,
      enterDirection: enterDirection,
    );
  }
}

/// 由 [VerticalTabTransitionPage] 创建的自定义 `PageRoute`。
class VerticalTabPageRoute<T> extends PageRoute<T> {
  VerticalTabPageRoute({
    required VerticalTabTransitionPage<T> page,
    required this.enterDirection,
  }) : super(settings: page);

  /// 进场方向：`+1` 表示向下方栏目切换（新页自下而上进入，旧页向上离场）；
  /// `-1` 表示向上方栏目切换（新页自上而下进入，旧页向下离场）。
  final int enterDirection;

  VerticalTabTransitionPage<T> get _page =>
      settings as VerticalTabTransitionPage<T>;

  /// 当前路由对应的左侧导航栏目索引。
  int get tabIndex => _page.tabIndex;

  static const double _incomingTravel = 0.16;
  static const double _outgoingTravel = 0.10;
  static const Curve _fadeInInterval = Interval(
    0.04,
    0.62,
    curve: Curves.easeOutCubic,
  );
  static const Curve _fadeOutInterval = Interval(
    0.0,
    0.48,
    curve: Curves.easeOutCubic,
  );

  // 每条路由实例持有独立的委托动画闭包，确保 Flutter ModalRoute 在相邻两个
  // VerticalTabPageRoute 之间也会根据新路由的 enterDirection 同步旧页离场方向。
  late final DelegatedTransitionBuilder _delegatedTransitionBuilder =
      _buildDelegatedTransition;

  @override
  DelegatedTransitionBuilder? get delegatedTransition =>
      _delegatedTransitionBuilder;

  @override
  Duration get transitionDuration => _page.transitionDuration;

  @override
  Duration get reverseTransitionDuration => _page.reverseTransitionDuration;

  @override
  bool get maintainState => _page.maintainState;

  @override
  bool get opaque => _page.opaque;

  @override
  Color? get barrierColor => null;

  @override
  String? get barrierLabel => null;

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    return Semantics(
      scopesRoute: true,
      explicitChildNodes: true,
      child: _page.child,
    );
  }

  static Offset _directionalOffset(BuildContext context, double signedDelta) {
    final isVertical = BrowseShell.isWideLayout(MediaQuery.sizeOf(context));
    return isVertical ? Offset(0, signedDelta) : Offset(signedDelta, 0);
  }

  Widget? _buildDelegatedTransition(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    bool allowSnapshotting,
    Widget? child,
  ) {
    if (child == null) return null;
    final exitEndOffset = _directionalOffset(
      context,
      -_outgoingTravel * enterDirection,
    );
    return _DirectionalSlideFadeTransition(
      animation: secondaryAnimation,
      beginOffset: Offset.zero,
      endOffset: exitEndOffset,
      beginOpacity: 1.0,
      endOpacity: 0.0,
      fadeForwardInterval: _fadeOutInterval,
      fadeReverseInterval: _fadeInInterval,
      child: child,
    );
  }

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final enterBeginOffset = _directionalOffset(
      context,
      _incomingTravel * enterDirection,
    );
    return _DirectionalSlideFadeTransition(
      animation: animation,
      beginOffset: enterBeginOffset,
      endOffset: Offset.zero,
      beginOpacity: 0.0,
      endOpacity: 1.0,
      fadeForwardInterval: _fadeInInterval,
      fadeReverseInterval: _fadeOutInterval,
      child: child,
    );
  }
}

class _DirectionalSlideFadeTransition extends StatefulWidget {
  const _DirectionalSlideFadeTransition({
    required this.animation,
    required this.beginOffset,
    required this.endOffset,
    required this.beginOpacity,
    required this.endOpacity,
    required this.fadeForwardInterval,
    required this.fadeReverseInterval,
    required this.child,
  });

  final Animation<double> animation;
  final Offset beginOffset;
  final Offset endOffset;
  final double beginOpacity;
  final double endOpacity;
  final Curve fadeForwardInterval;
  final Curve fadeReverseInterval;
  final Widget child;

  @override
  State<_DirectionalSlideFadeTransition> createState() =>
      _DirectionalSlideFadeTransitionState();
}

class _DirectionalSlideFadeTransitionState
    extends State<_DirectionalSlideFadeTransition> {
  late CurvedAnimation _slideCurved;
  late CurvedAnimation _fadeCurved;

  @override
  void initState() {
    super.initState();
    _initAnimations();
  }

  void _initAnimations() {
    _slideCurved = CurvedAnimation(
      parent: widget.animation,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeOutCubic,
    );
    _fadeCurved = CurvedAnimation(
      parent: widget.animation,
      curve: widget.fadeForwardInterval,
      reverseCurve: widget.fadeReverseInterval,
    );
  }

  @override
  void didUpdateWidget(_DirectionalSlideFadeTransition oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.animation != oldWidget.animation ||
        widget.fadeForwardInterval != oldWidget.fadeForwardInterval ||
        widget.fadeReverseInterval != oldWidget.fadeReverseInterval) {
      _slideCurved.dispose();
      _fadeCurved.dispose();
      _initAnimations();
    }
  }

  @override
  void dispose() {
    _slideCurved.dispose();
    _fadeCurved.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) {
      return widget.child;
    }
    return FadeTransition(
      opacity: _fadeCurved.drive(
        Tween<double>(begin: widget.beginOpacity, end: widget.endOpacity),
      ),
      child: SlideTransition(
        position: _slideCurved.drive(
          Tween<Offset>(begin: widget.beginOffset, end: widget.endOffset),
        ),
        child: widget.child,
      ),
    );
  }
}
