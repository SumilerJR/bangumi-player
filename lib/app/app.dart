import 'dart:async';
import 'dart:io';
import 'dart:ui' show AppExitResponse;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/constants/app_constants.dart';
import '../core/logging/app_logger.dart';
import '../features/bangumi/data/bangumi_repository.dart';
import '../features/bangumi/domain/bangumi_models.dart';
import '../features/bangumi/presentation/collection_providers.dart';
import '../features/danmaku/data/danmaku_repository.dart';
import '../features/library/presentation/library_controller.dart';
import '../features/player/presentation/player_controller.dart';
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

class _HotReloadSnackBarCleaner extends ConsumerStatefulWidget {
  const _HotReloadSnackBarCleaner({required this.child});

  final Widget child;

  @override
  ConsumerState<_HotReloadSnackBarCleaner> createState() =>
      _HotReloadSnackBarCleanerState();
}

class _HotReloadSnackBarCleanerState
    extends ConsumerState<_HotReloadSnackBarCleaner> {
  static const _macOsMenuChannel = MethodChannel('bangumi_player/macos_menu');
  Timer? _maintenanceTimer;
  AppLifecycleListener? _lifecycleListener;

  @override
  void initState() {
    super.initState();
    final isTest = Platform.environment.containsKey('FLUTTER_TEST');
    if (!isTest) {
      // 退出应用（⌘Q / 关闭主窗口）前立即刷盘当前播放进度与待写日志，确保正常关闭零秒误差
      _lifecycleListener = AppLifecycleListener(
        onExitRequested: _handleExitRequested,
      );
    }
    if (!kIsWeb && Platform.isMacOS && !isTest) {
      _macOsMenuChannel.setMethodCallHandler((call) async {
        if (call.method == 'openSettings') {
          appRouter.go('/settings');
        }
      });
    }
    if (!isTest) {
      // 启动 5 秒后在后台空闲期自动清理过期弹幕缓存、重放离线点格子队列并回收 SQLite 空闲页
      _maintenanceTimer = Timer(const Duration(seconds: 5), () {
        if (!mounted) return;
        unawaited(ref.read(danmakuRepositoryProvider).runCacheMaintenance());
        unawaited(
          ref
              .read(bangumiRepositoryProvider)
              .replaySyncQueue()
              .then((replayed) {
                if (!mounted || replayed <= 0) return;
                ref.invalidate(
                  collectionsProvider(BangumiCollectionType.doing),
                );
                if (ref.read(libraryControllerProvider.exists)) {
                  unawaited(
                    ref
                        .read(libraryControllerProvider.notifier)
                        .reload()
                        .catchError((_) {}),
                  );
                }
              })
              .catchError((_) {}),
        );
      });
    }
  }

  Future<AppExitResponse> _handleExitRequested() async {
    try {
      await Future.wait<void>([
        if (ref.read(playerControllerProvider.exists))
          ref
              .read(playerControllerProvider.notifier)
              .saveCurrentPlaybackPosition()
              .catchError((_) {}),
        AppLogger.flush().catchError((_) {}),
      ]).timeout(const Duration(milliseconds: 1500));
    } catch (_) {}
    return AppExitResponse.exit;
  }

  @override
  void dispose() {
    _lifecycleListener?.dispose();
    _lifecycleListener = null;
    _maintenanceTimer?.cancel();
    _maintenanceTimer = null;
    if (!kIsWeb &&
        Platform.isMacOS &&
        !Platform.environment.containsKey('FLUTTER_TEST')) {
      _macOsMenuChannel.setMethodCallHandler(null);
    }
    super.dispose();
  }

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
