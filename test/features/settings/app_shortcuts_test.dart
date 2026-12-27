import 'dart:io';

import 'package:bangumi_player/features/settings/data/settings_repository.dart';
import 'package:bangumi_player/features/settings/domain/app_shortcuts.dart';
import 'package:bangumi_player/features/settings/presentation/settings_controller.dart';
import 'package:bangumi_player/features/settings/presentation/shortcuts_settings_page.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _InMemoryShortcutsRepo extends SettingsRepository {
  AppShortcutsConfig stored = AppShortcutsConfig.defaults();
  int saveCount = 0;

  @override
  Future<AppShortcutsConfig> loadShortcutsConfig({
    bool? isMacOSOverride,
  }) async =>
      stored;

  @override
  Future<void> saveShortcutsConfig(AppShortcutsConfig config) async {
    stored = config;
    saveCount += 1;
  }
}

void main() {
  group('快捷键领域模型与持久化（app_shortcuts）', () {
    test('平台默认值、组合键格式化与冲突检测准确工作', () {
      final macDefaults = AppShortcutsConfig.defaults(isMacOSOverride: true);
      final winDefaults = AppShortcutsConfig.defaults(isMacOSOverride: false);

      expect(
        macDefaults
            .bindingOf(AppShortcutAction.openGlobalSearch)
            .formatKeyCaps(isMacOSOverride: true),
        ['⌘', 'K'],
      );
      expect(
        winDefaults
            .bindingOf(AppShortcutAction.openGlobalSearch)
            .formatKeyCaps(isMacOSOverride: false),
        ['Ctrl', 'K'],
      );
      expect(
        macDefaults
            .bindingOf(AppShortcutAction.seekLargeForward)
            .formatKeyCaps(isMacOSOverride: true),
        ['⌘', '→'],
      );
      expect(
        winDefaults
            .bindingOf(AppShortcutAction.seekLargeForward)
            .formatKeyCaps(isMacOSOverride: false),
        ['Ctrl', '→'],
      );
      expect(
        macDefaults
            .bindingOf(AppShortcutAction.seekLargeBackward)
            .formatKeyCaps(isMacOSOverride: true),
        ['⌘', '←'],
      );

      final combo = ShortcutBinding.fromKey(
        LogicalKeyboardKey.keyP,
        meta: true,
        shift: true,
      );
      expect(combo.formatKeyCaps(isMacOSOverride: true), ['⇧', '⌘', 'P']);
      expect(
        combo.formatDisplayLabel(isMacOSOverride: true),
        'Shift + ⌘ + P',
      );
      expect(ShortcutBinding.isModifierKey(LogicalKeyboardKey.shiftLeft), isTrue);
      expect(ShortcutBinding.isModifierKey(LogicalKeyboardKey.keyP), isFalse);

      // 与已有切换全屏 (F) 冲突检测
      expect(
        macDefaults.findConflict(
          AppShortcutAction.screenshotClean,
          ShortcutBinding.fromKey(LogicalKeyboardKey.keyF),
        ),
        AppShortcutAction.toggleFullscreen,
      );
      expect(
        macDefaults.findConflict(AppShortcutAction.screenshotClean, combo),
        isNull,
      );
    });

    test('SettingsRepository 持久化与回环读取自定义组合快捷键', () async {
      final tempDir = await Directory.systemTemp.createTemp('shortcuts_test_');
      addTearDown(() => tempDir.deleteSync(recursive: true));

      final repo = SettingsRepository(supportDirProvider: () async => tempDir);
      final custom = AppShortcutsConfig.defaults().withBinding(
        AppShortcutAction.screenshotClean,
        ShortcutBinding.fromKey(
          LogicalKeyboardKey.keyC,
          alt: true,
          shift: true,
        ),
      );
      await repo.saveShortcutsConfig(custom);

      final loaded = await repo.loadShortcutsConfig();
      expect(loaded, custom);
      expect(
        loaded.bindingOf(AppShortcutAction.screenshotClean),
        ShortcutBinding.fromKey(
          LogicalKeyboardKey.keyC,
          alt: true,
          shift: true,
        ),
      );
    });
  });

  group('ShortcutsSettingsPage 展示与组合键录制交互', () {
    testWidgets('展示全部分组与鼠标手势，支持录制新组合键、拦截冲突并恢复默认', (tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(1100, 900);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final repo = _InMemoryShortcutsRepo();
      final container = ProviderContainer(
        overrides: [settingsRepositoryProvider.overrideWithValue(repo)],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: ShortcutsSettingsPage()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('快捷键一览与自定义'), findsOneWidget);
      expect(find.text('全局导航'), findsOneWidget);
      expect(find.text('视频截图'), findsOneWidget);
      expect(find.text('播放控制'), findsOneWidget);
      expect(find.text('纯净截图（无弹幕）'), findsOneWidget);
      expect(find.text('完整截图（含弹幕）'), findsOneWidget);

      // 打开「纯净截图」快捷键录制弹窗
      await tester.tap(find.byKey(const Key('shortcut_edit_screenshot_clean')));
      await tester.pumpAndSettle();
      expect(find.text('正在等待按键输入…'), findsOneWidget);

      // 按下冲突键 F（已被「切换全屏」占用）-> 显示冲突提示，保存按钮禁用
      await tester.sendKeyDownEvent(LogicalKeyboardKey.keyF);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.keyF);
      await tester.pump();
      expect(find.textContaining('已分配给「切换全屏」'), findsOneWidget);
      final disabledSave = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, '保存'),
      );
      expect(disabledSave.onPressed, isNull);

      // 录制组合键 Ctrl + Shift + P -> 冲突消失，允许保存
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.keyP);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.keyP);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();

      expect(find.textContaining('已分配给'), findsNothing);
      await tester.tap(find.widgetWithText(FilledButton, '保存'));
      await tester.pumpAndSettle();

      expect(
        container
            .read(appShortcutsProvider)
            .bindingOf(AppShortcutAction.screenshotClean),
        ShortcutBinding.fromKey(
          LogicalKeyboardKey.keyP,
          control: true,
          shift: true,
        ),
      );
      expect(repo.saveCount, 1);
      expect(find.text('已自定义'), findsOneWidget);
      expect(find.text('全部恢复默认'), findsOneWidget);

      // 点击「全部恢复默认」恢复为单键 S
      await tester.tap(find.text('全部恢复默认'));
      await tester.pumpAndSettle();
      expect(
        container
            .read(appShortcutsProvider)
            .bindingOf(AppShortcutAction.screenshotClean),
        ShortcutBinding.fromKey(LogicalKeyboardKey.keyS),
      );
      await tester.pump(const Duration(seconds: 4));
    });
  });
}
