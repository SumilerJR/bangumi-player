import 'dart:convert';
import 'dart:typed_data';

import 'package:bangumi_player/features/bangumi/domain/bangumi_models.dart';
import 'package:bangumi_player/features/season/data/bangumi_season_repository.dart';
import 'package:bangumi_player/features/season/domain/anime_season.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

class _RecordingAdapter implements HttpClientAdapter {
  _RecordingAdapter(this._handler);

  final ResponseBody Function(RequestOptions options) _handler;
  RequestOptions? lastOptions;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    lastOptions = options;
    return _handler(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _jsonResponse(Object payload, {int statusCode = 200}) {
  return ResponseBody.fromString(
    jsonEncode(payload),
    statusCode,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    },
  );
}

void main() {
  group('AnimeSeason 季度推算与日期区间', () {
    test('按月份准确映射 1/4/7/10 四大新番季并支持跨年步进', () {
      expect(
        AnimeSeason.fromDate(DateTime(2026, 1, 15)),
        const AnimeSeason(year: 2026, cour: AnimeCour.winter),
      );
      expect(
        AnimeSeason.fromDate(DateTime(2026, 5, 1)),
        const AnimeSeason(year: 2026, cour: AnimeCour.spring),
      );
      expect(
        AnimeSeason.fromDate(DateTime(2026, 8, 20)),
        const AnimeSeason(year: 2026, cour: AnimeCour.summer),
      );
      expect(
        AnimeSeason.fromDate(DateTime(2026, 12, 19)),
        const AnimeSeason(year: 2026, cour: AnimeCour.autumn),
      );

      const winter2024 = AnimeSeason(year: 2024, cour: AnimeCour.winter);
      expect(
        winter2024.previous(),
        const AnimeSeason(year: 2023, cour: AnimeCour.autumn),
      );
      expect(
        winter2024.previous().next(maxSupportedYear: 2027),
        winter2024,
      );
    });

    test('含季末先行与严格自然季度两种模式均保持四季严丝合缝、无重叠无断档', () {
      for (final includeEarly in [true, false]) {
        final seasons = [
          const AnimeSeason(year: 2024, cour: AnimeCour.winter),
          const AnimeSeason(year: 2024, cour: AnimeCour.spring),
          const AnimeSeason(year: 2024, cour: AnimeCour.summer),
          const AnimeSeason(year: 2024, cour: AnimeCour.autumn),
          const AnimeSeason(year: 2025, cour: AnimeCour.winter),
        ];

        for (var i = 0; i < seasons.length - 1; i++) {
          final (_, endCurrent) = seasons[i].airDateBounds(
            includeEarlyPremieres: includeEarly,
          );
          final (startNext, _) = seasons[i + 1].airDateBounds(
            includeEarlyPremieres: includeEarly,
          );
          expect(
            endCurrent,
            equals(startNext),
            reason: '相邻季度首尾边界必须精确衔接 (includeEarly=$includeEarly)',
          );
        }
      }

      const spring2024 = AnimeSeason(year: 2024, cour: AnimeCour.spring);
      expect(
        spring2024.toBangumiAirDateFilter(includeEarlyPremieres: true),
        ['>=2024-03-25', '<2024-06-25'],
      );
      expect(
        spring2024.toBangumiAirDateFilter(includeEarlyPremieres: false),
        ['>=2024-04-01', '<2024-07-01'],
      );
    });
  });

  group('BangumiSeasonRepository 数据解析与安全校验', () {
    test('fetchDailyCalendar 规范化周一至周日分组、过滤非动画并强制升级官方图床 HTTPS', () async {
      final adapter = _RecordingAdapter((options) {
        expect(options.path, '/calendar');
        expect(options.method, 'GET');
        return _jsonResponse([
          {
            'weekday': {'en': 'Mon', 'cn': '星期一', 'ja': '月耀日', 'id': 1},
            'items': [
              {
                'id': 431767,
                'type': 2,
                'name': 'ガールズバンドクライ',
                'name_cn': '少女乐队的呐喊',
                'air_date': '2024-04-05',
                'air_weekday': 1,
                'rating': {'total': 25000, 'score': 7.6},
                'images': {
                  'common':
                      'http://lain.bgm.tv/pic/cover/c/75/c1/431767_bX7FZ.jpg',
                },
                'collection': {'doing': 5372},
              },
              // 同日重复条目应自动去重
              {
                'id': 431767,
                'type': 2,
                'name': '重复条目',
              },
              // 非动画条目（如三次元 type=6）应过滤
              {
                'id': 999999,
                'type': 6,
                'name': '三次元剧集',
              },
            ],
          },
          {
            'weekday': {'en': 'Sat', 'cn': '星期六', 'ja': '土曜日', 'id': 6},
            'items': [
              {
                'id': 425909,
                'type': 2,
                'name': '夜のクラゲは泳げない',
                'name_cn': '夜晚的水母不会游泳',
                'images': {
                  // 非官方外站域名封面应被安全拦截置空
                  'common': 'https://untrusted.example.com/poster.jpg',
                },
              },
            ],
          },
        ]);
      });

      final dio = Dio(BaseOptions(baseUrl: 'https://api.bgm.tv'))
        ..httpClientAdapter = adapter;
      final repo = BangumiSeasonRepository(dio);

      final schedule = await repo.fetchDailyCalendar();
      expect(schedule.days, hasLength(7));
      expect(schedule.totalUniqueSubjects, 2);

      final monday = schedule.groupOf(1);
      expect(monday.jaLabel, '月曜');
      expect(monday.items, hasLength(1));
      expect(monday.items.first.title, '少女乐队的呐喊');
      expect(
        monday.items.first.coverUrl,
        'https://lain.bgm.tv/r/800/pic/cover/l/75/c1/431767_bX7FZ.jpg',
      );
      expect(monday.items.first.doingCount, 5372);

      final saturday = schedule.groupOf(6);
      expect(saturday.items, hasLength(1));
      expect(saturday.items.first.coverUrl, isNull);
    });

    test('fetchSeasonArchive 正确构造季度过滤请求体并拦截磁盘路径关键词', () async {
      final adapter = _RecordingAdapter((options) {
        expect(options.path, '/v0/search/subjects');
        expect(options.method, 'POST');
        expect(options.queryParameters, {'limit': 24, 'offset': 24});
        expect(options.data, {
          'keyword': '乐队',
          'sort': 'rank',
          'filter': {
            'type': [2],
            'air_date': ['>=2024-03-25', '<2024-06-25'],
            'nsfw': false,
            'meta_tags': ['TV'],
            'rank': ['>0'],
          },
        });
        return _jsonResponse({
          'total': 50,
          'limit': 24,
          'offset': 24,
          'data': [
            {
              'id': 431767,
              'type': 2,
              'name': 'ガールズバンドクライ',
              'name_cn': '少女乐队的呐喊',
              'date': '2024-04-05',
              'platform': 'TV',
              'eps': 13,
              'rating': {'rank': 672, 'total': 25389, 'score': 7.6},
              'collection': {'doing': 5372, 'wish': 4009, 'collect': 39526},
              'meta_tags': ['TV', '日本', '原创', '音乐', '2024年4月'],
              'images': {
                'common':
                    'https://lain.bgm.tv/r/400/pic/cover/l/75/c1/431767_bX7FZ.jpg',
              },
            },
          ],
        });
      });

      final dio = Dio(BaseOptions(baseUrl: 'https://api.bgm.tv'))
        ..httpClientAdapter = adapter;
      final repo = BangumiSeasonRepository(dio);

      final page = await repo.fetchSeasonArchive(
        const SeasonArchiveQuery(
          season: AnimeSeason(year: 2024, cour: AnimeCour.spring),
          sort: SeasonSortOrder.rank,
          format: SeasonMediaFormat.tv,
          includeEarlyPremieres: true,
          keyword: ' 乐队 ',
        ),
        offset: 24,
        limit: 24,
      );

      expect(page.total, 50);
      expect(page.hasMore, isTrue);
      expect(page.items, hasLength(1));
      final item = page.items.first;
      expect(item.rank, 672);
      expect(item.totalEpisodes, 13);
      expect(item.tags, ['原创', '音乐']);

      await expectLater(
        repo.fetchSeasonArchive(
          const SeasonArchiveQuery(
            season: AnimeSeason(year: 2024, cour: AnimeCour.spring),
            keyword: '/Users/demo/Movies/01.mkv',
          ),
        ),
        throwsA(isA<FormatException>()),
      );
    });

    test('按评分排序附加 rank>0 过滤，按热度不附加；全季无上榜条目时自动回退', () async {
      final recorded = <Map<String, dynamic>>[];
      final adapter = _RecordingAdapter((options) {
        final body = Map<String, dynamic>.from(options.data as Map);
        recorded.add(body);
        final filter = body['filter'] as Map;
        if (filter['rank'] != null) {
          // 模拟尚未开播的未来季度没有任何上榜条目
          return _jsonResponse({'total': 0, 'data': const <Object>[]});
        }
        return _jsonResponse({
          'total': 1,
          'data': [
            {
              'id': 700001,
              'type': 2,
              'name': 'Future Anime',
              'name_cn': '未来新番',
              'date': '2027-07-02',
              'rating': {'rank': 0, 'total': 1, 'score': 9.0},
            },
          ],
        });
      });

      final dio = Dio(BaseOptions(baseUrl: 'https://api.bgm.tv'))
        ..httpClientAdapter = adapter;
      final repo = BangumiSeasonRepository(dio);

      final fallbackPage = await repo.fetchSeasonArchive(
        const SeasonArchiveQuery(
          season: AnimeSeason(year: 2027, cour: AnimeCour.summer),
          sort: SeasonSortOrder.score,
        ),
      );
      expect(fallbackPage.items.single.title, '未来新番');
      expect(recorded, hasLength(2));
      expect((recorded[0]['filter'] as Map)['rank'], ['>0']);
      expect((recorded[1]['filter'] as Map).containsKey('rank'), isFalse);

      recorded.clear();
      await repo.fetchSeasonArchive(
        const SeasonArchiveQuery(
          season: AnimeSeason(year: 2027, cour: AnimeCour.summer),
          sort: SeasonSortOrder.heat,
        ),
      );
      expect(recorded, hasLength(1));
      expect((recorded.single['filter'] as Map).containsKey('rank'), isFalse);
    });

    test('p1 季度内关键词按排名检索同样附加 rank>0 并支持零结果回退', () async {
      final recorded = <Map<String, dynamic>>[];
      final adapter = _RecordingAdapter((options) {
        expect(options.path, '/p1/search/subjects');
        final body = Map<String, dynamic>.from(options.data as Map);
        recorded.add(body);
        final filter = body['filter'] as Map;
        if (filter['rank'] != null) {
          return _jsonResponse({'total': 0, 'data': const <Object>[]});
        }
        return _jsonResponse({
          'total': 1,
          'data': [
            {
              'id': 700002,
              'type': 2,
              'name': 'Unranked P1',
              'nameCN': '未上榜新作',
            },
          ],
        });
      });

      final dio = Dio(BaseOptions(baseUrl: 'https://next.bgm.tv'))
        ..httpClientAdapter = adapter;
      final repo = BangumiSeasonRepository(dio, apiMode: BangumiApiMode.p1);

      final page = await repo.fetchSeasonArchive(
        const SeasonArchiveQuery(
          season: AnimeSeason(year: 2026, cour: AnimeCour.autumn),
          sort: SeasonSortOrder.rank,
          keyword: '未上榜',
        ),
      );
      expect(page.items.single.title, '未上榜新作');
      expect(recorded, hasLength(2));
      expect((recorded[0]['filter'] as Map)['rank'], ['>0']);
      expect((recorded[1]['filter'] as Map).containsKey('rank'), isFalse);
    });
  });
}
