import 'package:bangumi_player/app/bangumi_popup_menu.dart';
import 'package:bangumi_player/app/bangumi_theme.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('全局主题 hoverColor 与 highlightColor 保持低透明度，防止前景 InkWell 遮盖海报封面变白屏', () {
    final theme = BangumiTheme.light();
    expect(theme.hoverColor.a, lessThan(0.15));
    expect(theme.highlightColor.a, lessThan(0.20));
    expect(theme.splashColor.a, lessThan(0.25));
  });

  testWidgets('樱花粉下拉菜单在触发按钮正下方弹出，悬停切换 0 帧无延迟且无灰色拖尾残影',
      (tester) async {
    String selected = '全部状态';

    await tester.pumpWidget(
      MaterialApp(
        theme: BangumiTheme.light(),
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => Align(
              alignment: Alignment.topCenter,
              child: Padding(
                padding: const EdgeInsets.only(top: 40),
                child: PopupMenuButton<String>(
                  key: const ValueKey('test_popup_trigger'),
                  offset: const Offset(0, 6),
                  onSelected: (value) => setState(() => selected = value),
                  itemBuilder: (_) => [
                    for (final item in const ['全部状态', '在看', '想看', '看过'])
                      BangumiPopupItem<String>(
                        value: item,
                        label: item,
                        checked: selected == item,
                        leadingIcon: Icons.bookmarks_outlined,
                      ),
                  ],
                  child: BangumiDropdownPill(
                    label: selected,
                    icon: Icons.bookmarks_outlined,
                    highlighted: selected != '全部状态',
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    final trigger = find.byKey(const ValueKey('test_popup_trigger'));
    final triggerBottom = tester.getBottomLeft(trigger).dy;

    await tester.tap(trigger);
    await tester.pumpAndSettle();

    final doingItem = find.ancestor(
      of: find.text('在看'),
      matching: find.byWidgetPredicate((w) => w is CheckedPopupMenuItem),
    );
    final wishItem = find.ancestor(
      of: find.text('想看'),
      matching: find.byWidgetPredicate((w) => w is CheckedPopupMenuItem),
    );
    expect(doingItem, findsOneWidget);
    expect(wishItem, findsOneWidget);
    expect(find.byIcon(Icons.check_rounded), findsOneWidget);
    expect(tester.getTopLeft(doingItem).dy, greaterThanOrEqualTo(triggerBottom));

    Color? pillColorOf(Finder itemFinder) {
      final box = tester.widget<DecoratedBox>(
        find.descendant(
          of: itemFinder,
          matching: find.byType(DecoratedBox),
        ),
      );
      return (box.decoration as BoxDecoration).color;
    }

    // 模拟鼠标从「在看」快速扫到「想看」：单帧立即切换樱花粉悬停态，上一项立即归零透明无灰影残留
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: const Offset(5, 5));
    await tester.pump();

    await mouse.moveTo(tester.getCenter(doingItem));
    await tester.pump();
    expect(pillColorOf(doingItem), const Color(0xFFFCEEEF));
    expect(pillColorOf(wishItem), Colors.transparent);

    await mouse.moveTo(tester.getCenter(wishItem));
    await tester.pump();
    expect(pillColorOf(doingItem), Colors.transparent);
    expect(pillColorOf(wishItem), const Color(0xFFFCEEEF));

    await tester.tap(wishItem);
    await tester.pumpAndSettle();
    expect(selected, '想看');
    expect(find.text('想看'), findsOneWidget);
  });
}
