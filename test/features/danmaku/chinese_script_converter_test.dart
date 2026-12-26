import 'dart:io';

import 'package:bangumi_player/features/danmaku/domain/chinese_script_converter.dart';
import 'package:bangumi_player/features/danmaku/domain/danmaku_filter.dart';
import 'package:bangumi_player/features/danmaku/domain/danmaku_models.dart';
import 'package:bangumi_player/features/danmaku/presentation/danmaku_controller.dart';
import 'package:bangumi_player/features/danmaku/presentation/danmaku_settings_sheet.dart';
import 'package:bangumi_player/features/settings/data/settings_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

DanmakuComment _comment(String text, {double time = 1.0}) => DanmakuComment(
      timeSeconds: time,
      mode: DanmakuMode.scroll,
      colorValue: 0xFFFFFFFF,
      userId: 'u1',
      text: text,
    );

class _InMemoryDanmakuSettingsRepo extends SettingsRepository {
  DanmakuDisplayConfig stored = const DanmakuDisplayConfig();
  int saveCount = 0;

  @override
  Future<DanmakuDisplayConfig> loadDanmakuDisplayConfig() async => stored;

  @override
  Future<void> saveDanmakuDisplayConfig(DanmakuDisplayConfig config) async {
    stored = config;
    saveCount += 1;
  }
}

void main() {
  group('ChineseScriptConverter 本地纯 Dart OpenCC 繁转简', () {
    test('准确转换标准繁体、港澳台异体字与 OpenCC 多字歧义词组', () {
      expect(
        ChineseScriptConverter.toSimplified('這部動畫的畫質和配樂真的太神啦！'),
        '这部动画的画质和配乐真的太神啦！',
      );
      expect(
        ChineseScriptConverter.toSimplified('巴哈姆特動畫瘋來的，彈幕裡面的評論超好笑'),
        '巴哈姆特动画疯来的，弹幕里面的评论超好笑',
      );
      expect(
        ChineseScriptConverter.toSimplified('主角的頭髮變色了，後面還有反轉嗎？'),
        '主角的头发变色了，后面还有反转吗？',
      );
      expect(
        ChineseScriptConverter.toSimplified('乾隆皇帝與皇后在花園裡面散步，餘額不足'),
        '乾隆皇帝与皇后在花园里面散步，余额不足',
      );
      expect(
        ChineseScriptConverter.toSimplified('為什麼這麼多人覺得這集節奏很奇怪？臺詞寫得不錯'),
        '为什么这么多人觉得这集节奏很奇怪？台词写得不错',
      );
    });

    test('无繁体字的纯 ASCII / 简体文本走零拷贝快路径直接返回原字符串引用', () {
      const ascii = '23333333 wwww lol';
      const simp = '前方高能预警，这段作画太强了！';
      expect(identical(ChineseScriptConverter.toSimplified(ascii), ascii), isTrue);
      expect(identical(ChineseScriptConverter.toSimplified(simp), simp), isTrue);
      expect(ChineseScriptConverter.toSimplified(''), '');
    });

    test('批量转换 5000 条弹幕耗时极低', () {
      // 先预热懒加载词典
      ChineseScriptConverter.toSimplified('彈幕測試');
      final sw = Stopwatch()..start();
      for (var i = 0; i < 5000; i++) {
        ChineseScriptConverter.toSimplified('前方高能預警，這集作畫和配樂真的太強啦！');
      }
      sw.stop();
      expect(sw.elapsedMilliseconds, lessThan(1000));
    });
  });

  group('弹幕繁转简配置持久化、屏蔽词联动与 UI 开关', () {
    test('DanmakuDisplayConfig 持久化往返保留 convertToSimplified 开关状态', () async {
      final tempDir = await Directory.systemTemp.createTemp('danmaku_t2s_');
      addTearDown(() => tempDir.deleteSync(recursive: true));

      final repo = SettingsRepository(supportDirProvider: () async => tempDir);
      const saved = DanmakuDisplayConfig(convertToSimplified: true);
      await repo.saveDanmakuDisplayConfig(saved);

      final loaded = await repo.loadDanmakuDisplayConfig();
      expect(loaded.convertToSimplified, isTrue);
    });

    test('开启繁转简后，简体屏蔽词可同步命中并拦截对应的繁体弹幕', () {
      final tradComment = _comment('前方高能預警，千萬不要劇透謝謝！');
      final rule = const DanmakuBlockRule(id: 'r1', pattern: '剧透');

      final offFilter = CompiledDanmakuFilter.fromConfig(
        DanmakuDisplayConfig(
          convertToSimplified: false,
          blockRules: [rule],
        ),
      );
      expect(offFilter.isBlocked(tradComment), isFalse);

      final onFilter = CompiledDanmakuFilter.fromConfig(
        DanmakuDisplayConfig(
          convertToSimplified: true,
          blockRules: [rule],
        ),
      );
      expect(onFilter.isBlocked(tradComment), isTrue);
      expect(
        CompiledDanmakuFilter.countMatchesForPattern(
          [tradComment],
          pattern: '剧透',
          isRegex: false,
          convertToSimplified: true,
        ),
        1,
      );
    });

    testWidgets('弹幕设置弹层点击「繁转简」开关即时切换并持久化', (tester) async {
      final repo = _InMemoryDanmakuSettingsRepo();
      final container = ProviderContainer(
        overrides: [settingsRepositoryProvider.overrideWithValue(repo)],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: Scaffold(
              body: DanmakuSettingsPopover(dark: false),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        container.read(danmakuControllerProvider).config.convertToSimplified,
        isFalse,
      );

      await tester.tap(find.text('繁转简'));
      await tester.pumpAndSettle();
      expect(
        container.read(danmakuControllerProvider).config.convertToSimplified,
        isTrue,
      );

      // 推进防抖定时器并验证落盘
      await tester.pump(const Duration(milliseconds: 300));
      expect(repo.saveCount, 1);
      expect(repo.stored.convertToSimplified, isTrue);
    });
  });
}
