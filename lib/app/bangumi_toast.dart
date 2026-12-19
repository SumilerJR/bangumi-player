import 'dart:async';
import 'dart:ui';

import 'package:material_ui/material_ui.dart';

import 'bangumi_theme.dart';

/// 全局顶部轻提示语义类型（统一采用 Bangumi 樱花粉半透明毛玻璃基调）。
enum BangumiToastType {
  info,
  success,
  warning,
  error,
}

/// Bangumi 樱花粉半透明顶部浮动 Toast 管理器（替代底部 Material SnackBar）。
abstract final class BangumiToast {
  static OverlayEntry? _activeEntry;

  /// 在窗口顶部居中弹出半透明樱花粉毛玻璃提示条，支持可选操作按钮与悬停暂停倒计时。
  static void show(
    BuildContext context,
    String message, {
    BangumiToastType type = BangumiToastType.info,
    Duration? duration,
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    dismiss();
    // 同时清理可能残留的旧版底部 SnackBar。
    ScaffoldMessenger.maybeOf(context)?.clearSnackBars();

    final overlay = Overlay.maybeOf(context, rootOverlay: true) ??
        Overlay.maybeOf(context);
    if (overlay == null) return;

    final effectiveDuration = duration ??
        (actionLabel != null
            ? const Duration(seconds: 3)
            : const Duration(milliseconds: 2400));

    late final OverlayEntry entry;
    entry = OverlayEntry(
      builder: (overlayContext) => _BangumiToastOverlay(
        message: message,
        type: type,
        duration: effectiveDuration,
        actionLabel: actionLabel,
        onAction: onAction,
        onRequestRemove: () {
          if (entry.mounted) {
            entry.remove();
          }
          if (identical(_activeEntry, entry)) {
            _activeEntry = null;
          }
        },
        onHostDisposed: () {
          if (identical(_activeEntry, entry)) {
            _activeEntry = null;
          }
        },
      ),
    );

    _activeEntry = entry;
    overlay.insert(entry);
  }

  /// 立即移除当前正在显示的顶部 Toast。
  static void dismiss() {
    final current = _activeEntry;
    _activeEntry = null;
    if (current != null && current.mounted) {
      current.remove();
    }
  }
}

class _BangumiToastOverlay extends StatefulWidget {
  const _BangumiToastOverlay({
    required this.message,
    required this.type,
    required this.duration,
    required this.onRequestRemove,
    required this.onHostDisposed,
    this.actionLabel,
    this.onAction,
  });

  final String message;
  final BangumiToastType type;
  final Duration duration;
  final String? actionLabel;
  final VoidCallback? onAction;
  final VoidCallback onRequestRemove;
  final VoidCallback onHostDisposed;

  @override
  State<_BangumiToastOverlay> createState() => _BangumiToastOverlayState();
}

class _BangumiToastOverlayState extends State<_BangumiToastOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 240),
    reverseDuration: const Duration(milliseconds: 180),
  );

  late final Animation<double> _fade = CurvedAnimation(
    parent: _controller,
    curve: Curves.easeOutCubic,
    reverseCurve: Curves.easeInCubic,
  );

  late final Animation<Offset> _slide = Tween<Offset>(
    begin: const Offset(0, -0.45),
    end: Offset.zero,
  ).animate(
    CurvedAnimation(
      parent: _controller,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    ),
  );

  late final Animation<double> _scale = Tween<double>(
    begin: 0.96,
    end: 1.0,
  ).animate(
    CurvedAnimation(
      parent: _controller,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    ),
  );

  Timer? _dismissTimer;
  bool _isClosing = false;

  @override
  void initState() {
    super.initState();
    _controller.forward();
    _scheduleDismiss(widget.duration);
  }

  void _scheduleDismiss(Duration delay) {
    _dismissTimer?.cancel();
    _dismissTimer = Timer(delay, _animateOutAndRemove);
  }

  Future<void> _animateOutAndRemove() async {
    if (_isClosing || !mounted) return;
    _isClosing = true;
    _dismissTimer?.cancel();
    _dismissTimer = null;
    try {
      await _controller.reverse();
    } catch (_) {}
    if (mounted) {
      widget.onRequestRemove();
    }
  }

  @override
  void dispose() {
    _dismissTimer?.cancel();
    _dismissTimer = null;
    _controller.dispose();
    widget.onHostDisposed();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final topInset = MediaQuery.paddingOf(context).top;
    final palette = _ToastPalette.of(widget.type);

    return Positioned(
      top: topInset + 16,
      left: 24,
      right: 24,
      child: Align(
        alignment: Alignment.topCenter,
        heightFactor: 1.0,
        child: FadeTransition(
          opacity: _fade,
          child: SlideTransition(
            position: _slide,
            child: ScaleTransition(
              scale: _scale,
              child: MouseRegion(
                onEnter: (_) => _dismissTimer?.cancel(),
                onExit: (_) {
                  if (!_isClosing) {
                    _scheduleDismiss(const Duration(milliseconds: 1200));
                  }
                },
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    minWidth: 220,
                    maxWidth: 580,
                  ),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(16),
                      boxShadow: const [
                        BoxShadow(
                          color: Color(0x2AE0707D),
                          blurRadius: 22,
                          offset: Offset(0, 8),
                        ),
                        BoxShadow(
                          color: Color(0x123A151C),
                          blurRadius: 6,
                          offset: Offset(0, 2),
                        ),
                      ],
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(16),
                      child: BackdropFilter(
                        filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
                        child: Material(
                          type: MaterialType.transparency,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                                colors: [
                                  palette.bgStart,
                                  palette.bgEnd,
                                ],
                              ),
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color: palette.borderColor,
                                width: 1.15,
                              ),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 10,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  DecoratedBox(
                                    decoration: BoxDecoration(
                                      color: palette.iconBadgeBg,
                                      borderRadius: BorderRadius.circular(9),
                                    ),
                                    child: Padding(
                                      padding: const EdgeInsets.all(5.5),
                                      child: Icon(
                                        palette.icon,
                                        size: 16.5,
                                        color: palette.iconColor,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Flexible(
                                    child: Text(
                                      widget.message,
                                      style: TextStyle(
                                        fontSize: 13,
                                        height: 1.38,
                                        fontWeight: FontWeight.w600,
                                        color: palette.textColor,
                                      ),
                                    ),
                                  ),
                                  if (widget.actionLabel != null &&
                                      widget.onAction != null) ...[
                                    const SizedBox(width: 12),
                                    Material(
                                      color: BangumiTheme.primaryPink,
                                      borderRadius: BorderRadius.circular(999),
                                      clipBehavior: Clip.antiAlias,
                                      child: InkWell(
                                        onTap: () {
                                          final cb = widget.onAction;
                                          widget.onRequestRemove();
                                          cb?.call();
                                        },
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 11,
                                            vertical: 5,
                                          ),
                                          child: Text(
                                            widget.actionLabel!,
                                            style: const TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w700,
                                              color: Colors.white,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                  const SizedBox(width: 6),
                                  InkResponse(
                                    radius: 14,
                                    onTap: _animateOutAndRemove,
                                    child: Padding(
                                      padding: const EdgeInsets.all(3),
                                      child: Icon(
                                        Icons.close_rounded,
                                        size: 15,
                                        color: palette.textColor.withValues(
                                          alpha: 0.58,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ToastPalette {
  const _ToastPalette({
    required this.bgStart,
    required this.bgEnd,
    required this.borderColor,
    required this.iconBadgeBg,
    required this.iconColor,
    required this.textColor,
    required this.icon,
  });

  final Color bgStart;
  final Color bgEnd;
  final Color borderColor;
  final Color iconBadgeBg;
  final Color iconColor;
  final Color textColor;
  final IconData icon;

  static _ToastPalette of(BangumiToastType type) => switch (type) {
        BangumiToastType.success => const _ToastPalette(
            bgStart: Color(0xE0FDEEEF),
            bgEnd: Color(0xD6FADCE2),
            borderColor: Color(0xCCF09199),
            iconBadgeBg: Color(0x2ED96472),
            iconColor: BangumiTheme.primaryPink,
            textColor: BangumiTheme.onSakuraDark,
            icon: Icons.check_circle_rounded,
          ),
        BangumiToastType.warning => const _ToastPalette(
            bgStart: Color(0xE3FDE9EC),
            bgEnd: Color(0xDCFAD3DA),
            borderColor: Color(0xD6E47986),
            iconBadgeBg: Color(0x33D96472),
            iconColor: BangumiTheme.primaryPink,
            textColor: BangumiTheme.onSakuraDark,
            icon: Icons.info_outline_rounded,
          ),
        BangumiToastType.error => const _ToastPalette(
            bgStart: Color(0xE6FDE4E8),
            bgEnd: Color(0xDEFAC8D0),
            borderColor: Color(0xDDD96472),
            iconBadgeBg: Color(0x30C23B4E),
            iconColor: Color(0xFFC23B4E),
            textColor: Color(0xFF4F121B),
            icon: Icons.error_outline_rounded,
          ),
        BangumiToastType.info => const _ToastPalette(
            bgStart: Color(0xDFFDEEEF),
            bgEnd: Color(0xD4FAD9DF),
            borderColor: Color(0xCCF09199),
            iconBadgeBg: Color(0x2CF09199),
            iconColor: BangumiTheme.primaryPink,
            textColor: BangumiTheme.onSakuraDark,
            icon: Icons.notifications_none_rounded,
          ),
      };
}
