import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:window_manager/window_manager.dart';

import '../constants/app_constants.dart';

/// 桌面端窗口位置与尺寸快照数据模型。
class DesktopWindowBounds {
  const DesktopWindowBounds({
    required this.x,
    required this.y,
    required this.width,
    required this.height,
  });

  static const double minWidth = 900.0;
  static const double minHeight = 580.0;
  static const double defaultWidth = 1280.0;
  static const double defaultHeight = 760.0;
  static const double _maxCoordinateAbs = 32000.0;

  final double x;
  final double y;
  final double width;
  final double height;

  factory DesktopWindowBounds.fromRect(Rect rect) {
    return DesktopWindowBounds(
      x: rect.left,
      y: rect.top,
      width: rect.width,
      height: rect.height,
    );
  }

  Rect toRect() => Rect.fromLTWH(x, y, width, height);

  Map<String, dynamic> toJson() => <String, dynamic>{
        'x': x.roundToDouble(),
        'y': y.roundToDouble(),
        'width': width.roundToDouble(),
        'height': height.roundToDouble(),
      };

  static DesktopWindowBounds? tryParseJson(String raw) {
    if (raw.trim().isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      final x = (decoded['x'] as num?)?.toDouble();
      final y = (decoded['y'] as num?)?.toDouble();
      final width = (decoded['width'] as num?)?.toDouble();
      final height = (decoded['height'] as num?)?.toDouble();
      if (x == null || y == null || width == null || height == null) {
        return null;
      }
      return DesktopWindowBounds(
        x: x,
        y: y,
        width: width,
        height: height,
      ).validated();
    } catch (_) {
      return null;
    }
  }

  /// 校验坐标合法性并钳制最小窗口尺寸（900×580）。
  /// 若传入 [screenBounds]（当前连接的物理显示器逻辑区域列表），还会校验窗口是否至少有
  /// 120×80 像素落在可见屏幕内，防止拔掉外接显示器后窗口丢失在屏幕外。
  DesktopWindowBounds? validated({List<Rect>? screenBounds}) {
    if (!x.isFinite || !y.isFinite || !width.isFinite || !height.isFinite) {
      return null;
    }
    if (width <= 100 || height <= 100) return null;
    if (x.abs() > _maxCoordinateAbs || y.abs() > _maxCoordinateAbs) {
      return null;
    }
    if (y < -80) {
      return null;
    }

    final clampedWidth = math.max(width, minWidth);
    final clampedHeight = math.max(height, minHeight);
    final candidate = Rect.fromLTWH(x, y, clampedWidth, clampedHeight);

    if (screenBounds != null && screenBounds.isNotEmpty) {
      final visible = screenBounds.any((screen) {
        final overlap = screen.intersect(candidate);
        return overlap.width >= 120 && overlap.height >= 80;
      });
      if (!visible) return null;
    }

    return DesktopWindowBounds(
      x: x,
      y: y,
      width: clampedWidth,
      height: clampedHeight,
    );
  }
}

/// 桌面窗口初始化（macOS 沉浸式隐藏标题栏、最小尺寸保护）与防抖位置尺寸持久化。
class DesktopWindowPersistence {
  DesktopWindowPersistence({
    Future<Directory> Function()? supportDirProvider,
    this.debounceDuration = const Duration(milliseconds: 500),
  }) : _supportDirProvider =
            supportDirProvider ?? getApplicationSupportDirectory;

  static final DesktopWindowPersistence instance = DesktopWindowPersistence();

  final Future<Directory> Function() _supportDirProvider;
  final Duration debounceDuration;

  Timer? _debounceTimer;
  ListenerId? _listenerId;
  Window? _attachedWindow;

  Future<File> _boundsFile() async {
    final dir = await _supportDirProvider();
    if (!dir.existsSync()) {
      await dir.create(recursive: true);
    }
    return File(p.join(dir.path, 'window_bounds.json'));
  }

  Future<DesktopWindowBounds?> load({List<Rect>? screenBounds}) async {
    try {
      final file = await _boundsFile();
      if (!file.existsSync()) return null;
      final raw = await file.readAsString();
      final parsed = DesktopWindowBounds.tryParseJson(raw);
      return parsed?.validated(screenBounds: screenBounds);
    } catch (_) {
      return null;
    }
  }

  Future<void> save(DesktopWindowBounds bounds) async {
    final valid = bounds.validated();
    if (valid == null) return;
    try {
      final file = await _boundsFile();
      await file.writeAsString(jsonEncode(valid.toJson()), flush: true);
    } catch (_) {}
  }

  List<Rect> _resolveLogicalDisplayBounds() {
    try {
      final displays = WidgetsBinding.instance.platformDispatcher.displays;
      if (displays.isEmpty) return const [];
      // 当多显示器排列坐标未知时仅做总尺寸参考，不误判合法副屏负坐标；
      // 若单显示器则校验窗口落在合理逻辑视野内。
      if (displays.length == 1) {
        final d = displays.first;
        final dpr = d.devicePixelRatio > 0 ? d.devicePixelRatio : 1.0;
        final logicalW = d.size.width / dpr;
        final logicalH = d.size.height / dpr;
        if (logicalW > 0 && logicalH > 0) {
          return [Rect.fromLTWH(0, 0, logicalW, logicalH)];
        }
      }
    } catch (_) {}
    return const [];
  }

  /// 初始化桌面主窗口：设置最小尺寸、macOS 沉浸式隐藏标题栏、恢复历史尺寸坐标并挂载防抖记忆监听。
  Future<void> configureAndAttach(Window window) async {
    detach();
    _attachedWindow = window;

    window.title = AppConstants.appName;
    window.minimumSize = const Size(
      DesktopWindowBounds.minWidth,
      DesktopWindowBounds.minHeight,
    ).toNative();

    if (!kIsWeb && Platform.isMacOS) {
      window.titleBarStyle = TitleBarStyle.hidden;
      window.isWindowControlButtonsVisible = true;
    }

    final saved = await load(screenBounds: _resolveLogicalDisplayBounds());
    if (saved != null) {
      window.bounds = saved.toRect().toNative();
    } else {
      window.setSize(
        const Size(
          DesktopWindowBounds.defaultWidth,
          DesktopWindowBounds.defaultHeight,
        ).toNative(),
        false,
      );
      window.center();
    }

    window.show();
    window.focus();

    _listenerId = window.addListener((event) {
      if (event is WindowResizedEvent || event is WindowMovedEvent) {
        _scheduleSave(window);
      }
    });
  }

  void _scheduleSave(Window window) {
    _debounceTimer?.cancel();
    _debounceTimer = Timer(debounceDuration, () {
      try {
        if (window.isFullScreen || window.isMinimized) return;
        final rect = window.bounds.toRect();
        final snapshot = DesktopWindowBounds.fromRect(rect).validated();
        if (snapshot != null) {
          unawaited(save(snapshot));
        }
      } catch (_) {}
    });
  }

  void detach() {
    _debounceTimer?.cancel();
    _debounceTimer = null;
    final id = _listenerId;
    if (id != null) {
      try {
        _attachedWindow?.removeListener(id);
      } catch (_) {}
      _listenerId = null;
    }
    _attachedWindow = null;
  }
}
