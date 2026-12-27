import 'dart:io';

import 'package:bangumi_player/features/danmaku/domain/danmaku_filter.dart';
import 'package:bangumi_player/features/danmaku/domain/danmaku_models.dart';
import 'package:bangumi_player/features/danmaku/presentation/danmaku_controller.dart';
import 'package:bangumi_player/features/danmaku/presentation/danmaku_filter_dialog.dart';
import 'package:bangumi_player/features/danmaku/presentation/danmaku_settings_sheet.dart';
import 'package:bangumi_player/features/settings/data/settings_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  group('CompiledDanmakuFilter 过滤引擎', () {
    const whiteComment = DanmakuComment(
      timeSeconds: 1.0,
      mode: DanmakuMode.scroll,
      colorValue: 0xFFFFFFFF,
      userId: 'u1',
      text: '前排打卡',
      sourceId: 'src_b',
      sourceColorValue: 0xFFFF6699, // 即使来源色为粉色，原色依然是白色
    );
    const coloredComment = DanmakuComment(
      timeSeconds: 2.0,
      mode: DanmakuMode.top,
      colorValue: 0xFFFF3333,
      userId: 'u2',
      text: '前方剧透：BOSS是主角',
    );
    const englishSpoiler = DanmakuComment(
      timeSeconds: 3.0,
      mode: DanmakuMode.bottom,
      colorValue: 0xFFF8F8F8, // 近白色仍视作普通白色弹幕
      userId: 'u3',
      text: 'Big SPOILER ahead!',
    );

    test('屏蔽彩色弹幕仅按原始颜色判断，不误伤按来源着色的白色弹幕', () {
      final filter = CompiledDanmakuFilter.fromConfig(
        const DanmakuDisplayConfig(hideColor: true, colorBySource: true),
      );
      expect(filter.isBlocked(whiteComment), isFalse);
      expect(filter.isBlocked(englishSpoiler), isFalse);
      expect(filter.isBlocked(coloredComment), isTrue);
    });

    test('支持关键词忽略大小写、正则过滤与非法正则安全降级', () {
      final filter = CompiledDanmakuFilter.fromConfig(
        const DanmakuDisplayConfig(
          blockRules: [
            DanmakuBlockRule(id: '1', pattern: 'spoiler', isRegex: false),
            DanmakuBlockRule(id: '2', pattern: r'剧透|打卡', isRegex: true),
            // 故意注入非法正则，验证不崩溃
            DanmakuBlockRule(id: '3', pattern: '[unclosed(', isRegex: true),
            // 停用规则不生效
            DanmakuBlockRule(
              id: '4',
              pattern: '前排',
              isRegex: false,
              enabled: false,
            ),
          ],
        ),
      );

      expect(filter.isBlocked(whiteComment), isTrue);
      expect(filter.isBlocked(coloredComment), isTrue);
      expect(filter.isBlocked(englishSpoiler), isTrue);
      expect(CompiledDanmakuFilter.validateRegex('[unclosed('), isNotNull);
      expect(CompiledDanmakuFilter.validateRegex(r'剧透|死了'), isNull);
    });

    test('countMatchesForPattern 精准预览规则命中数', () {
      const pool = [whiteComment, coloredComment, englishSpoiler];
      expect(
        CompiledDanmakuFilter.countMatchesForPattern(
          pool,
          pattern: 'spoiler',
          isRegex: false,
        ),
        1,
      );
      expect(
        CompiledDanmakuFilter.countMatchesForPattern(
          pool,
          pattern: '前排|剧透',
          isRegex: true,
        ),
        2,
      );
    });
  });

  group('弹幕配置持久化与弹窗交互', () {
    test('SettingsRepository 弹幕显示与过滤规则 JSON 往返读写完整保留', () async {
      final tempDir = await Directory.systemTemp.createTemp('danmaku_cfg_');
      addTearDown(() async {
        if (tempDir.existsSync()) await tempDir.delete(recursive: true);
      });

      final repo = SettingsRepository(supportDirProvider: () async => tempDir);
      const original = DanmakuDisplayConfig(
        enabled: true,
        opacity: 0.72,
        durationSeconds: 11.5,
        fontSize: 24.0,
        strokeWidth: 2.5,
        fontWeight: 6,
        area: 0.5,
        hideTop: true,
        hideBottom: false,
        hideScroll: false,
        hideColor: true,
        colorBySource: true,
        timeOffsetSeconds: 2.5, // 单集临时偏移不应持久化污染其他番剧
        blockRules: [
          DanmakuBlockRule(id: 'r1', pattern: '剧透', isRegex: false),
          DanmakuBlockRule(
            id: 'r2',
            pattern: r'^\d+打卡$',
            isRegex: true,
            enabled: false,
          ),
        ],
      );

      await repo.saveDanmakuDisplayConfig(original);
      final restored = await repo.loadDanmakuDisplayConfig();

      expect(restored.opacity, closeTo(0.72, 0.001));
      expect(restored.fontSize, 24.0);
      expect(restored.strokeWidth, closeTo(2.5, 0.001));
      expect(restored.fontWeight, 6);
      expect(restored.hideTop, isTrue);
      expect(restored.hideColor, isTrue);
      expect(restored.colorBySource, isTrue);
      expect(restored.timeOffsetSeconds, 0.0);
      expect(restored.blockRules, original.blockRules);
    });

    testWidgets('DanmakuFilterDialog 支持添加关键词/正则、校验语法并实时更新过滤规则', (tester) async {
      final tempDir = Directory.systemTemp.createTempSync('danmaku_dlg_');
      addTearDown(() {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });
      final repo = SettingsRepository(supportDirProvider: () async => tempDir);

      final container = ProviderContainer(
        overrides: [settingsRepositoryProvider.overrideWithValue(repo)],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: Scaffold(body: DanmakuFilterDialog()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 1. 添加普通关键词
      await tester.enterText(find.byType(TextField), '剧透警告');
      await tester.pump();
      await tester.tap(find.text('添加'));
      await tester.pumpAndSettle();

      expect(find.text('剧透警告'), findsOneWidget);
      expect(
        container.read(danmakuControllerProvider).config.blockRules.length,
        1,
      );

      // 2. 切换至正则模式，输入非法正则时拦截并展示错误文案
      await tester.tap(find.text('正则'));
      await tester.pump();
      await tester.enterText(find.byType(TextField), '[abc');
      await tester.pump();
      expect(find.textContaining('正则表达式语法无效'), findsOneWidget);

      // 3. 修正为合法正则并添加
      await tester.enterText(find.byType(TextField), r'死了|领便当');
      await tester.pump();
      await tester.tap(find.text('添加'));
      await tester.pumpAndSettle();

      final rules = container.read(danmakuControllerProvider).config.blockRules;
      expect(rules.length, 2);
      expect(rules.first.isRegex, isTrue);
      expect(rules.first.pattern, r'死了|领便当');

      // 4. 开启「屏蔽彩色」
      await tester.tap(find.text('屏蔽彩色'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(
        container.read(danmakuControllerProvider).config.hideColor,
        isTrue,
      );
    });

    testWidgets('DanmakuSettingsPopover 支持实时切换描边粗细与字体粗细', (tester) async {
      final tempDir = Directory.systemTemp.createTempSync('danmaku_pop_');
      addTearDown(() {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });
      final repo = SettingsRepository(
        supportDirProvider: () async => tempDir,
        useLocalFileOnly: true,
      );

      final container = ProviderContainer(
        overrides: [settingsRepositoryProvider.overrideWithValue(repo)],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 380,
                child: DanmakuSettingsPopover(dark: true),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('描边粗细'), findsOneWidget);
      expect(find.text('1.5px'), findsOneWidget);
      expect(find.text('字体粗细'), findsOneWidget);

      await tester.tap(find.text('粗体'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(container.read(danmakuControllerProvider).config.fontWeight, 6);

      await tester.tap(find.text('常规'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(container.read(danmakuControllerProvider).config.fontWeight, 3);
    });

    test('DanmakuPlatformMeta.detect 精准识别 4 个新增动漫源、优先级顺序与未知聚合源标识', () {
      final dmg = DanmakuPlatformMeta.detect(
        animeTitle: 'FX战士久留美(2026)【动漫】from dongmanguo',
        episodeTitle: '【dongmanguo】 第04集',
      );
      expect(dmg.key, 'dongmanguo');
      expect(dmg.label, '动漫共和国');

      final jcy = DanmakuPlatformMeta.detect(
        animeTitle: 'FX战士久留美(2026)【日漫】from jcy',
        episodeTitle: '【jcy】 第04集',
      );
      expect(jcy.key, 'jcy');
      expect(jcy.label, '囧次元');

      final lanerc = DanmakuPlatformMeta.detect(
        animeTitle: 'FX战士久留美(N/A)【日漫】from lanerc',
        episodeTitle: '【lanerc】 第04集',
      );
      expect(lanerc.key, 'lanerc');
      expect(lanerc.label, 'Lanerc');

      final fiveDm = DanmakuPlatformMeta.detect(
        animeTitle: 'FX战士久留美(N/A)【日漫】from 5dm',
        episodeTitle: '【5dm】 第04集',
      );
      expect(fiveDm.key, '5dm');
      expect(fiveDm.label, '5dm');

      // 4 个新增动漫源均有独立代表色
      expect(
        {
          dmg.signatureColorValue,
          jcy.signatureColorValue,
          lanerc.signatureColorValue,
          fiveDm.signatureColorValue,
        }.length,
        4,
      );

      // 验证完整优先级顺序：local → dandan → bilibili → bahamut → animeko → dongmanguo → jcy → lanerc → 5dm → qq → youku → iqiyi → imgo → migu → other
      final ordered = [
        DanmakuPlatformMeta.local,
        DanmakuPlatformMeta.dandan,
        DanmakuPlatformMeta.bilibili,
        DanmakuPlatformMeta.bahamut,
        DanmakuPlatformMeta.animeko,
        DanmakuPlatformMeta.dongmanguo,
        DanmakuPlatformMeta.jcy,
        DanmakuPlatformMeta.lanerc,
        DanmakuPlatformMeta.fiveDm,
        DanmakuPlatformMeta.qq,
        DanmakuPlatformMeta.youku,
        DanmakuPlatformMeta.iqiyi,
        DanmakuPlatformMeta.imgo,
        DanmakuPlatformMeta.migu,
        DanmakuPlatformMeta.other,
      ];
      for (var i = 1; i < ordered.length; i++) {
        expect(
          ordered[i - 1].priority,
          lessThan(ordered[i].priority),
          reason: '${ordered[i - 1].key} 应排在 ${ordered[i].key} 之前',
        );
        expect(
          DanmakuPlatformMeta.priorityForKey(ordered[i].key),
          ordered[i].priority,
        );
      }

      final custom = DanmakuPlatformMeta.detect(
        animeTitle: '某番剧(2026) from myhub',
        episodeTitle: '第01话',
      );
      expect(custom.key, 'myhub');
      expect(custom.label, 'myhub');

      final fallback = DanmakuPlatformMeta.detect(
        animeTitle: '无来源标记动画',
        episodeTitle: '第01话',
      );
      expect(fallback.key, 'other');
      expect(fallback.label, '综合源');
    });
  });
}
