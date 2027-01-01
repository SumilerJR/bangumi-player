import 'dart:convert';
import 'dart:io';

import 'package:bangumi_player/core/database/app_database.dart';
import 'package:bangumi_player/features/bangumi/presentation/collection_providers.dart';
import 'package:bangumi_player/features/library/data/local_anime_index.dart';
import 'package:bangumi_player/features/search/data/bangumi_search_repository.dart';
import 'package:bangumi_player/features/search/domain/anime_search_models.dart';
import 'package:bangumi_player/features/search/presentation/search_controller.dart';
import 'package:bangumi_player/features/search/presentation/search_page.dart';
import 'package:bangumi_player/features/season/domain/anime_season.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/desktop_drop.dart';

class _MockAdapter implements HttpClientAdapter {
  _MockAdapter(this.handler);

  final ResponseBody Function(RequestOptions options) handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    return handler(options);
  }

  @override
  void close({bool force = false}) {}
}

class _FakeSearchRepository implements AnimeSearchRepository {
  _FakeSearchRepository(this.onSearch);

  final Future<AnimeSearchPage> Function(
    AnimeSearchQuery query,
    int offset,
    int limit,
  ) onSearch;

  @override
  Future<AnimeSearchPage> searchSubjects(
    AnimeSearchQuery query, {
    int offset = 0,
    int limit = 24,
  }) {
    return onSearch(query, offset, limit);
  }
}

class _InMemoryHistoryStore extends SearchHistoryStore {
  _InMemoryHistoryStore(List<String> initial) : _items = List.of(initial);

  List<String> _items;

  @override
  Future<List<String>> load() async => List.unmodifiable(_items);

  @override
  Future<List<String>> add(String rawTerm) async {
    final term = rawTerm.trim();
    if (term.isEmpty) return List.unmodifiable(_items);
    _items = [
      term,
      for (final item in _items)
        if (item.toLowerCase() != term.toLowerCase()) item,
    ];
    return List.unmodifiable(_items);
  }

  @override
  Future<List<String>> remove(String term) async {
    _items = _items.where((i) => i != term).toList();
    return List.unmodifiable(_items);
  }

  @override
  Future<void> clear() async {
    _items = [];
  }
}

void main() {
  setUpDesktopDropForTests();

  group('Bangumi 全局搜索领域与仓库层', () {
    test('parseDirectBangumiSubjectId 精准识别纯数字 ID 与各类官网条目链接', () {
      expect(parseDirectBangumiSubjectId('424883'), 424883);
      expect(parseDirectBangumiSubjectId('#424883'), 424883);
      expect(
        parseDirectBangumiSubjectId('https://bgm.tv/subject/424883'),
        424883,
      );
      expect(
        parseDirectBangumiSubjectId('https://bangumi.tv/subject/10440/ep'),
        10440,
      );
      expect(parseDirectBangumiSubjectId('chii.in/subject/9717?foo=1'), 9717);
      expect(parseDirectBangumiSubjectId('凉宫春日的忧郁'), isNull);
      expect(parseDirectBangumiSubjectId('https://example.com/subject/123'), isNull);
    });

    test('BangumiSearchRepository 支持关键词分页、年份载体过滤、拒绝路径及 ID 直达', () async {
      final capturedRequests = <RequestOptions>[];
      final dio = Dio(BaseOptions(baseUrl: 'https://api.bgm.tv'))
        ..httpClientAdapter = _MockAdapter((options) {
          capturedRequests.add(options);
          if (options.path == '/v0/subjects/424883') {
            return ResponseBody.fromString(
              jsonEncode({
                'id': 424883,
                'type': 2,
                'name': '葬送のフリーレン',
                'name_cn': '葬送的芙莉莲',
                'date': '2023-09-29',
                'eps': 28,
                'rating': {'score': 8.6, 'total': 21000, 'rank': 12},
              }),
              200,
              headers: {
                Headers.contentTypeHeader: ['application/json'],
              },
            );
          }
          if (options.path == '/v0/subjects/99999') {
            return ResponseBody.fromString(
              jsonEncode({'id': 99999, 'type': 1, 'name': '某漫画'}),
              200,
              headers: {
                Headers.contentTypeHeader: ['application/json'],
              },
            );
          }
          return ResponseBody.fromString(
            jsonEncode({
              'total': 2,
              'data': [
                {
                  'id': 328609,
                  'type': 2,
                  'name': 'ぼっち・ざ・ろっく！',
                  'name_cn': '孤独摇滚！',
                  'date': '2022-10-08',
                  'eps': 12,
                  'rating': {'score': 8.4, 'total': 32000, 'rank': 45},
                },
              ],
            }),
            200,
            headers: {
              Headers.contentTypeHeader: ['application/json'],
            },
          );
        });

      final repo = BangumiSearchRepository(dio);

      // 1. 常规搜索（带排序、载体与年份）
      final page = await repo.searchSubjects(
        const AnimeSearchQuery(
          keyword: '孤独摇滚',
          sort: AnimeSearchSort.score,
          format: SeasonMediaFormat.tv,
          year: 2022,
        ),
        offset: 0,
        limit: 24,
      );
      expect(page.items.length, 1);
      expect(page.items.first.title, '孤独摇滚！');
      expect(page.total, 2);
      final reqBody = capturedRequests.last.data as Map<String, dynamic>;
      expect(reqBody['keyword'], '孤独摇滚');
      expect(reqBody['sort'], 'score');
      final filter = reqBody['filter'] as Map<String, dynamic>;
      expect(filter['type'], [2]);
      expect(filter['meta_tags'], ['TV']);
      expect(filter['air_date'], ['>=2022-01-01', '<2023-01-01']);
      expect(filter['rank'], ['>0']);

      // 2. 粘贴链接直达
      final direct = await repo.searchSubjects(
        const AnimeSearchQuery(keyword: 'https://bgm.tv/subject/424883'),
      );
      expect(direct.isDirectSubjectLookup, isTrue);
      expect(direct.items.single.subjectId, 424883);
      expect(direct.items.single.title, '葬送的芙莉莲');

      // 3. 非动画分类 ID 明确提示
      expect(
        () => repo.searchSubjects(const AnimeSearchQuery(keyword: '99999')),
        throwsA(isA<FormatException>()),
      );

      // 4. 拦截本地文件路径防止误发给远端
      expect(
        () => repo.searchSubjects(
          const AnimeSearchQuery(keyword: '/Users/demo/anime/ep01.mkv'),
        ),
        throwsA(isA<FormatException>()),
      );
    });

    test('BangumiSearchRepository 按排名/评分搜索优先过滤 rank>0，无上榜结果时回退；热度与相关度不附加',
        () async {
      final recorded = <Map<String, dynamic>>[];
      final dio = Dio(BaseOptions(baseUrl: 'https://api.bgm.tv'))
        ..httpClientAdapter = _MockAdapter((options) {
          final body = Map<String, dynamic>.from(options.data as Map);
          recorded.add(body);
          final filter = body['filter'] as Map;
          if (filter['rank'] != null) {
            return ResponseBody.fromString(
              jsonEncode({'total': 0, 'data': const <Object>[]}),
              200,
              headers: {
                Headers.contentTypeHeader: ['application/json'],
              },
            );
          }
          return ResponseBody.fromString(
            jsonEncode({
              'total': 1,
              'data': [
                {
                  'id': 433671,
                  'type': 2,
                  'name': '전자오락수호대',
                  'name_cn': '电子游戏守护队',
                  'rating': {'score': 10.0, 'total': 1, 'rank': 0},
                },
              ],
            }),
            200,
            headers: {
              Headers.contentTypeHeader: ['application/json'],
            },
          );
        });

      final repo = BangumiSearchRepository(dio);

      final rankedFallback = await repo.searchSubjects(
        const AnimeSearchQuery(
          keyword: '电子游戏守护队',
          sort: AnimeSearchSort.rank,
        ),
      );
      expect(rankedFallback.items.single.subjectId, 433671);
      expect(recorded, hasLength(2));
      expect((recorded[0]['filter'] as Map)['rank'], ['>0']);
      expect((recorded[1]['filter'] as Map).containsKey('rank'), isFalse);

      recorded.clear();
      await repo.searchSubjects(
        const AnimeSearchQuery(
          keyword: '电子游戏守护队',
          sort: AnimeSearchSort.heat,
        ),
      );
      expect(recorded, hasLength(1));
      expect((recorded.single['filter'] as Map).containsKey('rank'), isFalse);
    });

    test('SearchHistoryStore 支持去重、置顶、删除与上限裁剪持久化', () async {
      final tempDir = await Directory.systemTemp.createTemp('search_hist_');
      addTearDown(() async {
        if (tempDir.existsSync()) await tempDir.delete(recursive: true);
      });

      final store = SearchHistoryStore(supportDirProvider: () async => tempDir);
      expect(await store.load(), isEmpty);

      await store.add('孤独摇滚');
      await store.add('凉宫春日');
      await store.add('孤独摇滚'); // 重复项置顶去重
      expect(await store.load(), ['孤独摇滚', '凉宫春日']);

      for (var i = 1; i <= 15; i++) {
        await store.add('番剧$i');
      }
      final capped = await store.load();
      expect(capped.length, SearchHistoryStore.maxEntries);
      expect(capped.first, '番剧15');

      await store.remove('番剧15');
      expect((await store.load()).first, '番剧14');

      await store.clear();
      expect(await store.load(), isEmpty);
    });
  });

  group('SearchPage 界面交互', () {
    testWidgets('展示最近搜索历史胶囊，提交关键词后展示结果卡片与收藏徽标', (tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(1280, 760);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = _InMemoryHistoryStore(const ['命运石之门']);

      final fakeRepo = _FakeSearchRepository((query, offset, limit) async {
        return const AnimeSearchPage(
          items: [
            SeasonalAnimeItem(
              subjectId: 10380,
              title: '命运石之门',
              originalTitle: 'STEINS;GATE',
              airDate: '2011-04-05',
              totalEpisodes: 24,
              score: 8.8,
              rank: 3,
              doingCount: 1500,
            ),
          ],
          total: 1,
          offset: 0,
          limit: 24,
          rawCount: 1,
        );
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            animeSearchRepositoryProvider.overrideWithValue(fakeRepo),
            searchHistoryStoreProvider.overrideWithValue(store),
            localAnimeIndexProvider.overrideWith(
              (ref) => Stream.value(const <int, List<LocalMediaFile>>{}),
            ),
            accountAllCollectionsSyncProvider.overrideWith(
              (ref) async => const <int, int>{10380: 2},
            ),
            localStoredSubjectStatusesProvider.overrideWith(
              (ref) => Stream.value(const <int, int>{10380: 2}),
            ),
          ],
          child: const MaterialApp(home: SearchPage()),
        ),
      );
      await tester.pumpAndSettle();

      // 空态展示最近搜索历史胶囊
      expect(find.text('最近搜索'), findsOneWidget);
      expect(find.text('命运石之门'), findsOneWidget);

      // 点击历史胶囊直接触发检索
      await tester.tap(find.text('命运石之门'));
      await tester.pumpAndSettle();

      expect(find.textContaining('共找到约 1 部动画'), findsOneWidget);
      expect(find.text('命运石之门'), findsWidgets);
      expect(find.text('看过'), findsOneWidget);
      expect(find.text('8.8'), findsOneWidget);
    });
  });
}
