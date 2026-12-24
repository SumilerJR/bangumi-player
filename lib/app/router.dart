import 'package:go_router/go_router.dart';

import '../features/bangumi/presentation/collection_page.dart';
import '../features/library/presentation/library_page.dart';
import '../features/player/presentation/player_page.dart';
import '../features/search/presentation/search_page.dart';
import '../features/season/presentation/season_page.dart';
import '../features/settings/presentation/settings_page.dart';
import 'browse_shell.dart';
import 'vertical_tab_transition.dart';

/// 构建主应用路由器：顶层左侧导航栏目统一采用方向感知的上下过渡动效。
GoRouter createAppRouter({String initialLocation = '/'}) {
  final tabTransitionObserver = VerticalTabTransitionObserver();

  return GoRouter(
    initialLocation: initialLocation,
    routes: [
      ShellRoute(
        observers: [tabTransitionObserver],
        builder: (context, state, child) =>
            BrowseShell(location: state.uri.path, child: child),
        routes: [
          GoRoute(
            path: '/',
            pageBuilder: (context, state) => VerticalTabTransitionPage<void>(
              key: state.pageKey,
              tabIndex: BrowseShell.tabIndexOf('/'),
              observer: tabTransitionObserver,
              child: const CollectionPage(),
            ),
          ),
          GoRoute(
            path: '/season',
            pageBuilder: (context, state) => VerticalTabTransitionPage<void>(
              key: state.pageKey,
              tabIndex: BrowseShell.tabIndexOf('/season'),
              observer: tabTransitionObserver,
              child: const SeasonPage(),
            ),
          ),
          GoRoute(
            path: '/search',
            pageBuilder: (context, state) => VerticalTabTransitionPage<void>(
              key: state.pageKey,
              tabIndex: BrowseShell.tabIndexOf('/search'),
              observer: tabTransitionObserver,
              child: const SearchPage(),
            ),
          ),
          GoRoute(
            path: '/library',
            pageBuilder: (context, state) => VerticalTabTransitionPage<void>(
              key: state.pageKey,
              tabIndex: BrowseShell.tabIndexOf('/library'),
              observer: tabTransitionObserver,
              child: const LibraryPage(),
            ),
          ),
          GoRoute(
            path: '/player',
            pageBuilder: (context, state) {
              final filePath =
                  state.extra is String ? state.extra! as String : null;
              return VerticalTabTransitionPage<void>(
                key: state.pageKey,
                tabIndex: BrowseShell.tabIndexOf('/player'),
                observer: tabTransitionObserver,
                child: PlayerPage(initialFilePath: filePath),
              );
            },
          ),
          GoRoute(
            path: '/settings',
            pageBuilder: (context, state) => VerticalTabTransitionPage<void>(
              key: state.pageKey,
              tabIndex: BrowseShell.tabIndexOf('/settings'),
              observer: tabTransitionObserver,
              child: const SettingsPage(),
            ),
          ),
        ],
      ),
    ],
  );
}

final appRouter = createAppRouter();
