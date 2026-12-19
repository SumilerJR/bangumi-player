import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:window_manager/window_manager.dart';

import 'app/app.dart';
import 'core/constants/app_constants.dart';
import 'core/network/system_proxy_resolver.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  if (!kIsWeb && (Platform.isMacOS || Platform.isWindows || Platform.isLinux)) {
    await SystemProxyResolver.installGlobalOverrides();
  }

  if (!kIsWeb && (Platform.isMacOS || Platform.isWindows || Platform.isLinux)) {
    final window = WindowManager.instance.getCurrent();
    if (window != null) {
      window.title = AppConstants.appName;
      window.setSize(const Size(1280, 720).toNative(), false);
      window.center();
      window.show();
      window.focus();
    }
  }

  runApp(
    const ProviderScope(
      child: BangumiPlayerApp(),
    ),
  );
}
