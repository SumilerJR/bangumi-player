import 'package:bangumi_player/core/database/app_database.dart';
import 'package:bangumi_player/features/bangumi/domain/bangumi_models.dart';
import 'package:bangumi_player/features/season/domain/anime_season.dart';
import 'package:bangumi_player/features/season/presentation/seasonal_anime_card.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

LocalMediaFile _localEp(int id, int subjectId) => LocalMediaFile(
      id: id,
      filePath: '/anime/$id.mkv',
      fileName: '0$id.mkv',
      fileSize: 1024,
      fileHash16mb: '',
      durationMs: 1440000,
      lastPositionMs: 0,
      bgmSubjectId: subjectId,
      episodeSort: id.toDouble(),
      matchSource: 'auto',
      bgmSynced: false,
    );

Widget _wrapCard(SeasonalAnimeCard card, {double width = 174}) {
  return MaterialApp(
    home: Scaffold(
      body: Center(
        child: SizedBox(
          width: width,
          height: width * 1.42 + SeasonalAnimeCard.footerHeight,
          child: card,
        ),
      ),
    ),
  );
}

void main() {
  test('formatCompactWatchers 按百/千/万/十万档位精简格式化', () {
    expect(SeasonalAnimeCard.formatCompactWatchers(860), '860');
    expect(SeasonalAnimeCard.formatCompactWatchers(3240), '3.2k');
    expect(SeasonalAnimeCard.formatCompactWatchers(16874), '1.7w');
    expect(SeasonalAnimeCard.formatCompactWatchers(125000), '13w');
  });

  testWidgets('同时展示不限名次的排名、评分、右下角在看人数与个人状态，且标题严格单行',
      (tester) async {
    const item = SeasonalAnimeItem(
      subjectId: 5001,
      title: '这是一个非常长非常长的动画标题用于验证单行截断省略效果',
      originalTitle: 'Very Long Anime Title',
      airDate: '2026-10-03',
      platform: 'TV',
      totalEpisodes: 12,
      score: 8.8,
      rank: 4520,
      doingCount: 16874,
    );

    await tester.pumpWidget(
      _wrapCard(
        SeasonalAnimeCard(
          item: item,
          localFiles: [_localEp(1, 5001), _localEp(2, 5001)],
          collectionType: BangumiCollectionType.doing,
        ),
      ),
    );
    await tester.pump();

    // 左上角排名不卡 999/3000 上限
    expect(find.text('#4520'), findsOneWidget);
    // 右上角评分
    expect(find.text('8.8'), findsOneWidget);
    // 个人状态胶囊与在看人数共存，不再互斥
    expect(find.text('本地 2 集'), findsOneWidget);
    expect(find.text('在看'), findsOneWidget);
    expect(find.text('1.7w'), findsOneWidget);
    // 底部左侧保留完整年份与集数，不再把 TV 放到卡片里
    expect(find.text('2026-10-03 · 12话'), findsOneWidget);
    expect(find.text('TV'), findsNothing);

    // 标题严格单行省略
    final titleText = tester.widget<Text>(find.text(item.title));
    expect(titleText.maxLines, 1);
    expect(titleText.overflow, TextOverflow.ellipsis);

    // 位置校验：排名在左上，评分在右上，在看人数在底行右侧（位于完整日期右侧）
    final rankPos = tester.getTopLeft(find.text('#4520'));
    final scorePos = tester.getTopLeft(find.text('8.8'));
    final subtitlePos = tester.getTopLeft(find.text('2026-10-03 · 12话'));
    final watchersPos = tester.getTopLeft(find.text('1.7w'));
    expect(rankPos.dx, lessThan(scorePos.dx));
    expect(subtitlePos.dy, greaterThan(rankPos.dy));
    expect(watchersPos.dx, greaterThan(subtitlePos.dx));
    expect(tester.takeException(), isNull);
  });

  testWidgets('无排名且无在看人数时左上角与右下角自然留空，不回退显示 WEB/TV，窄卡片零溢出',
      (tester) async {
    const item = SeasonalAnimeItem(
      subjectId: 5002,
      title: '四叠半神话大系 特别篇',
      airDate: '2026-10-08',
      platform: 'WEB',
      totalEpisodes: 6,
      score: 8.6,
      rank: null,
      doingCount: 0,
    );

    await tester.pumpWidget(
      _wrapCard(const SeasonalAnimeCard(item: item), width: 132),
    );
    await tester.pump();

    expect(find.text('8.6'), findsOneWidget);
    expect(find.text('2026-10-08 · 6话'), findsOneWidget);
    expect(find.text('WEB'), findsNothing);
    expect(find.byIcon(Icons.local_fire_department_rounded), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
