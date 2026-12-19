import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../core/constants/app_constants.dart';
import 'bangumi_theme.dart';
import 'bangumi_toast.dart';
import 'router.dart';

class BangumiPlayerApp extends StatelessWidget {
  const BangumiPlayerApp({super.key});

  static bool get _shouldShieldMacOsAccessibilityBridge =>
      !kIsWeb &&
      Platform.isMacOS &&
      !Platform.environment.containsKey('FLUTTER_TEST');

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: AppConstants.appName,
      debugShowCheckedModeBanner: false,
      themeMode: ThemeMode.light,
      theme: BangumiTheme.light(),
      routerConfig: appRouter,
      builder: (context, child) {
        if (child == null) return const SizedBox.shrink();
        // macOS 26+ 下第三方截图工具（如 Snipaste / 微信截图）探测窗口内 AXUIElement 时，
        // 会激活 FlutterMacOS 引擎的 AccessibilityBridge，并在任意 Overlay/Tooltip/弹幕/列表节点
        // 发生重挂载时触发 C++ CreateRemoveReparentedNodesUpdate(0x48) 段错误崩溃。
        // 在桌面 macOS 运行态收敛根语义节点（不影响系统窗口框选截图与键鼠交互，且保留测试环境语义断言）。
        if (_shouldShieldMacOsAccessibilityBridge) {
          return ExcludeSemantics(
            child: _HotReloadSnackBarCleaner(child: child),
          );
        }
        return _HotReloadSnackBarCleaner(child: child);
      },
    );
  }
}

class _HotReloadSnackBarCleaner extends StatefulWidget {
  const _HotReloadSnackBarCleaner({required this.child});

  final Widget child;

  @override
  State<_HotReloadSnackBarCleaner> createState() =>
      _HotReloadSnackBarCleanerState();
}

class _HotReloadSnackBarCleanerState extends State<_HotReloadSnackBarCleaner> {
  @override
  void reassemble() {
    super.reassemble();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      BangumiToast.dismiss();
      if (mounted) {
        ScaffoldMessenger.maybeOf(context)?.clearSnackBars();
      }
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
