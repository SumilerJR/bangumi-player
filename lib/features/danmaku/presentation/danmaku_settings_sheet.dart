import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/bangumi_theme.dart';
import 'danmaku_controller.dart';
import 'danmaku_filter_dialog.dart';

const List<(int, String)> _danmakuFontWeightPresets = [
  (3, '常规'),
  (4, '中等'),
  (5, '半粗'),
  (6, '粗体'),
];

String _formatStrokeWidth(double width) =>
    width < 0.05 ? '无' : '${width.toStringAsFixed(1)}px';

class DanmakuSettingsSheet extends ConsumerWidget {
  const DanmakuSettingsSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(danmakuControllerProvider);
    final notifier = ref.read(danmakuControllerProvider.notifier);
    final cfg = state.config;

    final offset = cfg.timeOffsetSeconds;
    final offsetLabel = offset.abs() < 0.05
        ? '0.0 s（同步）'
        : offset > 0
        ? '+${offset.toStringAsFixed(1)} s（延后）'
        : '${offset.toStringAsFixed(1)} s（提前）';

    void adjustOffset(double delta) {
      final next = ((offset + delta) * 2).round() / 2.0;
      notifier.updateConfig(
        cfg.copyWith(timeOffsetSeconds: next.clamp(-180.0, 180.0)),
      );
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                '弹幕显示设置（已加载 ${state.comments.length} 条）',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const Spacer(),
              if (state.dandanEpisodeId != null && state.dandanEpisodeId! > 0)
                TextButton.icon(
                  onPressed: state.isLoading ? null : notifier.refreshComments,
                  icon: const Icon(Icons.refresh_rounded, size: 18),
                  label: const Text('强制刷新弹幕池'),
                ),
            ],
          ),
          const SizedBox(height: 8),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('显示弹幕'),
            subtitle: state.episodeTitle != null
                ? Text(
                    '当前弹幕：${state.animeTitle ?? ''} ${state.episodeTitle!}'.trim(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  )
                : const Text('可将本地 .xml / .json 弹幕文件直接拖入播放窗口加载'),
            value: cfg.enabled,
            onChanged: (v) => notifier.updateConfig(cfg.copyWith(enabled: v)),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              children: [
                const SizedBox(width: 150, child: Text('时间轴偏移')),
                Expanded(
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      OutlinedButton(
                        onPressed: () => adjustOffset(-5.0),
                        child: const Text('-5s'),
                      ),
                      OutlinedButton(
                        onPressed: () => adjustOffset(-0.5),
                        child: const Text('-0.5s'),
                      ),
                      TextButton(
                        onPressed: offset == 0.0
                            ? null
                            : () => notifier.updateConfig(
                                  cfg.copyWith(timeOffsetSeconds: 0.0),
                                ),
                        child: Text(offsetLabel),
                      ),
                      OutlinedButton(
                        onPressed: () => adjustOffset(0.5),
                        child: const Text('+0.5s'),
                      ),
                      OutlinedButton(
                        onPressed: () => adjustOffset(5.0),
                        child: const Text('+5s'),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          _SliderRow(
            label: '不透明度',
            valueLabel: '${(cfg.opacity * 100).round()}%',
            value: cfg.opacity,
            min: 0.1,
            max: 1.0,
            onChanged: (v) => notifier.updateConfig(cfg.copyWith(opacity: v)),
          ),
          _SliderRow(
            label: '字体大小',
            valueLabel: '${cfg.fontSize.round()} px',
            value: cfg.fontSize,
            min: 12,
            max: 36,
            onChanged: (v) => notifier.updateConfig(cfg.copyWith(fontSize: v)),
          ),
          _SliderRow(
            label: '描边粗细',
            valueLabel: _formatStrokeWidth(cfg.strokeWidth),
            value: cfg.strokeWidth,
            min: 0.0,
            max: 4.0,
            divisions: 8,
            onChanged: (v) => notifier.updateConfig(
              cfg.copyWith(strokeWidth: (v * 2).round() / 2.0),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              children: [
                const SizedBox(width: 150, child: Text('字体粗细')),
                Expanded(
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      for (final (weight, label) in _danmakuFontWeightPresets)
                        ChoiceChip(
                          label: Text(label),
                          selected: cfg.fontWeight == weight,
                          onSelected: (_) => notifier.updateConfig(
                            cfg.copyWith(fontWeight: weight),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          _SliderRow(
            label: '滚动时长（越小越快）',
            valueLabel: '${cfg.durationSeconds.toStringAsFixed(1)} s',
            value: cfg.durationSeconds,
            min: 4,
            max: 16,
            onChanged: (v) =>
                notifier.updateConfig(cfg.copyWith(durationSeconds: v)),
          ),
          _SliderRow(
            label: '显示区域（防遮挡字幕）',
            valueLabel: '${(cfg.area * 100).round()}%',
            value: cfg.area,
            min: 0.25,
            max: 1.0,
            onChanged: (v) => notifier.updateConfig(cfg.copyWith(area: v)),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [
              FilterChip(
                label: const Text('屏蔽顶部'),
                selected: cfg.hideTop,
                onSelected: (v) =>
                    notifier.updateConfig(cfg.copyWith(hideTop: v)),
              ),
              FilterChip(
                label: const Text('屏蔽底部'),
                selected: cfg.hideBottom,
                onSelected: (v) =>
                    notifier.updateConfig(cfg.copyWith(hideBottom: v)),
              ),
              FilterChip(
                label: const Text('屏蔽滚动'),
                selected: cfg.hideScroll,
                onSelected: (v) =>
                    notifier.updateConfig(cfg.copyWith(hideScroll: v)),
              ),
              FilterChip(
                label: const Text('屏蔽彩色'),
                selected: cfg.hideColor,
                onSelected: (_) => notifier.toggleHideColor(),
              ),
              FilterChip(
                label: const Text('繁体转简体'),
                selected: cfg.convertToSimplified,
                onSelected: (_) => notifier.toggleConvertToSimplified(),
              ),
            ],
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: () => showDialog<void>(
              context: context,
              builder: (_) => const DanmakuFilterDialog(),
            ),
            icon: const Icon(Icons.filter_alt_outlined, size: 18),
            label: Text(
              cfg.activeBlockRuleCount > 0
                  ? '屏蔽词 / 正则过滤（已启用 ${cfg.activeBlockRuleCount} 条）'
                  : '管理关键词 / 正则屏蔽规则',
            ),
          ),
        ],
      ),
    );
  }
}

class _SliderRow extends StatelessWidget {
  const _SliderRow({
    required this.label,
    required this.valueLabel,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
    this.divisions,
  });

  final String label;
  final String valueLabel;
  final double value;
  final double min;
  final double max;
  final int? divisions;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SizedBox(width: 150, child: Text(label)),
        Expanded(
          child: Slider(
            value: value.clamp(min, max),
            min: min,
            max: max,
            divisions: divisions,
            onChanged: onChanged,
          ),
        ),
        SizedBox(
          width: 56,
          child: Text(valueLabel, textAlign: TextAlign.end),
        ),
      ],
    );
  }
}

/// 锚定在播放器弹幕按钮或侧栏设置按钮附近的常驻型弹幕设置浮层：
/// 所有开关、屏蔽标签、滑块与时间偏移点击后均实时更新弹幕画布且保持浮层开启，点击外部空白处才收起。
class DanmakuSettingsPopover extends ConsumerWidget {
  const DanmakuSettingsPopover({
    super.key,
    this.dark = true,
  });

  final bool dark;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(danmakuControllerProvider);
    final notifier = ref.read(danmakuControllerProvider.notifier);
    final cfg = state.config;

    final primaryText = dark ? Colors.white : const Color(0xFF241B1D);
    final secondaryText = dark ? Colors.white70 : const Color(0xFF6E5B5F);
    final accent = dark ? BangumiTheme.stageAccentPink : BangumiTheme.primaryPink;
    final borderColor =
        dark ? Colors.white.withValues(alpha: 0.12) : BangumiTheme.divider;

    final offset = cfg.timeOffsetSeconds;
    final offsetLabel = offset.abs() < 0.05
        ? '0.0s'
        : offset > 0
            ? '+${offset.toStringAsFixed(1)}s'
            : '${offset.toStringAsFixed(1)}s';

    void adjustOffset(double delta) {
      final next = ((offset + delta) * 2).round() / 2.0;
      notifier.updateConfig(
        cfg.copyWith(timeOffsetSeconds: next.clamp(-180.0, 180.0)),
      );
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                cfg.enabled
                    ? Icons.subtitles_rounded
                    : Icons.subtitles_off_outlined,
                size: 17,
                color: cfg.enabled ? accent : secondaryText,
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  state.blockedCommentCount > 0
                      ? '弹幕设置（${state.comments.length} 条 · 已过滤 ${state.blockedCommentCount}）'
                      : '弹幕设置（${state.comments.length} 条）',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: primaryText,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (state.dandanEpisodeId != null && state.dandanEpisodeId! > 0)
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: '强制刷新弹幕池',
                  onPressed: state.isLoading ? null : notifier.refreshComments,
                  icon: Icon(
                    Icons.refresh_rounded,
                    size: 17,
                    color: secondaryText,
                  ),
                ),
              Transform.scale(
                scale: 0.82,
                child: Switch(
                  value: cfg.enabled,
                  activeThumbColor: Colors.white,
                  activeTrackColor: accent,
                  onChanged: (v) =>
                      notifier.updateConfig(cfg.copyWith(enabled: v)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              _PopoverToggleChip(
                label: '屏蔽滚动',
                selected: cfg.hideScroll,
                dark: dark,
                onTap: () => notifier.updateConfig(
                  cfg.copyWith(hideScroll: !cfg.hideScroll),
                ),
              ),
              _PopoverToggleChip(
                label: '屏蔽顶部',
                selected: cfg.hideTop,
                dark: dark,
                onTap: () => notifier.updateConfig(
                  cfg.copyWith(hideTop: !cfg.hideTop),
                ),
              ),
              _PopoverToggleChip(
                label: '屏蔽底部',
                selected: cfg.hideBottom,
                dark: dark,
                onTap: () => notifier.updateConfig(
                  cfg.copyWith(hideBottom: !cfg.hideBottom),
                ),
              ),
              _PopoverToggleChip(
                label: '屏蔽彩色',
                selected: cfg.hideColor,
                dark: dark,
                onTap: notifier.toggleHideColor,
              ),
              _PopoverToggleChip(
                label: '来源着色',
                selected: cfg.colorBySource,
                dark: dark,
                onTap: notifier.toggleColorBySource,
              ),
              _PopoverToggleChip(
                label: '繁转简',
                selected: cfg.convertToSimplified,
                dark: dark,
                onTap: notifier.toggleConvertToSimplified,
              ),
            ],
          ),
          const SizedBox(height: 8),
          MouseRegion(
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                showDialog<void>(
                  context: context,
                  builder: (_) => const DanmakuFilterDialog(),
                );
              },
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: cfg.activeBlockRuleCount > 0
                      ? (dark ? const Color(0x2EF09199) : BangumiTheme.sakuraSoft)
                      : (dark
                          ? Colors.white.withValues(alpha: 0.06)
                          : BangumiTheme.mutedCardBg),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: cfg.activeBlockRuleCount > 0
                        ? (dark
                            ? const Color(0x66F09199)
                            : BangumiTheme.sakuraBorder)
                        : borderColor,
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 7,
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.filter_alt_outlined,
                        size: 15,
                        color: cfg.activeBlockRuleCount > 0
                            ? accent
                            : secondaryText,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          cfg.activeBlockRuleCount > 0
                              ? '屏蔽词 / 正则规则（${cfg.activeBlockRuleCount} 条生效）'
                              : '关键词 / 正则剧透屏蔽',
                          style: TextStyle(
                            color: primaryText,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      Text(
                        '管理',
                        style: TextStyle(
                          color: accent,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Icon(
                        Icons.chevron_right_rounded,
                        size: 16,
                        color: accent,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Divider(height: 1, color: borderColor),
          const SizedBox(height: 6),
          _PopoverSliderRow(
            label: '不透明度',
            valueLabel: '${(cfg.opacity * 100).round()}%',
            value: cfg.opacity,
            min: 0.1,
            max: 1.0,
            dark: dark,
            onChanged: (v) => notifier.updateConfig(cfg.copyWith(opacity: v)),
          ),
          _PopoverSliderRow(
            label: '字体大小',
            valueLabel: '${cfg.fontSize.round()}px',
            value: cfg.fontSize,
            min: 12,
            max: 36,
            dark: dark,
            onChanged: (v) => notifier.updateConfig(cfg.copyWith(fontSize: v)),
          ),
          _PopoverSliderRow(
            label: '描边粗细',
            valueLabel: _formatStrokeWidth(cfg.strokeWidth),
            value: cfg.strokeWidth,
            min: 0.0,
            max: 4.0,
            divisions: 8,
            dark: dark,
            onChanged: (v) => notifier.updateConfig(
              cfg.copyWith(strokeWidth: (v * 2).round() / 2.0),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              children: [
                SizedBox(
                  width: 60,
                  child: Text(
                    '字体粗细',
                    style: TextStyle(
                      color: secondaryText,
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final (weight, label) in _danmakuFontWeightPresets)
                        _PopoverToggleChip(
                          label: label,
                          selected: cfg.fontWeight == weight,
                          dark: dark,
                          onTap: () => notifier.updateConfig(
                            cfg.copyWith(fontWeight: weight),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          _PopoverSliderRow(
            label: '滚动时长',
            valueLabel: '${cfg.durationSeconds.toStringAsFixed(1)}s',
            value: cfg.durationSeconds,
            min: 4,
            max: 16,
            dark: dark,
            onChanged: (v) =>
                notifier.updateConfig(cfg.copyWith(durationSeconds: v)),
          ),
          _PopoverSliderRow(
            label: '显示区域',
            valueLabel: '${(cfg.area * 100).round()}%',
            value: cfg.area,
            min: 0.25,
            max: 1.0,
            dark: dark,
            onChanged: (v) => notifier.updateConfig(cfg.copyWith(area: v)),
          ),
          const SizedBox(height: 4),
          Divider(height: 1, color: borderColor),
          const SizedBox(height: 10),
          SizedBox(
            width: 368,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 6,
              runSpacing: 6,
              children: [
                Text(
                  '时间偏移',
                  style: TextStyle(
                    color: secondaryText,
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _PopoverStepButton(
                      label: '-5s',
                      dark: dark,
                      onTap: () => adjustOffset(-5.0),
                    ),
                    const SizedBox(width: 4),
                    _PopoverStepButton(
                      label: '-0.5s',
                      dark: dark,
                      onTap: () => adjustOffset(-0.5),
                    ),
                    const SizedBox(width: 4),
                    GestureDetector(
                      onTap: offset.abs() < 0.05
                          ? null
                          : () => notifier.updateConfig(
                                cfg.copyWith(timeOffsetSeconds: 0.0),
                              ),
                      child: MouseRegion(
                        cursor: offset.abs() < 0.05
                            ? SystemMouseCursors.basic
                            : SystemMouseCursors.click,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(minWidth: 42),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 2),
                            child: Text(
                              offsetLabel,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: offset.abs() < 0.05
                                    ? secondaryText
                                    : accent,
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    _PopoverStepButton(
                      label: '+0.5s',
                      dark: dark,
                      onTap: () => adjustOffset(0.5),
                    ),
                    const SizedBox(width: 4),
                    _PopoverStepButton(
                      label: '+5s',
                      dark: dark,
                      onTap: () => adjustOffset(5.0),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PopoverToggleChip extends StatelessWidget {
  const _PopoverToggleChip({
    required this.label,
    required this.selected,
    required this.dark,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final bool dark;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final bg = selected
        ? (dark ? const Color(0x38F09199) : BangumiTheme.sakuraSoft)
        : (dark ? Colors.white.withValues(alpha: 0.07) : BangumiTheme.mutedCardBg);
    final border = selected
        ? (dark ? const Color(0x73F09199) : BangumiTheme.sakuraBorder)
        : (dark ? Colors.white12 : BangumiTheme.divider);
    final text = selected
        ? (dark ? BangumiTheme.stageSoftPink : BangumiTheme.onSakuraDark)
        : (dark ? Colors.white70 : const Color(0xFF554448));

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: border),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            child: Text(
              label,
              style: TextStyle(
                color: text,
                fontSize: 11.5,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PopoverSliderRow extends StatelessWidget {
  const _PopoverSliderRow({
    required this.label,
    required this.valueLabel,
    required this.value,
    required this.min,
    required this.max,
    required this.dark,
    required this.onChanged,
    this.divisions,
  });

  final String label;
  final String valueLabel;
  final double value;
  final double min;
  final double max;
  final bool dark;
  final int? divisions;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final labelColor = dark ? Colors.white70 : const Color(0xFF554448);
    final valColor = dark ? Colors.white : const Color(0xFF241B1D);
    final accent = dark ? BangumiTheme.stageAccentPink : BangumiTheme.primaryPink;

    return SizedBox(
      height: 30,
      child: Row(
        children: [
          SizedBox(
            width: 62,
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: labelColor, fontSize: 12),
            ),
          ),
          Expanded(
            child: SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: 3,
                activeTrackColor: accent,
                inactiveTrackColor:
                    dark ? Colors.white24 : BangumiTheme.divider,
                thumbColor: dark ? Colors.white : accent,
                thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5.5),
                overlayShape: const RoundSliderOverlayShape(overlayRadius: 11),
              ),
              child: Slider(
                value: value.clamp(min, max),
                min: min,
                max: max,
                divisions: divisions,
                onChanged: onChanged,
              ),
            ),
          ),
          SizedBox(
            width: 50,
            child: Text(
              valueLabel,
              maxLines: 1,
              textAlign: TextAlign.end,
              style: TextStyle(
                color: valColor,
                fontSize: 11.5,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PopoverStepButton extends StatelessWidget {
  const _PopoverStepButton({
    required this.label,
    required this.dark,
    required this.onTap,
  });

  final String label;
  final bool dark;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: dark
                ? Colors.white.withValues(alpha: 0.08)
                : BangumiTheme.cardBg,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(
              color: dark ? Colors.white24 : BangumiTheme.divider,
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3.5),
            child: Text(
              label,
              style: TextStyle(
                color: dark ? Colors.white : const Color(0xFF332629),
                fontSize: 11.5,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
