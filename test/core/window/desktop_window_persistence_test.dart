import 'dart:io';

import 'package:bangumi_player/app/browse_shell.dart';
import 'package:bangumi_player/core/window/desktop_window_persistence.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:window_manager/window_manager.dart';

void main() {
  group('DesktopWindowPersistence 窗口尺寸与坐标记忆', () {
    test('JSON 持久化往返读写正常，且小于 900x580 时自动钳制到最小尺寸', () async {
      final tempDir = await Directory.systemTemp.createTemp('win_bounds_test_');
      addTearDown(() async {
        if (tempDir.existsSync()) {
          await tempDir.delete(recursive: true);
        }
      });

      final persistence = DesktopWindowPersistence(
        supportDirProvider: () async => tempDir,
      );

      expect(await persistence.load(), isNull);

      await persistence.save(
        const DesktopWindowBounds(
          x: 160,
          y: 90,
          width: 720,
          height: 420,
        ),
      );

      final loaded = await persistence.load(
        screenBounds: const [Rect.fromLTWH(0, 0, 1920, 1080)],
      );
      expect(loaded, isNotNull);
      expect(loaded!.x, 160);
      expect(loaded.y, 90);
      expect(loaded.width, DesktopWindowBounds.minWidth);
      expect(loaded.height, DesktopWindowBounds.minHeight);
    });

    test('外接显示器拔出导致窗口落在可见屏幕外时返回 null 以触发居中回退', () async {
      final tempDir = await Directory.systemTemp.createTemp('win_offscreen_');
      addTearDown(() async {
        if (tempDir.existsSync()) {
          await tempDir.delete(recursive: true);
        }
      });

      final persistence = DesktopWindowPersistence(
        supportDirProvider: () async => tempDir,
      );

      // 曾保存在右侧 2560x1440 副屏上的坐标
      await persistence.save(
        const DesktopWindowBounds(
          x: 2600,
          y: 120,
          width: 1280,
          height: 760,
        ),
      );

      // 当前仅剩单块 1440x900 内置屏幕
      final loadedOnSingleScreen = await persistence.load(
        screenBounds: const [Rect.fromLTWH(0, 0, 1440, 900)],
      );
      expect(loadedOnSingleScreen, isNull);
    });

    test('损坏 JSON 或越界负顶栏坐标安全返回 null', () {
      expect(DesktopWindowBounds.tryParseJson('not-json'), isNull);
      expect(
        DesktopWindowBounds.tryParseJson(
          '{"x": 100, "y": -200, "width": 1280, "height": 720}',
        ),
        isNull,
      );
    });
  });

  testWidgets('BrowseShell 开启 macOS 沉浸式模式时预留交通灯顶距并挂载拖拽条', (tester) async {
    tester.view.physicalSize = const Size(1280, 760);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          home: BrowseShell(
            location: '/',
            immersiveMacTitleBar: true,
            child: Text('主内容区'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('主内容区'), findsOneWidget);
    // 左侧导航栏顶部与右侧顶边均挂载了 DragToMoveArea
    expect(find.byType(DragToMoveArea), findsNWidgets(2));

    final rail = tester.widget<NavigationRail>(find.byType(NavigationRail));
    final leadingDrag = rail.leading! as DragToMoveArea;
    final leadingPadding = leadingDrag.child as Padding;
    expect(
      leadingPadding.padding,
      const EdgeInsets.only(top: 42, bottom: 20),
    );
  });
}
