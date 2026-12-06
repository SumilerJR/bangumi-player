import 'package:material_ui/material_ui.dart';

import '../core/constants/app_constants.dart';
import 'router.dart';

class BangumiPlayerApp extends StatelessWidget {
  const BangumiPlayerApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: AppConstants.appName,
      debugShowCheckedModeBanner: false,
      themeMode: ThemeMode.dark,
      darkTheme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        colorSchemeSeed: const Color(0xFFF09199),
        scaffoldBackgroundColor: const Color(0xFF121316),
      ),
      routerConfig: appRouter,
    );
  }
}
