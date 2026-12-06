import 'package:go_router/go_router.dart';

import '../features/library/presentation/library_page.dart';
import '../features/player/presentation/player_page.dart';
import '../features/settings/presentation/settings_page.dart';

final appRouter = GoRouter(
  initialLocation: '/library',
  routes: [
    GoRoute(
      path: '/library',
      builder: (context, state) => const LibraryPage(),
    ),
    GoRoute(
      path: '/player',
      builder: (context, state) {
        final filePath = state.extra is String ? state.extra! as String : null;
        return PlayerPage(initialFilePath: filePath);
      },
    ),
    GoRoute(
      path: '/settings',
      builder: (context, state) => const SettingsPage(),
    ),
  ],
);
