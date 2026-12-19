import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'danmaku_controller.dart';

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
            ],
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
  });

  final String label;
  final String valueLabel;
  final double value;
  final double min;
  final double max;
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
