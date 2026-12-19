import 'package:bangumi_player/app/bangumi_toast.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('BangumiToast 悬浮于窗口顶部居中，支持操作按钮响应、鼠标悬停暂停倒计时与自动淡出',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 800);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    var actionTapped = false;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ElevatedButton(
                    onPressed: () => BangumiToast.show(
                      context,
                      '顶部樱花粉半透明提示测试',
                      type: BangumiToastType.warning,
                      duration: const Duration(seconds: 2),
                      actionLabel: '去设置',
                      onAction: () => actionTapped = true,
                    ),
                    child: const Text('触发提示'),
                  ),
                  ElevatedButton(
                    onPressed: () => BangumiToast.show(
                      context,
                      '第二条覆盖提示',
                      type: BangumiToastType.success,
                      duration: const Duration(seconds: 2),
                    ),
                    child: const Text('触发覆盖'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('触发提示'));
    await tester.pumpAndSettle();

    final toastText = find.text('顶部樱花粉半透明提示测试');
    expect(toastText, findsOneWidget);
    expect(find.byType(BackdropFilter), findsOneWidget);

    // 验证位于窗口顶部区域（y < 120），而非底部
    final center = tester.getCenter(toastText);
    expect(center.dy, lessThan(120));
    expect((center.dx - 640).abs(), lessThan(80));

    // 鼠标移入提示框时暂停自动消失计时
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: const Offset(10, 10));
    await tester.pump();
    await mouse.moveTo(center);
    await tester.pump(const Duration(seconds: 3));
    expect(toastText, findsOneWidget);

    // 点击「去设置」胶囊按钮：立即触发回调并移除提示框
    await tester.tap(find.text('去设置'));
    await tester.pumpAndSettle();
    expect(actionTapped, isTrue);
    expect(toastText, findsNothing);

    // 连续触发时新提示直接替换旧提示，且移出鼠标后按时自动淡出
    await mouse.moveTo(const Offset(10, 700));
    await tester.tap(find.text('触发提示'));
    await tester.pump();
    await tester.tap(find.text('触发覆盖'));
    await tester.pumpAndSettle();
    expect(find.text('顶部樱花粉半透明提示测试'), findsNothing);
    expect(find.text('第二条覆盖提示'), findsOneWidget);

    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.text('第二条覆盖提示'), findsNothing);
  });
}
