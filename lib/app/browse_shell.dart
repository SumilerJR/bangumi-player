import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:window_manager/window_manager.dart';

import '../features/player/presentation/player_controller.dart';
import '../features/settings/domain/app_shortcuts.dart';
import '../features/settings/presentation/settings_controller.dart';
import '../features/update/presentation/app_update_controller.dart';
import '../features/update/presentation/app_update_dialog.dart';
import 'bangumi_theme.dart';
import 'bangumi_toast.dart';

/// 追番、媒体库、播放与设置共享左侧常驻导航（方案 B）；进入全屏播放时自动隐藏导航栏。
class BrowseShell extends ConsumerStatefulWidget {
  const BrowseShell({
    super.key,
    required this.location,
    required this.child,
    this.immersiveMacTitleBar,
  });

  final String location;
  final Widget child;

  /// 是否启用 macOS 沉浸式无标题栏安全区（红黄绿交通灯内嵌在左侧樱花粉导航栏顶部 + 顶边拖拽条）。
  /// 默认在 macOS 桌面运行时自动开启，测试环境可通过参数显式覆盖验证。
  final bool? immersiveMacTitleBar;

  static const _items = [
    ('/', '追番', Icons.favorite_border_rounded, Icons.favorite_rounded),
    (
      '/season',
      '新番',
      Icons.calendar_month_outlined,
      Icons.calendar_month_rounded,
    ),
    ('/search', '搜索', Icons.search_rounded, Icons.saved_search_rounded),
    ('/library', '本地', Icons.folder_outlined, Icons.folder_rounded),
    (
      '/player',
      '播放',
      Icons.play_circle_outline_rounded,
      Icons.play_circle_fill_rounded,
    ),
    ('/settings', '设置', Icons.settings_outlined, Icons.settings_rounded),
  ];

  /// 桌面宽屏断点：满足条件时显示左侧纵向 `NavigationRail`，否则退回底部横向 `NavigationBar`。
  static bool isWideLayout(Size size) =>
      size.width >= 760 && size.height >= 440;

  /// 根据路由路径查询左侧导航栏的自上而下顺序索引；未命中时回落为 `0`（追番）。
  static int tabIndexOf(String location) {
    final rawIndex = _items.indexWhere((item) => item.$1 == location);
    return rawIndex >= 0 ? rawIndex : 0;
  }

  // 使用 getter 而非 static final 缓存，确保热重载（r）修改主题色值后立即生效。
  static ThemeData get _theme => BangumiTheme.light();

  @override
  ConsumerState<BrowseShell> createState() => _BrowseShellState();
}

class _BrowseShellState extends ConsumerState<BrowseShell> {
  /// 查找内容区的栏目导航器（ShellRoute 嵌套 Navigator，详情页等二级页面均压在其栈上）。
  /// 仅在点击 / 按键回调中调用，不在 build 期间遍历元素树。
  NavigatorState? _shellNavigator() {
    NavigatorState? found;
    void visit(Element element) {
      if (found != null) return;
      if (element is StatefulElement && element.state is NavigatorState) {
        found = element.state as NavigatorState;
        return;
      }
      element.visitChildren(visit);
    }

    if (mounted) context.visitChildElements(visit);
    return found;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(appUpdateControllerProvider.notifier).scheduleStartupCheck();
    });
  }

  Widget _buildNavIcon(IconData icon, {required bool showUpdateDot}) {
    if (!showUpdateDot) return Icon(icon);
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Icon(icon),
        Positioned(
          top: -2,
          right: -4,
          child: Container(
            key: const Key('settings_update_badge_dot'),
            width: 8,
            height: 8,
            decoration: BoxDecoration(
              color: BangumiTheme.primaryPink,
              shape: BoxShape.circle,
              border: Border.all(color: BangumiTheme.railBg, width: 1.5),
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final location = widget.location;
    final index = BrowseShell.tabIndexOf(location);
    final isPlayerFullscreen =
        location == '/player' &&
        ref.watch(playerControllerProvider.select((s) => s.isFullscreen));
    final hasActionableUpdate = ref.watch(
      appUpdateControllerProvider.select((s) => s.hasActionableUpdate),
    );

    ref.listen<int>(
      appUpdateControllerProvider.select((s) => s.silentReadyNoticeSeq),
      (previous, next) {
        if (next <= 0 || next == previous) return;
        final release = ref.read(appUpdateControllerProvider).release;
        if (release == null || !mounted) return;
        BangumiToast.show(
          context,
          '新版本 ${release.tagName} 已在后台校验就绪',
          type: BangumiToastType.success,
          duration: const Duration(seconds: 5),
          actionLabel: '立即查看',
          onAction: () {
            if (mounted) showAppUpdateDialog(context);
          },
        );
      },
    );

    final wide = BrowseShell.isWideLayout(MediaQuery.sizeOf(context));
    final useMacImmersive =
        !isPlayerFullscreen &&
        (widget.immersiveMacTitleBar ??
            (!kIsWeb &&
                Platform.isMacOS &&
                !Platform.environment.containsKey('FLUTTER_TEST')));

    Future<void> navigate(int target) async {
      final path = BrowseShell._items[target].$1;
      if (path == location) {
        // 再次点击当前栏目：逐层关闭该栏目内打开的详情等二级页面，回到栏目首页。
        _shellNavigator()?.popUntil((route) => route.settings is Page);
        return;
      }
      // 切换顶层栏目时立即清理上一页残留的顶部 Toast / 底部提示条，避免跨页滞留。
      BangumiToast.dismiss();
      ScaffoldMessenger.maybeOf(context)?.clearSnackBars();
      // 从播放页切到其它栏目时主动暂停并保存进度，避免后台播放误点格子。
      if (location == '/player') {
        await ref
            .read(playerControllerProvider.notifier)
            .pauseForNavigationExit();
      }
      if (!context.mounted) return;
      if (path == '/player') {
        context.push(path);
      } else {
        context.go(path);
      }
    }

    final searchShortcut = ref.watch(
      appShortcutsProvider.select(
        (c) => c.bindingOf(AppShortcutAction.openGlobalSearch),
      ),
    );
    final isDefaultSearchShortcut = !ref.watch(
      appShortcutsProvider.select(
        (c) => c.isModified(AppShortcutAction.openGlobalSearch),
      ),
    );

    void openSearch() {
      if (!isPlayerFullscreen) {
        navigate(BrowseShell.tabIndexOf('/search'));
      }
    }

    final escBinding = ref.watch(
      appShortcutsProvider.select(
        (c) => c.bindingOf(AppShortcutAction.exitFullscreen),
      ),
    );

    // Esc 与左上角「返回」按钮一致：正在编辑文本时先失焦，否则关闭当前栏目内的二级页面；
    // 播放页自身会优先处理 Esc（全屏退出全屏 / 非全屏返回），弹窗与菜单仍由其自身关闭。
    void handleEscBack() {
      final focusContext = FocusManager.instance.primaryFocus?.context;
      if (focusContext != null &&
          (focusContext.widget is EditableText ||
              focusContext.findAncestorWidgetOfExactType<EditableText>() !=
                  null)) {
        FocusManager.instance.primaryFocus?.unfocus();
        return;
      }
      final navigator = _shellNavigator();
      if (navigator != null && navigator.canPop()) {
        navigator.maybePop();
      }
    }

    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        searchShortcut.toActivator(): openSearch,
        if (isDefaultSearchShortcut && !searchShortcut.control)
          const SingleActivator(LogicalKeyboardKey.keyK, control: true):
              openSearch,
        escBinding.toActivator(): handleEscBack,
      },
      child: Theme(
        data: BrowseShell._theme,
        child: Scaffold(
          body: Row(
            children: [
              if (wide && !isPlayerFullscreen)
                DecoratedBox(
                  decoration: const BoxDecoration(
                    color: BangumiTheme.railBg,
                    border: Border(
                      right: BorderSide(color: BangumiTheme.divider),
                    ),
                  ),
                  child: NavigationRail(
                    backgroundColor: Colors.transparent,
                    minWidth: 88,
                    labelType: NavigationRailLabelType.all,
                    selectedIndex: index,
                    onDestinationSelected: navigate,
                    leading: DragToMoveArea(
                      child: Padding(
                        padding: EdgeInsets.only(
                          top: useMacImmersive ? 42 : 16,
                          bottom: useMacImmersive ? 20 : 26,
                        ),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(12),
                            boxShadow: const [
                              BoxShadow(
                                color: Color(0x28D85C72),
                                blurRadius: 10,
                                offset: Offset(0, 3),
                              ),
                            ],
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(12),
                            child: Image.asset(
                              'assets/images/app_logo.png',
                              width: 44,
                              height: 44,
                              fit: BoxFit.cover,
                              filterQuality: FilterQuality.medium,
                            ),
                          ),
                        ),
                      ),
                    ),
                    destinations: [
                      for (final item in BrowseShell._items)
                        NavigationRailDestination(
                          icon: _buildNavIcon(
                            item.$3,
                            showUpdateDot:
                                item.$1 == '/settings' && hasActionableUpdate,
                          ),
                          selectedIcon: _buildNavIcon(
                            item.$4,
                            showUpdateDot:
                                item.$1 == '/settings' && hasActionableUpdate,
                          ),
                          label: Text(item.$2),
                        ),
                    ],
                  ),
                ),
              Expanded(
                child: useMacImmersive
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          SizedBox(
                            height: wide ? 12 : 28,
                            child: DragToMoveArea(
                              child: const ColoredBox(
                                color: BangumiTheme.canvasBg,
                                child: SizedBox.expand(),
                              ),
                            ),
                          ),
                          Expanded(child: widget.child),
                        ],
                      )
                    : widget.child,
              ),
            ],
          ),
          bottomNavigationBar: (wide || isPlayerFullscreen)
              ? null
              : DecoratedBox(
                  decoration: const BoxDecoration(
                    border: Border(
                      top: BorderSide(color: BangumiTheme.divider),
                    ),
                  ),
                  child: NavigationBar(
                    backgroundColor: BangumiTheme.railBg,
                    height: 68,
                    selectedIndex: index,
                    onDestinationSelected: navigate,
                    destinations: [
                      for (final item in BrowseShell._items)
                        NavigationDestination(
                          icon: _buildNavIcon(
                            item.$3,
                            showUpdateDot:
                                item.$1 == '/settings' && hasActionableUpdate,
                          ),
                          selectedIcon: _buildNavIcon(
                            item.$4,
                            showUpdateDot:
                                item.$1 == '/settings' && hasActionableUpdate,
                          ),
                          label: item.$2,
                        ),
                    ],
                  ),
                ),
        ),
      ),
    );
  }
}
