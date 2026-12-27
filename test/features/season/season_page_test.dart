import 'dart:io';

import 'package:bangumi_player/app/browse_shell.dart';
import 'package:bangumi_player/core/database/app_database.dart';
import 'package:bangumi_player/features/bangumi/data/bangumi_subject_detail_service.dart';
import 'package:bangumi_player/features/bangumi/domain/bangumi_models.dart';
import 'package:bangumi_player/features/bangumi/domain/bangumi_subject_detail.dart';
import 'package:bangumi_player/features/bangumi/presentation/collection_providers.dart';
import 'package:bangumi_player/features/library/data/local_anime_index.dart';
import 'package:bangumi_player/features/season/data/bangumi_season_repository.dart';
import 'package:bangumi_player/features/season/domain/anime_season.dart';
import 'package:bangumi_player/features/season/presentation/season_controller.dart';
import 'package:bangumi_player/features/season/presentation/season_page.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/desktop_drop.dart';

class _NoAccount extends CollectionAccount {
  @override
  Future<String?> build() async => null;
}

class _FakeSubjectDetailService extends Fake
    implements BangumiSubjectDetailService {
  @override
  Future<BangumiSubjectDetailBundle> fetchBundle(
    int subjectId, {
    String? publicUsername,
    int? fallbackCollectionType,
    CancelToken? cancelToken,
  }) async {
    return BangumiSubjectDetailBundle(
      subject: BangumiSubjectFullDetail(
        id: subjectId,
        name: 'ガールズバンドクライ',
        nameCn: '少女乐队的呐喊',
        summary: '摇滚少女乐队物语',
        platform: 'TV',
        date: '2024-04-05',
        totalEpisodes: 13,
      ),
      episodes: const [],
      characters: const [],
      relatedSubjects: const [],
      hasWriteToken: false,
    );
  }
}

class _FakeSeasonRepository implements SeasonRepository {
  bool offline = false;
  final List<(SeasonArchiveQuery, int, int)> archiveCalls = [];

  @override
  Future<DailyBroadcastSchedule> fetchDailyCalendar() async {
    if (offline) throw const SocketException('模拟网络异常');
    return DailyBroadcastSchedule(
      days: [
        for (var d = 1; d <= 7; d++)
          WeekdayBroadcastGroup(
            weekday: d,
            items: switch (d) {
              3 => const [
                  SeasonalAnimeItem(
                    subjectId: 101,
                    title: '周三入库新番',
                    originalTitle: 'Wed Linked Anime',
                    airDate: '2026-04-08',
                    airWeekday: 3,
                    totalEpisodes: 12,
                    score: 8.2,
                    rank: 350,
                    doingCount: 4200,
                  ),
                  SeasonalAnimeItem(
                    subjectId: 102,
                    title: '周三高分神作',
                    originalTitle: 'Wed Top Rated Anime',
                    airDate: '2026-04-08',
                    airWeekday: 3,
                    totalEpisodes: 12,
                    score: 9.1,
                    rank: 25,
                    doingCount: 1800,
                  ),
                ],
              6 => const [
                  SeasonalAnimeItem(
                    subjectId: 202,
                    title: '周六热门新番',
                    originalTitle: 'Sat Popular Anime',
                    airDate: '2026-04-11',
                    airWeekday: 6,
                    totalEpisodes: 24,
                    score: 7.9,
                    doingCount: 15800,
                  ),
                ],
              _ => const [],
            },
          ),
      ],
    );
  }

  @override
  Future<SeasonArchivePage> fetchSeasonArchive(
    SeasonArchiveQuery query, {
    int offset = 0,
    int limit = 24,
  }) async {
    if (offline) throw const SocketException('模拟季度网络异常');
    archiveCalls.add((query, offset, limit));

    if (query.season ==
        const AnimeSeason(year: 2024, cour: AnimeCour.spring)) {
      if (offset == 0) {
        return const SeasonArchivePage(
          items: [
            SeasonalAnimeItem(
              subjectId: 431767,
              title: '少女乐队的呐喊',
              originalTitle: 'ガールズバンドクライ',
              airDate: '2024-04-05',
              platform: 'TV',
              totalEpisodes: 13,
              score: 7.6,
              rank: 672,
              doingCount: 5372,
              tags: ['原创', '音乐'],
            ),
          ],
          total: 2,
          offset: 0,
          limit: 24,
          rawCount: 1,
        );
      }
      return const SeasonArchivePage(
        items: [
          SeasonalAnimeItem(
            subjectId: 283643,
            title: '吹响吧！上低音号 第三季',
            originalTitle: '響け！ユーフォニアム3',
            airDate: '2024-04-07',
            platform: 'TV',
            totalEpisodes: 13,
            score: 8.1,
            rank: 320,
            doingCount: 6800,
          ),
        ],
        total: 2,
        offset: 1,
        limit: 24,
        rawCount: 1,
      );
    }

    return SeasonArchivePage(
      items: [
        SeasonalAnimeItem(
          subjectId: 9000 + query.season.cour.month,
          title: '${query.season.label}代表作',
          airDate: '${query.season.year}-0${query.season.cour.month}-05',
          platform: query.format.metaTag ?? 'TV',
          totalEpisodes: 12,
          score: 7.5,
        ),
      ],
      total: 1,
      offset: 0,
      limit: limit,
      rawCount: 1,
    );
  }
}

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

Future<void> _mountSeasonApp(
  WidgetTester tester, {
  required _FakeSeasonRepository repo,
  double width = 1280,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, 760);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  final router = GoRouter(
    initialLocation: '/season',
    routes: [
      ShellRoute(
        builder: (_, state, child) =>
            BrowseShell(location: state.uri.path, child: child),
        routes: [
          GoRoute(path: '/', builder: (_, _) => const Text('追番首页')),
          GoRoute(path: '/season', builder: (_, _) => const SeasonPage()),
          GoRoute(path: '/library', builder: (_, _) => const Text('本地媒体库')),
          GoRoute(path: '/settings', builder: (_, _) => const Text('设置页')),
        ],
      ),
    ],
  );
  addTearDown(router.dispose);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        // 固定当前时间为 2026-04-15（星期三，2026 年 4 月春番）
        seasonClockProvider.overrideWithValue(() => DateTime(2026, 4, 15)),
        seasonRepositoryProvider.overrideWithValue(repo),
        collectionAccountProvider.overrideWith(_NoAccount.new),
        bangumiSubjectDetailServiceProvider
            .overrideWithValue(_FakeSubjectDetailService()),
        userSubjectStatusesProvider.overrideWithValue(const {
          101: BangumiCollectionType.collect,
          202: BangumiCollectionType.wish,
          431767: BangumiCollectionType.collect,
        }),
        localAnimeIndexProvider.overrideWith(
          (_) => Stream.value({
            101: [_localEp(1, 101), _localEp(2, 101)],
          }),
        ),
      ],
      child: MaterialApp.router(routerConfig: router),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  setUpDesktopDropForTests();

  testWidgets('每日放送默认选中今日，支持排序切换、整周总览、单日聚焦与仅看本地过滤',
      (tester) async {
    final repo = _FakeSeasonRepository();
    await _mountSeasonApp(tester, repo: repo);

    expect(find.text('新番放送'), findsOneWidget);
    // 默认聚焦今日（周三）：直接展示今日新番，而不默认摊开整周
    expect(find.text('周三 · 今日'), findsOneWidget);
    expect(find.text('周三入库新番'), findsOneWidget);
    expect(find.text('周三高分神作'), findsOneWidget);
    expect(find.text('周六热门新番'), findsNothing);
    expect(find.text('本地 2 集'), findsOneWidget);
    expect(find.text('看过'), findsOneWidget);

    // 默认按「追番热度」排序：4200 人在看的「周三入库新番」排在 1800 人在看的「周三高分神作」前面
    expect(
      tester.getTopLeft(find.text('周三入库新番')).dx,
      lessThan(tester.getTopLeft(find.text('周三高分神作')).dx),
    );

    // 切换每日放送排序为「大众评分」：9.1 分的「周三高分神作」排到首位
    await tester.tap(find.byKey(const ValueKey('calendar_sort_button')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.ancestor(
        of: find.text('大众评分'),
        matching: find.byWidgetPredicate((w) => w is CheckedPopupMenuItem),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(find.text('周三高分神作')).dx,
      lessThan(tester.getTopLeft(find.text('周三入库新番')).dx),
    );

    // 切换到「整周」总览 -> 同时展示周三与周六新番与「今日放送」分栏
    await tester.tap(find.byKey(const ValueKey('weekday_0')));
    await tester.pumpAndSettle();
    expect(find.text('今日放送'), findsOneWidget);
    expect(find.text('想看'), findsOneWidget);
    expect(find.text('周六热门新番'), findsOneWidget);

    // 按收藏状态筛选「想看」
    await tester.tap(
      find.byKey(const ValueKey('season_collection_filter_button')),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.ancestor(
        of: find.text('想看'),
        matching: find.byWidgetPredicate((w) => w is CheckedPopupMenuItem),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('周六热门新番'), findsOneWidget);
    expect(find.text('周三入库新番'), findsNothing);

    // 切回「全部状态」
    await tester.tap(
      find.byKey(const ValueKey('season_collection_filter_button')),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.ancestor(
        of: find.text('全部状态'),
        matching: find.byWidgetPredicate((w) => w is CheckedPopupMenuItem),
      ),
    );
    await tester.pumpAndSettle();

    // 切换单日聚焦至周六
    await tester.tap(find.byKey(const ValueKey('weekday_6')));
    await tester.pumpAndSettle();
    expect(find.text('周六热门新番'), findsOneWidget);
    expect(find.text('周三入库新番'), findsNothing);

    // 切回整周并开启「仅看本地」
    await tester.tap(find.byKey(const ValueKey('weekday_0')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('仅看本地'));
    await tester.pumpAndSettle();
    expect(find.text('周三入库新番'), findsOneWidget);
    expect(find.text('周六热门新番'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('季度索引支持切换年份与 1/4/7/10 四季、分页加载及点击卡片进入番剧详情',
      (tester) async {
    final repo = _FakeSeasonRepository();
    await _mountSeasonApp(tester, repo: repo);

    // 切换到「季度索引」模式（默认定位当季 2026 年 4 月春番）
    await tester.tap(find.text('季度索引'));
    await tester.pumpAndSettle();
    expect(find.text('2026 年 4月春番代表作'), findsOneWidget);

    // 点击 10月 · 秋番 胶囊切换季度
    await tester.tap(find.byKey(const ValueKey('cour_autumn')));
    await tester.pumpAndSettle();
    expect(find.text('2026 年 10月秋番代表作'), findsOneWidget);

    // 打开年份选择器切换到 2024 年，并选择 4月 · 春番
    await tester.tap(find.byKey(const ValueKey('season_year_picker_button')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('2024'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('cour_spring')));
    await tester.pumpAndSettle();

    expect(find.text('少女乐队的呐喊'), findsOneWidget);
    expect(find.text('加载更多（已显示 1 / 2 部）'), findsOneWidget);

    // 触发增量分页加载第 2 页
    await tester.tap(find.byKey(const ValueKey('archive_load_more_button')));
    await tester.pumpAndSettle();
    expect(find.text('吹响吧！上低音号 第三季'), findsOneWidget);
    expect(find.text('已加载该季度全部 2 部番剧'), findsOneWidget);

    // 点击新番海报进入番剧详情页并正常返回
    await tester.tap(find.byKey(const ValueKey('arc_431767')));
    await tester.pumpAndSettle();
    expect(find.text('摇滚少女乐队物语'), findsOneWidget);

    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();
    expect(find.text('吹响吧！上低音号 第三季'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('窄窗自适应底部导航包含新番入口且网络异常可重试恢复', (tester) async {
    final repo = _FakeSeasonRepository()..offline = true;
    await _mountSeasonApp(tester, repo: repo, width: 390);

    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.text('暂时无法拉取 Bangumi 每日放送表'), findsOneWidget);

    repo.offline = false;
    await tester.tap(find.text('重新加载'));
    await tester.pumpAndSettle();
    expect(find.text('周三入库新番'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('开启无障碍语义树追踪时切换每日放送与季度索引零异常', (tester) async {
    final semantics = tester.ensureSemantics();
    try {
      final repo = _FakeSeasonRepository();
      await _mountSeasonApp(tester, repo: repo);
      await tester.tap(find.text('季度索引'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('每日放送'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    } finally {
      semantics.dispose();
    }
  });
}
