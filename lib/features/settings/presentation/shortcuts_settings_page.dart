import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/bangumi_theme.dart';
import '../../../app/bangumi_toast.dart';
import '../domain/app_shortcuts.dart';
import 'settings_controller.dart';

/// 设置二级页：完整展示软件所有键盘快捷键与鼠标手势，并支持任意组合键实时录制修改。
class ShortcutsSettingsPage extends ConsumerWidget {
  const ShortcutsSettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final config = ref.watch(appShortcutsProvider);
    final notifier = ref.read(appShortcutsProvider.notifier);

    return Scaffold(
      appBar: AppBar(
        title: const Text('快捷键一览与自定义'),
        actions: [
          if (config.hasAnyCustomization)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: TextButton.icon(
                onPressed: () async {
                  await notifier.resetAll();
                  if (context.mounted) {
                    BangumiToast.show(
                      context,
                      '已将全部快捷键恢复为默认值',
                      type: BangumiToastType.success,
                    );
                  }
                },
                icon: const Icon(Icons.restart_alt_rounded, size: 18),
                label: const Text('全部恢复默认'),
              ),
            ),
        ],
      ),
      body: const ShortcutsSettingsBody(),
    );
  }
}

/// 可嵌入设置页「快捷键」Tab 或独立二级页的快捷键配置主体。
class ShortcutsSettingsBody extends ConsumerWidget {
  const ShortcutsSettingsBody({
    super.key,
    this.showInlineResetAll = false,
  });

  /// 嵌入 Tab 页（无独立 AppBar）时，在顶部横幅右侧提供「全部恢复默认」按钮。
  final bool showInlineResetAll;

  static const _mouseGestures = [
    ('单击视频画面', '播放 / 暂停（静止 1.5 秒自动隐藏控制浮层）'),
    ('双击视频画面', '进入 / 退出全屏播放'),
    ('视频画面滚动滚轮', '上下调节音量（右侧贴边竖条实时指示）'),
    ('长按右键（默认 →）', '临时高倍速快进，松手即刻恢复原速'),
    ('拖入视频文件', '在任意页面直接打开并立即播放'),
    ('拖入番剧文件夹', '自动切换至「本地」媒体库并静默扫描刮削'),
    ('播放页拖入 .xml / .json', '叠加挂载本地弹幕文件'),
    ('播放页拖入 .ass / .srt', '即时加载外挂字幕文件'),
  ];

  Future<void> _openRecorder(
    BuildContext context,
    WidgetRef ref,
    AppShortcutAction action,
  ) async {
    final config = ref.read(appShortcutsProvider);
    final result = await showDialog<_RecorderOutcome>(
      context: context,
      builder: (_) => _ShortcutRecorderDialog(
        action: action,
        config: config,
      ),
    );
    if (result == null || !context.mounted) return;
    final notifier = ref.read(appShortcutsProvider.notifier);
    if (result.resetToDefault) {
      await notifier.resetAction(action);
      if (context.mounted) {
        BangumiToast.show(
          context,
          '已将「${action.label}」恢复默认快捷键',
          type: BangumiToastType.info,
        );
      }
      return;
    }
    final binding = result.binding;
    if (binding == null) return;
    await notifier.setBinding(action, binding);
    if (context.mounted) {
      BangumiToast.show(
        context,
        '已将「${action.label}」设为 ${binding.formatDisplayLabel()}',
        type: BangumiToastType.success,
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final config = ref.watch(appShortcutsProvider);
    final notifier = ref.read(appShortcutsProvider.notifier);

    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            color: BangumiTheme.sakuraSoft,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: BangumiTheme.sakuraBorder),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              children: [
                const Icon(
                  Icons.keyboard_alt_outlined,
                  size: 20,
                  color: BangumiTheme.primaryPink,
                ),
                const SizedBox(width: 10),
                const Expanded(
                  child: Text(
                    '点击任意快捷键右侧的键帽即可直接按下录制单键或组合键（支持 ⌘ / Ctrl / Shift / Alt 组合）；保存后即时生效，无需重启。',
                    style: TextStyle(
                      fontSize: 12.8,
                      height: 1.45,
                      color: BangumiTheme.onSakuraDark,
                    ),
                  ),
                ),
                if (showInlineResetAll && config.hasAnyCustomization) ...[
                  const SizedBox(width: 10),
                  TextButton.icon(
                    onPressed: () async {
                      await notifier.resetAll();
                      if (context.mounted) {
                        BangumiToast.show(
                          context,
                          '已将全部快捷键恢复为默认值',
                          type: BangumiToastType.success,
                        );
                      }
                    },
                    icon: const Icon(Icons.restart_alt_rounded, size: 17),
                    label: const Text('全部恢复默认'),
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        for (final group in AppShortcutGroup.values) ...[
          _ShortcutGroupCard(
            group: group,
            config: config,
            onEdit: (action) => _openRecorder(context, ref, action),
            onReset: (action) async {
              await notifier.resetAction(action);
              if (context.mounted) {
                BangumiToast.show(
                  context,
                  '已将「${action.label}」恢复默认快捷键',
                  type: BangumiToastType.info,
                );
              }
            },
          ),
          const SizedBox(height: 16),
        ],
        Card(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.mouse_outlined, size: 20),
                    const SizedBox(width: 10),
                    Text(
                      '鼠标与拖放快捷操作',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                for (var i = 0; i < _mouseGestures.length; i++) ...[
                  if (i > 0) const Divider(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          _mouseGestures[i].$2,
                          style: const TextStyle(fontSize: 13.5),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: BangumiTheme.mutedCardBg,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: BangumiTheme.divider),
                        ),
                        child: Text(
                          _mouseGestures[i].$1,
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF4A383C),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _ShortcutGroupCard extends StatelessWidget {
  const _ShortcutGroupCard({
    required this.group,
    required this.config,
    required this.onEdit,
    required this.onReset,
  });

  final AppShortcutGroup group;
  final AppShortcutsConfig config;
  final ValueChanged<AppShortcutAction> onEdit;
  final ValueChanged<AppShortcutAction> onReset;

  IconData get _icon => switch (group) {
        AppShortcutGroup.global => Icons.explore_outlined,
        AppShortcutGroup.screenshot => Icons.photo_camera_outlined,
        AppShortcutGroup.playback => Icons.play_circle_outline_rounded,
      };

  @override
  Widget build(BuildContext context) {
    final actions = AppShortcutAction.values
        .where((a) => a.group == group)
        .toList();

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(_icon, size: 20),
                const SizedBox(width: 10),
                Text(
                  group.label,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ],
            ),
            const SizedBox(height: 14),
            for (var i = 0; i < actions.length; i++) ...[
              if (i > 0) const Divider(height: 20),
              _ShortcutRow(
                action: actions[i],
                binding: config.bindingOf(actions[i]),
                modified: config.isModified(actions[i]),
                onEdit: () => onEdit(actions[i]),
                onReset: () => onReset(actions[i]),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ShortcutRow extends StatelessWidget {
  const _ShortcutRow({
    required this.action,
    required this.binding,
    required this.modified,
    required this.onEdit,
    required this.onReset,
  });

  final AppShortcutAction action;
  final ShortcutBinding binding;
  final bool modified;
  final VoidCallback onEdit;
  final VoidCallback onReset;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(
                    action.label,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (modified) ...[
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 1.5,
                      ),
                      decoration: BoxDecoration(
                        color: BangumiTheme.sakuraSoft,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: BangumiTheme.sakuraBorder),
                      ),
                      child: const Text(
                        '已自定义',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: BangumiTheme.primaryPink,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 3),
              Text(
                action.description,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
        const SizedBox(width: 14),
        if (modified)
          IconButton(
            tooltip: '恢复默认快捷键',
            visualDensity: VisualDensity.compact,
            onPressed: onReset,
            icon: const Icon(Icons.restart_alt_rounded, size: 18),
          ),
        Tooltip(
          message: '点击修改「${action.label}」快捷键',
          child: Material(
            color: modified ? BangumiTheme.sakuraSoft : const Color(0xFFFAF5F6),
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
              side: BorderSide(
                color: modified
                    ? BangumiTheme.sakuraBorder
                    : BangumiTheme.divider,
              ),
            ),
            child: InkWell(
              key: Key('shortcut_edit_${action.id}'),
              onTap: onEdit,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ShortcutKeycaps(binding: binding),
                    const SizedBox(width: 6),
                    Icon(
                      Icons.edit_outlined,
                      size: 14,
                      color: modified
                          ? BangumiTheme.primaryPink
                          : const Color(0xFF8A7579),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// 将组合键渲染为一组桌面端视觉键帽胶囊（供设置页与录制弹窗复用）。
class ShortcutKeycaps extends StatelessWidget {
  const ShortcutKeycaps({
    super.key,
    required this.binding,
    this.compact = false,
  });

  final ShortcutBinding binding;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final caps = binding.formatKeyCaps();
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < caps.length; i++) ...[
          if (i > 0)
            Padding(
              padding: EdgeInsets.symmetric(horizontal: compact ? 2 : 3),
              child: Text(
                '+',
                style: TextStyle(
                  fontSize: compact ? 10.5 : 11.5,
                  color: const Color(0xFF9C8489),
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          DecoratedBox(
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: const Color(0xFFDCC9CD)),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x14241B1D),
                  offset: Offset(0, 1),
                  blurRadius: 0,
                ),
              ],
            ),
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: compact ? 6 : 7.5,
                vertical: compact ? 2 : 3,
              ),
              child: Text(
                caps[i],
                style: TextStyle(
                  fontSize: compact ? 11 : 12,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF2E2225),
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _RecorderOutcome {
  const _RecorderOutcome({this.binding, this.resetToDefault = false});
  final ShortcutBinding? binding;
  final bool resetToDefault;
}

class _ShortcutRecorderDialog extends StatefulWidget {
  const _ShortcutRecorderDialog({
    required this.action,
    required this.config,
  });

  final AppShortcutAction action;
  final AppShortcutsConfig config;

  @override
  State<_ShortcutRecorderDialog> createState() =>
      _ShortcutRecorderDialogState();
}

class _ShortcutRecorderDialogState extends State<_ShortcutRecorderDialog> {
  final _focusNode = FocusNode(debugLabel: 'ShortcutRecorder');
  ShortcutBinding? _captured;

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.handled;
    final key = event.logicalKey;
    if (ShortcutBinding.isModifierKey(key)) {
      return KeyEventResult.handled;
    }
    final hw = HardwareKeyboard.instance;
    final candidate = ShortcutBinding.fromKey(
      key,
      control: hw.isControlPressed,
      shift: hw.isShiftPressed,
      alt: hw.isAltPressed,
      meta: hw.isMetaPressed,
    );
    setState(() => _captured = candidate);
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final current = widget.config.bindingOf(widget.action);
    final preview = _captured;
    final conflict = preview == null
        ? null
        : widget.config.findConflict(widget.action, preview);

    return AlertDialog(
      title: Text('修改「${widget.action.label}」快捷键'),
      content: Focus(
        focusNode: _focusNode,
        autofocus: true,
        onKeyEvent: _handleKeyEvent,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 380, maxWidth: 440),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '直接按下你想设定的单键或组合键（例如 ⌘ + Shift + S、Ctrl + Alt + P、F12）。',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 16),
              DecoratedBox(
                decoration: BoxDecoration(
                  color: preview != null
                      ? BangumiTheme.sakuraSoft
                      : const Color(0xFFFAF5F6),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: conflict != null
                        ? Colors.red.shade400
                        : (preview != null
                            ? BangumiTheme.primaryPink
                            : BangumiTheme.sakuraBorder),
                    width: 1.4,
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 22,
                  ),
                  child: Center(
                    child: preview != null
                        ? Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              ShortcutKeycaps(binding: preview),
                              const SizedBox(height: 8),
                              Text(
                                preview.formatDisplayLabel(),
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: BangumiTheme.onSakuraDark,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          )
                        : const Text(
                            '正在等待按键输入…',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: BangumiTheme.primaryPink,
                            ),
                          ),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Text(
                    '当前快捷键：',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  ShortcutKeycaps(binding: current, compact: true),
                ],
              ),
              if (conflict != null) ...[
                const SizedBox(height: 10),
                Text(
                  '按键冲突：该组合键已分配给「${conflict.label}」，请更换其他按键',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: Colors.red.shade700,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(
            const _RecorderOutcome(resetToDefault: true),
          ),
          child: const Text('恢复默认'),
        ),
        OutlinedButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: preview == null || conflict != null
              ? null
              : () => Navigator.of(context).pop(
                    _RecorderOutcome(binding: preview),
                  ),
          child: const Text('保存'),
        ),
      ],
    );
  }
}
