import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'bangumi_theme.dart';

/// Bangumi 樱花粉桌面端统一弹出菜单项：
/// 继承自 [CheckedPopupMenuItem]，兼容无障碍语义与组件测试断言，
/// 采用内缩圆角胶囊、浅粉激活底色、柔粉悬停高亮与右侧精致勾选图标。
class BangumiPopupItem<T> extends CheckedPopupMenuItem<T> {
  const BangumiPopupItem({
    super.key,
    required T super.value,
    required this.label,
    super.checked = false,
    super.enabled = true,
    this.leadingIcon,
    this.leadingColor,
    this.trailingText,
    this.dark = false,
  }) : super(
          height: 36,
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
          child: const SizedBox.shrink(),
        );

  final String label;
  final IconData? leadingIcon;
  final Color? leadingColor;
  final String? trailingText;

  /// 是否用于播放器暗场浮层（深暖炭黑半透明背景 + 樱花粉高亮）。
  final bool dark;

  @override
  PopupMenuItemState<T, BangumiPopupItem<T>> createState() =>
      _BangumiPopupItemState<T>();
}

class _BangumiPopupItemState<T>
    extends PopupMenuItemState<T, BangumiPopupItem<T>> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final checked = widget.checked;
    final dark = widget.dark;

    final Color pillBg;
    if (checked) {
      pillBg = dark ? const Color(0x38F09199) : BangumiTheme.sakuraSoft;
    } else if (_hovered && widget.enabled) {
      pillBg = dark ? const Color(0x22F09199) : const Color(0xFFFCEEEF);
    } else {
      pillBg = Colors.transparent;
    }

    final Color borderColor = checked
        ? (dark ? const Color(0x66F09199) : BangumiTheme.sakuraBorder)
        : Colors.transparent;

    final Color textColor;
    if (!widget.enabled) {
      textColor = dark ? Colors.white38 : const Color(0xFFB3A2A5);
    } else if (checked) {
      textColor = dark ? BangumiTheme.stageSoftPink : BangumiTheme.onSakuraDark;
    } else if (_hovered) {
      textColor = dark ? Colors.white : BangumiTheme.onSakuraDark;
    } else {
      textColor = dark ? const Color(0xFFF3ECEE) : const Color(0xFF2E2225);
    }

    final Color effectiveIconColor = widget.leadingColor ??
        ((checked || (_hovered && widget.enabled))
            ? (dark ? BangumiTheme.stageAccentPink : BangumiTheme.primaryPink)
            : (dark ? Colors.white70 : const Color(0xFF8B7378)));

    final Color checkColor =
        dark ? BangumiTheme.stageAccentPink : BangumiTheme.primaryPink;

    return MergeSemantics(
      child: Semantics(
        enabled: widget.enabled,
        checked: checked,
        button: true,
        child: MouseRegion(
          cursor: widget.enabled
              ? SystemMouseCursors.click
              : SystemMouseCursors.basic,
          onEnter: (_) {
            if (!_hovered) setState(() => _hovered = true);
          },
          onHover: (_) {
            if (!_hovered) setState(() => _hovered = true);
          },
          onExit: (_) {
            if (_hovered) setState(() => _hovered = false);
          },
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.enabled ? handleTap : null,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
              // 桌面端菜单悬停必须即时响应（0ms 无延迟切换），
              // 避免 AnimatedContainer 与 Colors.transparent(0x00000000) 插值产生灰黑残影与拖尾。
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: pillBg,
                  borderRadius: BorderRadius.circular(9),
                  border: Border.all(color: borderColor, width: 1.0),
                ),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    minHeight: 34,
                    minWidth: 136,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 11,
                      vertical: 6.5,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (widget.leadingIcon != null) ...[
                          Icon(
                            widget.leadingIcon,
                            size: 15.5,
                            color: effectiveIconColor,
                          ),
                          const SizedBox(width: 8),
                        ],
                        Flexible(
                          child: Text(
                            widget.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              height: 1.25,
                              fontWeight: checked
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                              color: textColor,
                            ),
                          ),
                        ),
                        if (widget.trailingText != null) ...[
                          const SizedBox(width: 10),
                          Text(
                            widget.trailingText!,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w500,
                              color: checked
                                  ? textColor.withValues(alpha: 0.82)
                                  : (dark
                                      ? Colors.white54
                                      : const Color(0xFF8C787C)),
                            ),
                          ),
                        ],
                        const SizedBox(width: 12),
                        SizedBox(
                          width: 16,
                          child: checked
                              ? Icon(
                                  Icons.check_rounded,
                                  size: 16,
                                  color: checkColor,
                                )
                              : null,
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
    );
  }
}

/// 播放器暗场舞台专用的深炭黑樱花粉描边弹出菜单外观参数。
abstract final class BangumiPopupStyle {
  static const Color darkColor = Color(0xF21E171A);

  static ShapeBorder darkShape() => RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: Color(0x52F09199), width: 1.1),
      );
}

/// 统一的悬浮浮窗状态徽标胶囊（如 `4K`、`原画`、`含 4K · 字幕`、`1.0x`、`2 轨`）。
class BangumiPopoverBadge extends StatelessWidget {
  const BangumiPopoverBadge({
    super.key,
    required this.label,
    this.highlighted = false,
    this.dark = true,
  });

  final String label;
  final bool highlighted;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    final bg = highlighted
        ? (dark ? const Color(0x36F09199) : BangumiTheme.sakuraSoft)
        : (dark
            ? Colors.white.withValues(alpha: 0.08)
            : BangumiTheme.mutedCardBg);
    final border = highlighted
        ? (dark ? const Color(0x6EF09199) : BangumiTheme.sakuraBorder)
        : (dark ? Colors.white.withValues(alpha: 0.12) : BangumiTheme.divider);
    final textColor = highlighted
        ? (dark ? BangumiTheme.stageSoftPink : BangumiTheme.onSakuraDark)
        : (dark ? Colors.white60 : const Color(0xFF6E5B5F));

    return DecoratedBox(
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: border, width: 0.9),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 7.5, vertical: 2.5),
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: textColor,
            fontSize: 10.5,
            fontWeight: FontWeight.w600,
            height: 1.15,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ),
    );
  }
}

/// 统一的桌面端悬浮浮窗内容骨架：
/// 顶部单行标题栏（可选图标 + 左主标题 + 右状态胶囊 / 操作区）+ 极细分隔线 + 可滚动内容区，
/// 保证播放器底部与侧栏所有浮窗视觉节奏、字号层级与留白完全一致。
class BangumiPopoverPanel extends StatelessWidget {
  const BangumiPopoverPanel({
    super.key,
    required this.title,
    required this.child,
    this.leadingIcon,
    this.leadingIconColor,
    this.badgeText,
    this.badgeHighlighted = false,
    this.trailing,
    this.dark = true,
    this.contentPadding = const EdgeInsets.symmetric(vertical: 6),
    this.scrollable = true,
  });

  final String title;
  final Widget child;
  final IconData? leadingIcon;
  final Color? leadingIconColor;
  final String? badgeText;
  final bool badgeHighlighted;
  final Widget? trailing;
  final bool dark;
  final EdgeInsetsGeometry contentPadding;
  final bool scrollable;

  @override
  Widget build(BuildContext context) {
    final primaryText = dark ? Colors.white : const Color(0xFF241B1D);
    final secondaryText = dark ? Colors.white60 : const Color(0xFF6E5B5F);
    final accent =
        dark ? BangumiTheme.stageAccentPink : BangumiTheme.primaryPink;
    final dividerColor =
        dark ? Colors.white.withValues(alpha: 0.10) : BangumiTheme.divider;

    final body = scrollable
        ? Flexible(
            child: SingleChildScrollView(
              padding: contentPadding,
              child: child,
            ),
          )
        : Padding(padding: contentPadding, child: child);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 9),
          child: Row(
            children: [
              if (leadingIcon != null) ...[
                Icon(
                  leadingIcon,
                  size: 15.5,
                  color: leadingIconColor ??
                      (badgeHighlighted ? accent : secondaryText),
                ),
                const SizedBox(width: 6.5),
              ],
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: primaryText,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    height: 1.2,
                  ),
                ),
              ),
              if (badgeText != null) ...[
                const SizedBox(width: 8),
                BangumiPopoverBadge(
                  label: badgeText!,
                  highlighted: badgeHighlighted,
                  dark: dark,
                ),
              ],
              if (trailing != null) ...[
                const SizedBox(width: 6),
                trailing!,
              ],
            ],
          ),
        ),
        Divider(height: 1, thickness: 1, color: dividerColor),
        body,
      ],
    );
  }
}

/// 统一的樱花粉工具栏下拉触发器胶囊按钮。
class BangumiDropdownPill extends StatelessWidget {
  const BangumiDropdownPill({
    super.key,
    required this.label,
    this.icon,
    this.iconColor,
    this.highlighted = false,
  });

  final String label;
  final IconData? icon;
  final Color? iconColor;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: highlighted ? BangumiTheme.sakuraSoft : BangumiTheme.cardBg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: highlighted ? BangumiTheme.sakuraBorder : BangumiTheme.divider,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(
                icon,
                size: 16,
                color: iconColor ??
                    (highlighted
                        ? BangumiTheme.primaryPink
                        : const Color(0xFF756165)),
              ),
              const SizedBox(width: 5),
            ],
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12.8,
                  fontWeight: highlighted ? FontWeight.w700 : FontWeight.w600,
                  color: highlighted
                      ? BangumiTheme.onSakuraDark
                      : const Color(0xFF332629),
                ),
              ),
            ),
            const SizedBox(width: 2),
            Icon(
              Icons.keyboard_arrow_down_rounded,
              size: 16,
              color: highlighted
                  ? BangumiTheme.primaryPink
                  : const Color(0xFF8A7579),
            ),
          ],
        ),
      ),
    );
  }
}

/// 常驻型浮层内的可选行组件：视觉与 [BangumiPopupItem] 完全一致（0ms 即时悬停响应 + 樱花粉胶囊勾选），
/// 但点击后**不会**自动 `Navigator.pop` 关闭浮层，适合画质超分、补帧、倍速、字幕等连续切换对比场景。
class BangumiSelectableRow extends StatefulWidget {
  const BangumiSelectableRow({
    super.key,
    required this.label,
    required this.onTap,
    this.checked = false,
    this.showCheckSlot = true,
    this.enabled = true,
    this.leadingIcon,
    this.leadingColor,
    this.trailingText,
    this.dark = true,
  });

  final String label;
  final VoidCallback onTap;
  final bool checked;

  /// 是否在右侧为勾选对号保留 26px 占位槽位；纯动作菜单项（如一键截图）设为 `false` 以消除右侧空白。
  final bool showCheckSlot;
  final bool enabled;
  final IconData? leadingIcon;
  final Color? leadingColor;
  final String? trailingText;
  final bool dark;

  @override
  State<BangumiSelectableRow> createState() => _BangumiSelectableRowState();
}

class _BangumiSelectableRowState extends State<BangumiSelectableRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final checked = widget.checked;
    final dark = widget.dark;

    final Color pillBg;
    if (checked) {
      pillBg = dark ? const Color(0x38F09199) : BangumiTheme.sakuraSoft;
    } else if (_hovered && widget.enabled) {
      pillBg = dark ? const Color(0x22F09199) : const Color(0xFFFCEEEF);
    } else {
      pillBg = Colors.transparent;
    }

    final Color borderColor = checked
        ? (dark ? const Color(0x66F09199) : BangumiTheme.sakuraBorder)
        : Colors.transparent;

    final Color textColor;
    if (!widget.enabled) {
      textColor = dark ? Colors.white38 : const Color(0xFFB3A2A5);
    } else if (checked) {
      textColor =
          dark ? BangumiTheme.stageSoftPink : BangumiTheme.onSakuraDark;
    } else if (_hovered) {
      textColor = dark ? Colors.white : BangumiTheme.onSakuraDark;
    } else {
      textColor = dark ? const Color(0xFFF3ECEE) : const Color(0xFF2E2225);
    }

    final Color effectiveIconColor = widget.leadingColor ??
        ((checked || (_hovered && widget.enabled))
            ? (dark ? BangumiTheme.stageAccentPink : BangumiTheme.primaryPink)
            : (dark ? Colors.white70 : const Color(0xFF8B7378)));

    final Color checkColor =
        dark ? BangumiTheme.stageAccentPink : BangumiTheme.primaryPink;

    return MergeSemantics(
      child: Semantics(
        enabled: widget.enabled,
        checked: checked,
        button: true,
        child: MouseRegion(
          cursor: widget.enabled
              ? SystemMouseCursors.click
              : SystemMouseCursors.basic,
          onEnter: (_) {
            if (!_hovered) setState(() => _hovered = true);
          },
          onHover: (_) {
            if (!_hovered) setState(() => _hovered = true);
          },
          onExit: (_) {
            if (_hovered) setState(() => _hovered = false);
          },
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.enabled ? widget.onTap : null,
            child: Padding(
              padding:
                  const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: pillBg,
                  borderRadius: BorderRadius.circular(9),
                  border: Border.all(color: borderColor, width: 1.0),
                ),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    minHeight: 34,
                    minWidth: 132,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 11,
                      vertical: 6.5,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (widget.leadingIcon != null) ...[
                          Icon(
                            widget.leadingIcon,
                            size: 15.5,
                            color: effectiveIconColor,
                          ),
                          const SizedBox(width: 8),
                        ],
                        Expanded(
                          child: Text(
                            widget.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              height: 1.25,
                              fontWeight: checked
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                              color: textColor,
                            ),
                          ),
                        ),
                        if (widget.trailingText != null) ...[
                          const SizedBox(width: 8),
                          Text(
                            widget.trailingText!,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w500,
                              color: checked
                                  ? textColor.withValues(alpha: 0.82)
                                  : (dark
                                      ? Colors.white54
                                      : const Color(0xFF8C787C)),
                            ),
                          ),
                        ],
                        if (widget.showCheckSlot || checked) ...[
                          const SizedBox(width: 10),
                          SizedBox(
                            width: 16,
                            child: checked
                                ? Icon(
                                    Icons.check_rounded,
                                    size: 16,
                                    color: checkColor,
                                  )
                                : null,
                          ),
                        ],
                      ],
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

/// 弹出锚定在触发按钮上方（空间不足时自动翻转至下方）的常驻交互浮层：
/// 在浮层内部点击切换选项、拖动滑块均不会自动收起；点击浮层外任意空白区域或按 `Esc` 才收起。
Future<void> showBangumiAnchoredPopover({
  required BuildContext anchorContext,
  required WidgetBuilder builder,
  double maxWidth = 320,
  double verticalGap = 10,
  bool dark = true,
}) {
  final navigator = Navigator.of(anchorContext);
  final overlayBox =
      navigator.overlay?.context.findRenderObject() as RenderBox?;
  final buttonBox = anchorContext.findRenderObject() as RenderBox?;

  Rect anchorRect = Rect.zero;
  if (buttonBox != null && buttonBox.hasSize) {
    final topLeft = buttonBox.localToGlobal(Offset.zero, ancestor: overlayBox);
    anchorRect = topLeft & buttonBox.size;
  }

  return navigator.push<void>(
    _BangumiAnchoredPopoverRoute(
      anchorRect: anchorRect,
      maxWidth: maxWidth,
      verticalGap: verticalGap,
      dark: dark,
      builder: builder,
    ),
  );
}

class _BangumiAnchoredPopoverRoute extends PopupRoute<void> {
  _BangumiAnchoredPopoverRoute({
    required this.anchorRect,
    required this.maxWidth,
    required this.verticalGap,
    required this.dark,
    required this.builder,
  });

  final Rect anchorRect;
  final double maxWidth;
  final double verticalGap;
  final bool dark;
  final WidgetBuilder builder;

  @override
  Color? get barrierColor => Colors.transparent;

  @override
  bool get barrierDismissible => true;

  @override
  String? get barrierLabel => '关闭浮层';

  @override
  Duration get transitionDuration => const Duration(milliseconds: 140);

  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 110);

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    final curved = CurvedAnimation(
      parent: animation,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );

    final bgColor = dark ? BangumiPopupStyle.darkColor : const Color(0xFFFFFCFD);
    final shape = dark
        ? BangumiPopupStyle.darkShape()
        : RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: const BorderSide(
              color: BangumiTheme.sakuraBorder,
              width: 1.15,
            ),
          );

    return CustomSingleChildLayout(
      delegate: _AnchoredPopoverLayoutDelegate(
        anchorRect: anchorRect,
        maxWidth: maxWidth,
        verticalGap: verticalGap,
      ),
      child: FadeTransition(
        opacity: curved,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.96, end: 1.0).animate(curved),
          alignment: Alignment.bottomCenter,
          child: Material(
            color: bgColor,
            elevation: 12,
            shadowColor: dark
                ? const Color(0x66000000)
                : const Color(0x2AE0707D),
            surfaceTintColor: Colors.transparent,
            shape: shape,
            clipBehavior: Clip.antiAlias,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: maxWidth),
              child: builder(context),
            ),
          ),
        ),
      ),
    );
  }
}

class _AnchoredPopoverLayoutDelegate extends SingleChildLayoutDelegate {
  const _AnchoredPopoverLayoutDelegate({
    required this.anchorRect,
    required this.maxWidth,
    required this.verticalGap,
  });

  final Rect anchorRect;
  final double maxWidth;
  final double verticalGap;

  static const double _edgeMargin = 12.0;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    final allowedWidth =
        math.min(maxWidth, math.max(120.0, constraints.maxWidth - 24.0));
    final allowedHeight = math.max(120.0, constraints.maxHeight - 24.0);
    return BoxConstraints(
      maxWidth: allowedWidth,
      maxHeight: allowedHeight,
    );
  }

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    if (anchorRect == Rect.zero) {
      return Offset(
        (size.width - childSize.width) / 2,
        (size.height - childSize.height) / 2,
      );
    }

    final maxLeft = math.max(_edgeMargin, size.width - childSize.width - _edgeMargin);
    final dx =
        (anchorRect.center.dx - childSize.width / 2).clamp(_edgeMargin, maxLeft);

    final preferAbove = anchorRect.center.dy >= size.height * 0.45;
    final aboveTop = anchorRect.top - verticalGap - childSize.height;
    final belowTop = anchorRect.bottom + verticalGap;
    final maxTop =
        math.max(_edgeMargin, size.height - childSize.height - _edgeMargin);

    double dy;
    if (preferAbove && aboveTop >= _edgeMargin) {
      dy = aboveTop;
    } else if (!preferAbove && belowTop + childSize.height <= size.height - _edgeMargin) {
      dy = belowTop;
    } else if (aboveTop >= _edgeMargin) {
      dy = aboveTop;
    } else {
      dy = belowTop.clamp(_edgeMargin, maxTop);
    }

    return Offset(dx, dy);
  }

  @override
  bool shouldRelayout(covariant _AnchoredPopoverLayoutDelegate oldDelegate) {
    return anchorRect != oldDelegate.anchorRect ||
        maxWidth != oldDelegate.maxWidth ||
        verticalGap != oldDelegate.verticalGap;
  }
}
