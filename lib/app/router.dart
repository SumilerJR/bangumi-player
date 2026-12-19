import 'package:go_router/go_router.dart';

import '../features/bangumi/presentation/collection_page.dart';
import '../features/library/presentation/library_page.dart';
import '../features/player/presentation/player_page.dart';
import '../features/season/presentation/season_page.dart';
import '../features/settings/presentation/settings_page.dart';
import 'browse_shell.dart';

final appRouter = GoRouter(
  initialLocation: '/',
  routes: [
    ShellRoute(
      builder: (context, state, child) =>
          BrowseShell(location: state.uri.path, child: child),
      routes: [
        GoRoute(
          path: '/',
          builder: (context, state) => const CollectionPage(),
        ),
        GoRoute(
          path: '/season',
          builder: (context, state) => const SeasonPage(),
        ),
        GoRoute(
          path: '/library',
          builder: (context, state) => const LibraryPage(),
        ),
        GoRoute(
          path: '/player',
          builder: (context, state) {
            final filePath =
                state.extra is String ? state.extra! as String : null;
            return PlayerPage(initialFilePath: filePath);
          },
        ),
        GoRoute(
          path: '/settings',
          builder: (context, state) => const SettingsPage(),
        ),
      ],
    ),
  ],
);
