import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:window_manager/window_manager.dart';

import '../features/player/presentation/player_controller.dart';
import 'bangumi_theme.dart';
import 'bangumi_toast.dart';

/// 追番、媒体库、播放与设置共享左侧常驻导航（方案 B）；进入全屏播放时自动隐藏导航栏。
class BrowseShell extends ConsumerWidget {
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
  Widget build(BuildContext context, WidgetRef ref) {
    final index = tabIndexOf(location);
    final isPlayerFullscreen = location == '/player' &&
        ref.watch(playerControllerProvider.select((s) => s.isFullscreen));

    final wide = isWideLayout(MediaQuery.sizeOf(context));
    final useMacImmersive = !isPlayerFullscreen &&
        (immersiveMacTitleBar ??
            (!kIsWeb &&
                Platform.isMacOS &&
                !Platform.environment.containsKey('FLUTTER_TEST')));

    Future<void> navigate(int target) async {
      final path = _items[target].$1;
      if (path == location) return;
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

    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.keyK, meta: true): () {
          if (!isPlayerFullscreen) {
            navigate(tabIndexOf('/search'));
          }
        },
        const SingleActivator(LogicalKeyboardKey.keyK, control: true): () {
          if (!isPlayerFullscreen) {
            navigate(tabIndexOf('/search'));
          }
        },
      },
      child: Theme(
      data: _theme,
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
                          gradient: const LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [
                              Color(0xFFF59AA2),
                              BangumiTheme.primaryPink,
                            ],
                          ),
                          borderRadius: BorderRadius.circular(14),
                          boxShadow: const [
                            BoxShadow(
                              color: Color(0x36E0707D),
                              blurRadius: 12,
                              offset: Offset(0, 4),
                            ),
                          ],
                        ),
                        child: const SizedBox.square(
                          dimension: 44,
                          child: Icon(
                            Icons.live_tv_rounded,
                            color: Colors.white,
                            size: 25,
                          ),
                        ),
                      ),
                    ),
                  ),
                  destinations: [
                    for (final item in _items)
                      NavigationRailDestination(
                        icon: Icon(item.$3),
                        selectedIcon: Icon(item.$4),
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
                        Expanded(child: child),
                      ],
                    )
                  : child,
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
                    for (final item in _items)
                      NavigationDestination(
                        icon: Icon(item.$3),
                        selectedIcon: Icon(item.$4),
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
