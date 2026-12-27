import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// 快捷键所属分组。
enum AppShortcutGroup {
  global('全局导航'),
  screenshot('视频截图'),
  playback('播放控制');

  const AppShortcutGroup(this.label);
  final String label;
}

/// 应用内全部可展示与可自定义的快捷键动作。
enum AppShortcutAction {
  openGlobalSearch(
    id: 'open_global_search',
    group: AppShortcutGroup.global,
    label: '全局番剧搜索',
    description: '在非全屏界面快速跳转到全局搜索页',
  ),
  screenshotClean(
    id: 'screenshot_clean',
    group: AppShortcutGroup.screenshot,
    label: '纯净截图（无弹幕）',
    description: '截取当前画面，保留 Anime4K 超分与 ASS 字幕，不含弹幕与控条',
  ),
  screenshotWithDanmaku(
    id: 'screenshot_with_danmaku',
    group: AppShortcutGroup.screenshot,
    label: '完整截图（含弹幕）',
    description: '截取当前画面，完整保留 Anime4K 超分、ASS 字幕与弹幕层',
  ),
  togglePlayPause(
    id: 'toggle_play_pause',
    group: AppShortcutGroup.playback,
    label: '播放 / 暂停',
    description: '切换当前视频播放与暂停状态',
  ),
  seekBackward(
    id: 'seek_backward',
    group: AppShortcutGroup.playback,
    label: '小跳快退',
    description: '视频播放进度向后小跳（默认 5 秒，可在设置中修改时长）',
  ),
  seekForward(
    id: 'seek_forward',
    group: AppShortcutGroup.playback,
    label: '小跳快进 / 长按临时倍速',
    description: '短按向前小跳（默认 5 秒），长按临时高倍速快进并在松手后恢复原速',
  ),
  seekLargeBackward(
    id: 'seek_large_backward',
    group: AppShortcutGroup.playback,
    label: '大跳快退',
    description: '视频播放进度向后大跳（默认 85 秒，可在设置中修改时长）',
  ),
  seekLargeForward(
    id: 'seek_large_forward',
    group: AppShortcutGroup.playback,
    label: '大跳快进（跳 OP）',
    description: '视频播放进度向前大跳（默认 85 秒，适合跳过片头 OP，可在设置中修改时长）',
  ),
  volumeUp(
    id: 'volume_up',
    group: AppShortcutGroup.playback,
    label: '音量增大',
    description: '播放器音量增加 5%',
  ),
  volumeDown(
    id: 'volume_down',
    group: AppShortcutGroup.playback,
    label: '音量减小',
    description: '播放器音量降低 5%',
  ),
  toggleFullscreen(
    id: 'toggle_fullscreen',
    group: AppShortcutGroup.playback,
    label: '切换全屏',
    description: '进入或退出播放器全屏模式',
  ),
  exitFullscreen(
    id: 'exit_fullscreen',
    group: AppShortcutGroup.playback,
    label: '退出全屏',
    description: '退出当前播放器全屏模式',
  );

  const AppShortcutAction({
    required this.id,
    required this.group,
    required this.label,
    required this.description,
  });

  final String id;
  final AppShortcutGroup group;
  final String label;
  final String description;

  static AppShortcutAction? fromId(String? id) {
    if (id == null) return null;
    for (final action in values) {
      if (action.id == id) return action;
    }
    return null;
  }
}

/// 单个键盘快捷键绑定（支持单键或任意 Ctrl / Alt / Shift / Cmd 组合键）。
class ShortcutBinding {
  const ShortcutBinding({
    required this.keyId,
    this.control = false,
    this.shift = false,
    this.alt = false,
    this.meta = false,
  });

  factory ShortcutBinding.fromKey(
    LogicalKeyboardKey key, {
    bool control = false,
    bool shift = false,
    bool alt = false,
    bool meta = false,
  }) {
    return ShortcutBinding(
      keyId: key.keyId,
      control: control,
      shift: shift,
      alt: alt,
      meta: meta,
    );
  }

  final int keyId;
  final bool control;
  final bool shift;
  final bool alt;
  final bool meta;

  LogicalKeyboardKey get trigger =>
      LogicalKeyboardKey.findKeyByKeyId(keyId) ?? LogicalKeyboardKey(keyId);

  bool get hasPrimaryModifier => control || alt || meta;
  bool get hasAnyModifier => control || shift || alt || meta;

  SingleActivator toActivator() => SingleActivator(
        trigger,
        control: control,
        shift: shift,
        alt: alt,
        meta: meta,
      );

  /// 过滤单纯按下的修饰键（需搭配实际触发键才构成有效快捷键）。
  static bool isModifierKey(LogicalKeyboardKey key) {
    return key == LogicalKeyboardKey.shift ||
        key == LogicalKeyboardKey.shiftLeft ||
        key == LogicalKeyboardKey.shiftRight ||
        key == LogicalKeyboardKey.control ||
        key == LogicalKeyboardKey.controlLeft ||
        key == LogicalKeyboardKey.controlRight ||
        key == LogicalKeyboardKey.alt ||
        key == LogicalKeyboardKey.altLeft ||
        key == LogicalKeyboardKey.altRight ||
        key == LogicalKeyboardKey.meta ||
        key == LogicalKeyboardKey.metaLeft ||
        key == LogicalKeyboardKey.metaRight ||
        key == LogicalKeyboardKey.capsLock ||
        key == LogicalKeyboardKey.fn ||
        key == LogicalKeyboardKey.numLock;
  }

  /// 将按键组合拆分为适合桌面端键帽展示的标签数组（如 `['⌘', '⇧', 'S']` 或 `['Ctrl', 'Shift', 'S']`）。
  List<String> formatKeyCaps({bool? isMacOSOverride}) {
    final isMac = isMacOSOverride ?? (!kIsWeb && Platform.isMacOS);
    final caps = <String>[];
    if (isMac) {
      if (control) caps.add('⌃');
      if (alt) caps.add('⌥');
      if (shift) caps.add('⇧');
      if (meta) caps.add('⌘');
    } else {
      if (control) caps.add('Ctrl');
      if (alt) caps.add('Alt');
      if (shift) caps.add('Shift');
      if (meta) caps.add('Win');
    }
    caps.add(_formatTriggerKeyLabel(trigger));
    return caps;
  }

  /// 生成适合 Tooltip / 菜单尾标展示的文本（如 `Shift + S`、`⌘ + K`、`S`）。
  String formatDisplayLabel({bool? isMacOSOverride}) {
    final isMac = isMacOSOverride ?? (!kIsWeb && Platform.isMacOS);
    final parts = <String>[];
    if (isMac) {
      if (control) parts.add('Ctrl');
      if (alt) parts.add('Opt');
      if (shift) parts.add('Shift');
      if (meta) parts.add('⌘');
    } else {
      if (control) parts.add('Ctrl');
      if (alt) parts.add('Alt');
      if (shift) parts.add('Shift');
      if (meta) parts.add('Win');
    }
    parts.add(_formatTriggerKeyLabel(trigger));
    return parts.join(' + ');
  }

  static String _formatTriggerKeyLabel(LogicalKeyboardKey key) {
    if (key == LogicalKeyboardKey.space) return 'Space';
    if (key == LogicalKeyboardKey.arrowLeft) return '←';
    if (key == LogicalKeyboardKey.arrowRight) return '→';
    if (key == LogicalKeyboardKey.arrowUp) return '↑';
    if (key == LogicalKeyboardKey.arrowDown) return '↓';
    if (key == LogicalKeyboardKey.escape) return 'Esc';
    if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter) {
      return 'Enter';
    }
    if (key == LogicalKeyboardKey.tab) return 'Tab';
    if (key == LogicalKeyboardKey.backspace) return 'Backspace';
    if (key == LogicalKeyboardKey.delete) return 'Del';
    if (key == LogicalKeyboardKey.home) return 'Home';
    if (key == LogicalKeyboardKey.end) return 'End';
    if (key == LogicalKeyboardKey.pageUp) return 'PgUp';
    if (key == LogicalKeyboardKey.pageDown) return 'PgDn';

    final raw = key.keyLabel.trim();
    if (raw.isNotEmpty) {
      return raw.length == 1 ? raw.toUpperCase() : raw;
    }
    final debug = key.debugName ?? '';
    if (debug.startsWith('Key ')) return debug.substring(4);
    if (debug.startsWith('Digit ')) return debug.substring(6);
    return debug.isNotEmpty ? debug : 'Key#${key.keyId}';
  }

  Map<String, Object?> toJson() => {
        'keyId': keyId,
        'control': control,
        'shift': shift,
        'alt': alt,
        'meta': meta,
      };

  static ShortcutBinding? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final keyId = (raw['keyId'] as num?)?.toInt();
    if (keyId == null || keyId <= 0) return null;
    return ShortcutBinding(
      keyId: keyId,
      control: raw['control'] == true,
      shift: raw['shift'] == true,
      alt: raw['alt'] == true,
      meta: raw['meta'] == true,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ShortcutBinding &&
          other.keyId == keyId &&
          other.control == control &&
          other.shift == shift &&
          other.alt == alt &&
          other.meta == meta;

  @override
  int get hashCode => Object.hash(keyId, control, shift, alt, meta);
}

/// 全部应用快捷键配置集合（带平台感知默认值、冲突检测与 JSON 持久化）。
class AppShortcutsConfig {
  AppShortcutsConfig({
    required Map<AppShortcutAction, ShortcutBinding> bindings,
  }) : bindings = Map<AppShortcutAction, ShortcutBinding>.unmodifiable(bindings);

  factory AppShortcutsConfig.defaults({bool? isMacOSOverride}) {
    final isMac = isMacOSOverride ?? (!kIsWeb && Platform.isMacOS);
    return AppShortcutsConfig(
      bindings: {
        AppShortcutAction.openGlobalSearch: ShortcutBinding.fromKey(
          LogicalKeyboardKey.keyK,
          meta: isMac,
          control: !isMac,
        ),
        AppShortcutAction.screenshotClean: ShortcutBinding.fromKey(
          LogicalKeyboardKey.keyS,
        ),
        AppShortcutAction.screenshotWithDanmaku: ShortcutBinding.fromKey(
          LogicalKeyboardKey.keyS,
          shift: true,
        ),
        AppShortcutAction.togglePlayPause: ShortcutBinding.fromKey(
          LogicalKeyboardKey.space,
        ),
        AppShortcutAction.seekBackward: ShortcutBinding.fromKey(
          LogicalKeyboardKey.arrowLeft,
        ),
        AppShortcutAction.seekForward: ShortcutBinding.fromKey(
          LogicalKeyboardKey.arrowRight,
        ),
        AppShortcutAction.seekLargeBackward: ShortcutBinding.fromKey(
          LogicalKeyboardKey.arrowLeft,
          meta: isMac,
          control: !isMac,
        ),
        AppShortcutAction.seekLargeForward: ShortcutBinding.fromKey(
          LogicalKeyboardKey.arrowRight,
          meta: isMac,
          control: !isMac,
        ),
        AppShortcutAction.volumeUp: ShortcutBinding.fromKey(
          LogicalKeyboardKey.arrowUp,
        ),
        AppShortcutAction.volumeDown: ShortcutBinding.fromKey(
          LogicalKeyboardKey.arrowDown,
        ),
        AppShortcutAction.toggleFullscreen: ShortcutBinding.fromKey(
          LogicalKeyboardKey.keyF,
        ),
        AppShortcutAction.exitFullscreen: ShortcutBinding.fromKey(
          LogicalKeyboardKey.escape,
        ),
      },
    );
  }

  final Map<AppShortcutAction, ShortcutBinding> bindings;

  ShortcutBinding bindingOf(AppShortcutAction action) =>
      bindings[action] ?? AppShortcutsConfig.defaults().bindings[action]!;

  bool isModified(AppShortcutAction action, {bool? isMacOSOverride}) {
    final def = AppShortcutsConfig.defaults(isMacOSOverride: isMacOSOverride);
    return bindingOf(action) != def.bindingOf(action);
  }

  bool get hasAnyCustomization {
    final def = AppShortcutsConfig.defaults();
    for (final action in AppShortcutAction.values) {
      if (bindingOf(action) != def.bindingOf(action)) return true;
    }
    return false;
  }

  /// 检查 [candidate] 是否已分配给其它动作，若冲突返回冲突动作。
  AppShortcutAction? findConflict(
    AppShortcutAction target,
    ShortcutBinding candidate,
  ) {
    for (final action in AppShortcutAction.values) {
      if (action == target) continue;
      if (bindingOf(action) == candidate) return action;
    }
    return null;
  }

  AppShortcutsConfig withBinding(
    AppShortcutAction action,
    ShortcutBinding binding,
  ) {
    final next = Map<AppShortcutAction, ShortcutBinding>.of(bindings);
    next[action] = binding;
    return AppShortcutsConfig(bindings: next);
  }

  AppShortcutsConfig resetAction(
    AppShortcutAction action, {
    bool? isMacOSOverride,
  }) {
    final def = AppShortcutsConfig.defaults(isMacOSOverride: isMacOSOverride);
    return withBinding(action, def.bindingOf(action));
  }

  Map<String, Object?> toJson() => {
        for (final entry in bindings.entries)
          entry.key.id: entry.value.toJson(),
      };

  factory AppShortcutsConfig.fromJson(
    Map<dynamic, dynamic> json, {
    bool? isMacOSOverride,
  }) {
    final base = Map<AppShortcutAction, ShortcutBinding>.of(
      AppShortcutsConfig.defaults(isMacOSOverride: isMacOSOverride).bindings,
    );
    for (final entry in json.entries) {
      final action = AppShortcutAction.fromId(entry.key as String?);
      if (action == null) continue;
      final parsed = ShortcutBinding.fromJson(entry.value);
      if (parsed != null) {
        base[action] = parsed;
      }
    }
    return AppShortcutsConfig(bindings: base);
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! AppShortcutsConfig ||
        other.bindings.length != bindings.length) {
      return false;
    }
    for (final entry in bindings.entries) {
      if (other.bindings[entry.key] != entry.value) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hashAllUnordered(
        bindings.entries.map((e) => Object.hash(e.key, e.value)),
      );
}
