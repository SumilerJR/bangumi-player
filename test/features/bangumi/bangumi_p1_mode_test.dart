import 'dart:io';

import 'package:bangumi_player/features/bangumi/data/bangumi_api_service.dart';
import 'package:bangumi_player/features/bangumi/data/bangumi_collection_service.dart';
import 'package:bangumi_player/features/bangumi/data/bangumi_subject_detail_service.dart';
import 'package:bangumi_player/features/bangumi/domain/bangumi_models.dart';
import 'package:bangumi_player/features/bangumi/domain/bangumi_subject_detail.dart';
import 'package:bangumi_player/features/bangumi/presentation/collection_page.dart';
import 'package:bangumi_player/features/bangumi/presentation/collection_providers.dart';
import 'package:bangumi_player/features/library/data/local_anime_index.dart';
import 'package:bangumi_player/features/search/data/bangumi_search_repository.dart';
import 'package:bangumi_player/features/search/domain/anime_search_models.dart';
import 'package:bangumi_player/features/season/data/bangumi_season_repository.dart';
import 'package:bangumi_player/features/season/domain/anime_season.dart';
import 'package:bangumi_player/features/settings/data/settings_repository.dart';
import 'package:bangumi_player/features/settings/presentation/settings_controller.dart';
import 'package:bangumi_player/features/settings/presentation/settings_page.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/desktop_drop.dart';

class _StubSettingsRepo extends Fake implements SettingsRepository {
  _StubSettingsRepo({
    this.token = '',
    this.apiMode = BangumiApiMode.v0,
  });

  String token;
  BangumiApiMode apiMode;
  BangumiSettingsConfig? savedConfig;

  @override
  Future<String> loadBangumiToken() async => token;

  @override
  Future<BangumiSettingsConfig> loadBangumiConfig() async {
    return BangumiSettingsConfig(
      personalAccessToken: token,
      apiMode: apiMode,
    );
  }

  @override
  Future<void> saveBangumiConfig(BangumiSettingsConfig config) async {
    savedConfig = config;
    token = config.personalAccessToken;
    apiMode = config.apiMode;
  }
}

class _NullAccount extends CollectionAccount {
  @override
  Future<String?> build() async => null;
}

void main() {
  setUpDesktopDropForTests();

  group('Next API (p1) 协议全模块适配', () {
    test('BangumiApiService 在 p1 模式下全量走 /p1 路径并兼容驼峰字段', () async {
      final dio = Dio();
      addTearDown(() => dio.close(force: true));

      final requests = <({String method, String path, Object? data})>[];
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            requests.add((
              method: options.method,
              path: options.path,
              data: options.data,
            ));
            if (options.method == 'GET' && options.path == '/p1/me') {
              handler.resolve(
                Response<Map<String, dynamic>>(
                  requestOptions: options,
                  data: {'id': 7, 'username': 'p1user', 'nickname': 'P1 昵称'},
                ),
              );
              return;
            }
            if (options.method == 'GET' &&
                options.path == '/p1/subjects/630160') {
              handler.resolve(
                Response<Map<String, dynamic>>(
                  requestOptions: options,
                  data: {
                    'id': 630160,
                    'name': 'ダークサモナーとデキている',
                    'nameCN': '黑暗召唤师在地下恋爱中',
                    'eps': 12,
                    'airtime': {'date': '2026-10-04'},
                    'interest': {'type': BangumiCollectionType.doing},
                  },
                ),
              );
              return;
            }
            if (options.method == 'POST' &&
                options.path == '/p1/search/subjects') {
              handler.resolve(
                Response<Map<String, dynamic>>(
                  requestOptions: options,
                  data: {
                    'total': 1,
                    'data': [
                      {
                        'id': 630160,
                        'type': 2,
                        'name': 'ダークサモナーとデキている',
                        'nameCN': '黑暗召唤师在地下恋爱中',
                      },
                    ],
                  },
                ),
              );
              return;
            }
            if (options.method == 'GET' &&
                options.path == '/p1/subjects/630160/episodes') {
              handler.resolve(
                Response<Map<String, dynamic>>(
                  requestOptions: options,
                  data: {
                    'total': 2,
                    'data': [
                      {
                        'id': 1751629,
                        'subjectID': 630160,
                        'type': 0,
                        'sort': 1,
                        'name': 'EP1',
                        'nameCN': '第1话',
                      },
                      {
                        'id': 1751630,
                        'subjectID': 630160,
                        'type': 1,
                        'sort': 1,
                        'name': 'SP1',
                        'nameCN': '特别篇',
                      },
                    ],
                  },
                ),
              );
              return;
            }
            if (options.method == 'PATCH' &&
                options.path == '/p1/collections/episodes/1751629') {
              handler.resolve(
                Response<void>(requestOptions: options, statusCode: 200),
              );
              return;
            }
            handler.reject(DioException(requestOptions: options));
          },
        ),
      );

      final api = BangumiApiService(dio, apiMode: BangumiApiMode.p1);
      final me = await api.getMe();
      expect(me.username, equals('p1user'));

      final subj = await api.getSubject(630160);
      expect(subj.displayTitle, equals('黑暗召唤师在地下恋爱中'));
      expect(subj.date, equals('2026-10-04'));

      final searched = await api.searchAnime('黑暗召唤师');
      expect(searched.single.id, equals(630160));

      final episodes = await api.getAllEpisodes(630160);
      expect(episodes, hasLength(2));
      expect(episodes.first.subjectId, equals(630160));
      expect(episodes.first.displayTitle, equals('第1话'));

      final colType = await api.getUserSubjectCollectionType(
        username: 'p1user',
        subjectId: 630160,
      );
      expect(colType, equals(BangumiCollectionType.doing));

      await api.markEpisodeWatched(1751629);
      expect(
        requests.every((r) => r.path.startsWith('/p1/')),
        isTrue,
      );
      expect(
        requests.any(
          (r) =>
              r.method == 'PATCH' &&
              r.path == '/p1/collections/episodes/1751629',
        ),
        isTrue,
      );
    });

    test('BangumiSubjectDetailService 在 p1 模式下完整解析详情并支持写入、看到本集与回退', () async {
      final publicDio = Dio();
      final authDio = Dio();
      addTearDown(() {
        publicDio.close(force: true);
        authDio.close(force: true);
      });

      final allCalls = <({String method, String path, Object? data})>[];

      void attach(Dio dio) {
        dio.interceptors.add(
          InterceptorsWrapper(
            onRequest: (options, handler) {
              allCalls.add((
                method: options.method,
                path: options.path,
                data: options.data,
              ));
              if (options.method == 'GET' &&
                  options.path == '/p1/subjects/630160') {
                handler.resolve(
                  Response<Map<String, dynamic>>(
                    requestOptions: options,
                    data: {
                      'id': 630160,
                      'type': 2,
                      'name': 'ダークサモナーとデキている',
                      'nameCN': '黑暗召唤师在地下恋爱中',
                      'eps': 3,
                      'summary': 'P1 详情简介',
                      'airtime': {'date': '2026-10-04'},
                      'platform': {'type': 'TV', 'typeCN': 'TV'},
                      'rating': {
                        'rank': 1234,
                        'score': 7.4,
                        'total': 500,
                        'count': [1, 2, 3, 4, 5, 6, 7, 8, 9, 10],
                      },
                      'collection': {
                        '1': 100,
                        '2': 200,
                        '3': 300,
                        '4': 40,
                        '5': 50,
                      },
                      'infobox': [
                        {
                          'key': '动画制作',
                          'values': [
                            {'v': 'Studio Test'},
                          ],
                        },
                      ],
                      'interest': {
                        'type': BangumiCollectionType.doing,
                        'rate': 8,
                        'epStatus': 1,
                        'comment': '很好看',
                      },
                    },
                  ),
                );
                return;
              }
              if (options.method == 'GET' &&
                  options.path == '/p1/subjects/630160/characters') {
                handler.resolve(
                  Response<Map<String, dynamic>>(
                    requestOptions: options,
                    data: {
                      'total': 1,
                      'data': [
                        {
                          'type': 1,
                          'character': {
                            'id': 214147,
                            'name': 'ロニ',
                            'nameCN': '罗尼',
                          },
                          'casts': [
                            {
                              'person': {'id': 1, 'name': '西山ユウキ'},
                            },
                          ],
                        },
                      ],
                    },
                  ),
                );
                return;
              }
              if (options.method == 'GET' &&
                  options.path == '/p1/subjects/630160/relations') {
                handler.resolve(
                  Response<Map<String, dynamic>>(
                    requestOptions: options,
                    data: {
                      'total': 1,
                      'data': [
                        {
                          'relation': {'cn': '书籍', 'jp': '原作'},
                          'subject': {
                            'id': 408495,
                            'type': 1,
                            'name': '原作',
                            'nameCN': '与暗黑召唤师秘密恋爱中',
                          },
                        },
                      ],
                    },
                  ),
                );
                return;
              }
              if (options.method == 'GET' &&
                  options.path == '/p1/subjects/630160/episodes') {
                handler.resolve(
                  Response<Map<String, dynamic>>(
                    requestOptions: options,
                    data: {
                      'total': 3,
                      'data': [
                        for (var i = 1; i <= 3; i++)
                          {
                            'id': 1751628 + i,
                            'subjectID': 630160,
                            'type': 0,
                            'sort': i,
                            'name': 'EP$i',
                            'nameCN': '第$i话',
                            'collection': {
                              'status': i == 1
                                  ? BangumiEpisodeStatus.watched
                                  : BangumiEpisodeStatus.none,
                            },
                          },
                      ],
                    },
                  ),
                );
                return;
              }
              handler.resolve(
                Response<Map<String, dynamic>>(
                  requestOptions: options,
                  data: const {},
                ),
              );
            },
          ),
        );
      }

      attach(publicDio);
      attach(authDio);

      final service = BangumiSubjectDetailService(
        publicDio: publicDio,
        authDio: authDio,
        settingsRepo: _StubSettingsRepo(token: 'pat_p1'),
        apiMode: BangumiApiMode.p1,
      );

      final bundle = await service.fetchBundle(630160);
      expect(bundle.subject.displayTitle, equals('黑暗召唤师在地下恋爱中'));
      expect(bundle.subject.platform, equals('TV'));
      expect(bundle.subject.rating.counts[10], equals(10));
      expect(bundle.subject.collectionStats.doing, equals(300));
      expect(bundle.subject.infobox.single.value, equals('Studio Test'));
      expect(bundle.userStatus?.collectionType, equals(BangumiCollectionType.doing));
      expect(bundle.userStatus?.rate, equals(8));
      expect(bundle.characters.single.name, equals('罗尼'));
      expect(bundle.characters.single.relation, equals('主角'));
      expect(bundle.characters.single.cvNames, equals(['西山ユウキ']));
      expect(bundle.relatedSubjects.single.relation, equals('书籍'));
      expect(bundle.watchedMainEpisodeCount, equals(1));

      // 修改收藏 -> PUT /p1/collections/subjects/630160
      await service.updateSubjectCollection(
        subjectId: 630160,
        collectionType: BangumiCollectionType.doing,
        rate: 9,
      );
      expect(
        allCalls.any(
          (c) =>
              c.method == 'PUT' && c.path == '/p1/collections/subjects/630160',
        ),
        isTrue,
      );

      // 看到本集 -> PATCH /p1/collections/episodes/1751631 {batch: true}
      await service.markWatchedUpTo(
        subjectId: 630160,
        mainEpisodes: bundle.mainEpisodes,
        targetSort: 3,
        currentCollectionType: BangumiCollectionType.doing,
      );
      expect(
        allCalls.any(
          (c) =>
              c.method == 'PATCH' &&
              c.path == '/p1/collections/episodes/1751631' &&
              c.data is Map &&
              (c.data as Map)['batch'] == true,
        ),
        isTrue,
      );

      // 手动回退进度 -> 逐集 PATCH type=0
      final allWatched = [
        for (final ep in bundle.mainEpisodes)
          ep.copyWith(userStatus: BangumiEpisodeStatus.watched),
      ];
      await service.setWatchedEpisodeCount(
        subjectId: 630160,
        mainEpisodes: allWatched,
        watchedCount: 1,
        currentCollectionType: BangumiCollectionType.doing,
      );
      expect(
        allCalls.where(
          (c) =>
              c.method == 'PATCH' &&
              c.path.startsWith('/p1/collections/episodes/') &&
              c.data is Map &&
              (c.data as Map)['type'] == BangumiEpisodeStatus.none,
        ),
        hasLength(2),
      );
      expect(allCalls.every((c) => c.path.startsWith('/p1/')), isTrue);
    });

    test('BangumiCollectionService 在 p1 模式下绝不走公开接口：无令牌抛异常，有令牌走 /p1/collections/subjects 并保全进度', () async {
      final dio = Dio();
      addTearDown(() => dio.close(force: true));

      final paths = <String>[];
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            paths.add(options.path);
            if (options.path == '/p1/collections/subjects') {
              handler.resolve(
                Response<Map<String, dynamic>>(
                  requestOptions: options,
                  data: {
                    'total': 1,
                    'data': [
                      {
                        'id': 630160,
                        'type': 2,
                        'name': 'ダークサモナーとデキている',
                        'nameCN': '黑暗召唤师在地下恋爱中',
                        'eps': 12,
                        'summary': '简介',
                        'airtime': {'date': '2026-10-04'},
                        'rating': {'score': 7.5},
                        'interest': {
                          'type': BangumiCollectionType.doing,
                          'epStatus': 4,
                        },
                      },
                    ],
                  },
                ),
              );
              return;
            }
            handler.reject(DioException(requestOptions: options));
          },
        ),
      );

      final settings = _StubSettingsRepo(token: '');
      final service = BangumiCollectionService(
        dio,
        apiMode: BangumiApiMode.p1,
        authDio: dio,
        settingsRepo: settings,
      );

      await expectLater(
        service.fetch('anyone', BangumiCollectionType.doing),
        throwsA(isA<BangumiTokenRequiredException>()),
      );
      expect(paths, isEmpty);

      settings.token = 'pat_valid';
      final items = await service.fetch('', BangumiCollectionType.doing);
      expect(paths, equals(['/p1/collections/subjects']));
      expect(items, hasLength(1));
      expect(items.single.title, equals('黑暗召唤师在地下恋爱中'));
      expect(items.single.watched, equals(4));
      expect(items.single.total, equals(12));
      expect(items.single.score, equals(7.5));
      expect(items.single.date, equals('2026-10-04'));
    });

    test('BangumiSeasonRepository 与 BangumiSearchRepository 在 p1 模式下走 /p1/calendar、/p1/subjects 与 /p1/search/subjects', () async {
      final dio = Dio();
      addTearDown(() => dio.close(force: true));

      final captured = <({String path, Map<String, dynamic> query, Object? data})>[];
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            captured.add((
              path: options.path,
              query: Map<String, dynamic>.from(options.queryParameters),
              data: options.data,
            ));
            if (options.path == '/p1/calendar') {
              handler.resolve(
                Response<Map<String, dynamic>>(
                  requestOptions: options,
                  data: {
                    '7': [
                      {
                        'watchers': 4307,
                        'subject': {
                          'id': 630160,
                          'type': 2,
                          'name': 'ダークサモナーとデキている',
                          'nameCN': '黑暗召唤师在地下恋爱中',
                          'info': '12话 / 2026年10月4日 / 测试监督',
                          'metaTags': ['TV', '日本', '奇幻'],
                          'rating': {'score': 7.5, 'total': 500, 'rank': 1200},
                          'platform': {'type': 'TV', 'typeCN': 'TV'},
                        },
                      },
                    ],
                  },
                ),
              );
              return;
            }
            if (options.path == '/p1/subjects') {
              handler.resolve(
                Response<Map<String, dynamic>>(
                  requestOptions: options,
                  data: {
                    'total': 2,
                    'data': [
                      {
                        'id': 630160,
                        'type': 2,
                        'name': 'ダークサモナーとデキている',
                        'nameCN': '黑暗召唤师在地下恋爱中',
                        'info': '12话 / 2026年10月4日 / 监督',
                        'metaTags': ['TV', '恋爱'],
                        'rating': {'score': 7.5, 'total': 500, 'rank': 1200},
                        'platform': {'type': 'TV', 'typeCN': 'TV'},
                      },
                    ],
                  },
                ),
              );
              return;
            }
            if (options.path == '/p1/search/subjects') {
              handler.resolve(
                Response<Map<String, dynamic>>(
                  requestOptions: options,
                  data: {
                    'total': 1,
                    'data': [
                      {
                        'id': 630160,
                        'type': 2,
                        'name': 'ダークサモナーとデキている',
                        'nameCN': '黑暗召唤师在地下恋爱中',
                        'info': '12话 / 2026年10月4日 / 监督',
                        'metaTags': ['TV', '恋爱'],
                        'rating': {'score': 7.5, 'total': 500, 'rank': 1200},
                        'platform': {'type': 'TV', 'typeCN': 'TV'},
                      },
                    ],
                  },
                ),
              );
              return;
            }
            if (options.path == '/p1/subjects/630160') {
              handler.resolve(
                Response<Map<String, dynamic>>(
                  requestOptions: options,
                  data: {
                    'id': 630160,
                    'type': 2,
                    'name': 'ダークサモナーとデキている',
                    'nameCN': '黑暗召唤师在地下恋爱中',
                    'eps': 12,
                    'airtime': {'date': '2026-10-04'},
                    'rating': {'score': 7.5, 'total': 500, 'rank': 1200},
                  },
                ),
              );
              return;
            }
            handler.reject(DioException(requestOptions: options));
          },
        ),
      );

      final seasonRepo = BangumiSeasonRepository(
        dio,
        apiMode: BangumiApiMode.p1,
      );
      final cal = await seasonRepo.fetchDailyCalendar();
      final sunday = cal.days.firstWhere((d) => d.weekday == 7);
      expect(sunday.items.single.title, equals('黑暗召唤师在地下恋爱中'));
      expect(sunday.items.single.doingCount, equals(4307));
      expect(sunday.items.single.totalEpisodes, equals(12));
      expect(sunday.items.single.airDate, equals('2026-10-04'));

      // 无关键词季度索引 -> 走 GET /p1/subjects?type=2&sort=trends&year=2026&month=10&cat=1&page=1
      final archive = await seasonRepo.fetchSeasonArchive(
        const SeasonArchiveQuery(
          season: AnimeSeason(year: 2026, cour: AnimeCour.autumn),
          format: SeasonMediaFormat.tv,
        ),
      );
      expect(archive.items.single.subjectId, equals(630160));
      expect(archive.hasMore, isTrue);
      expect(captured.last.path, equals('/p1/subjects'));
      expect(captured.last.query['year'], equals(2026));
      expect(captured.last.query['month'], equals(10));
      expect(captured.last.query['cat'], equals(1));
      expect(captured.last.query['sort'], equals('trends'));

      // 季度内关键词搜索 -> 走 POST /p1/search/subjects 并携带 tags: ["2026年10月"]
      final archiveKw = await seasonRepo.fetchSeasonArchive(
        const SeasonArchiveQuery(
          season: AnimeSeason(year: 2026, cour: AnimeCour.autumn),
          keyword: '黑暗召唤师',
        ),
      );
      expect(archiveKw.items.single.subjectId, equals(630160));
      final archiveKwFilter = (captured.last.data as Map)['filter'] as Map;
      expect(archiveKwFilter['tags'], equals(['2026年10月']));

      final searchRepo = BangumiSearchRepository(
        dio,
        apiMode: BangumiApiMode.p1,
      );
      final kwPage = await searchRepo.searchSubjects(
        const AnimeSearchQuery(keyword: '黑暗召唤师', year: 2026),
      );
      expect(kwPage.items.single.subjectId, equals(630160));
      final searchFilter = (captured.last.data as Map)['filter'] as Map;
      expect(searchFilter['tags'], equals(['2026年']));

      final directPage = await searchRepo.searchSubjects(
        const AnimeSearchQuery(keyword: '630160'),
      );
      expect(directPage.isDirectSubjectLookup, isTrue);
      expect(directPage.items.single.subjectId, equals(630160));
      expect(captured.every((c) => c.path.startsWith('/p1/')), isTrue);
    });

    testWidgets('p1 模式下追番页未配置 PAT 时直接提示并支持一键跳往设置页', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1280, 800);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final dio = Dio();
      addTearDown(() => dio.close(force: true));
      final settings = _StubSettingsRepo(token: '', apiMode: BangumiApiMode.p1);
      final collectionService = BangumiCollectionService(
        dio,
        apiMode: BangumiApiMode.p1,
        authDio: dio,
        settingsRepo: settings,
      );

      final router = GoRouter(
        initialLocation: '/',
        routes: [
          GoRoute(path: '/', builder: (_, _) => const CollectionPage()),
          GoRoute(
            path: '/settings',
            builder: (_, _) => const Scaffold(body: Center(child: Text('设置页落点'))),
          ),
        ],
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            initialBangumiApiModeProvider.overrideWithValue(BangumiApiMode.p1),
            settingsRepositoryProvider.overrideWithValue(settings),
            collectionServiceProvider.overrideWithValue(collectionService),
            collectionAccountProvider.overrideWith(_NullAccount.new),
            localAnimeIndexProvider.overrideWith((_) => Stream.value(const {})),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.text('Next API (p1) 模式查看追番列表需先配置 Bangumi 个人令牌 (PAT)'),
        findsOneWidget,
      );
      expect(find.text('前往设置填写令牌'), findsOneWidget);

      await tester.tap(find.text('前往设置填写令牌'));
      await tester.pumpAndSettle();
      expect(find.text('设置页落点'), findsOneWidget);
    });

    test('SettingsRepository 正确持久化并恢复 BangumiApiMode（默认 v0 -> 切换 p1 -> 读回 p1）', () async {
      final tempDir = Directory.systemTemp.createTempSync('bgm_mode_');
      addTearDown(() {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });
      final repo = SettingsRepository(
        supportDirProvider: () async => tempDir,
        useLocalFileOnly: true,
      );

      final initial = await repo.loadBangumiConfig();
      expect(initial.apiMode, equals(BangumiApiMode.v0));

      await repo.saveBangumiConfig(
        const BangumiSettingsConfig(
          personalAccessToken: 'pat_saved',
          syncThreshold: 0.9,
          apiMode: BangumiApiMode.p1,
        ),
      );

      final reloaded = await repo.loadBangumiConfig();
      expect(reloaded.apiMode, equals(BangumiApiMode.p1));
      expect(reloaded.personalAccessToken, equals('pat_saved'));
      expect(reloaded.syncThreshold, closeTo(0.9, 1e-6));
    });

    testWidgets('设置页可切换 Open API v0 / Next API p1 并持久化且实时更新全局模式', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1280, 900);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final repo = _StubSettingsRepo(token: 'pat_ui', apiMode: BangumiApiMode.v0);
      final container = ProviderContainer(
        overrides: [
          settingsRepositoryProvider.overrideWithValue(repo),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: SettingsPage()),
        ),
      );
      await tester.pumpAndSettle();

      expect(container.read(bangumiApiModeProvider), equals(BangumiApiMode.v0));

      final switchFinder = find.byKey(const ValueKey('bangumi_api_mode_switch'));
      await tester.scrollUntilVisible(
        switchFinder,
        240,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Next API p1'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 4));

      expect(container.read(bangumiApiModeProvider), equals(BangumiApiMode.p1));
      expect(repo.savedConfig?.apiMode, equals(BangumiApiMode.p1));

      // 验证设置页顶部 5 个分类 Tab 归属清晰并支持左右滑动切换
      expect(find.text('Bangumi'), findsOneWidget);
      expect(find.text('弹幕'), findsOneWidget);
      expect(find.text('播放与画质'), findsOneWidget);
      expect(find.text('快捷键'), findsOneWidget);
      expect(find.text('关于与更新'), findsOneWidget);

      await tester.tap(find.text('弹幕'));
      await tester.pumpAndSettle();
      expect(find.text('弹弹play 开放 API v2'), findsOneWidget);
      expect(find.text('弹幕文本与屏蔽规则'), findsOneWidget);

      await tester.tap(find.text('播放与画质'));
      await tester.pumpAndSettle();
      expect(find.text('播放体验与截图'), findsOneWidget);
      expect(find.text('隐藏控制栏时底部显示细进度条'), findsOneWidget);

      await tester.tap(find.text('快捷键'));
      await tester.pumpAndSettle();
      expect(find.text('全局导航'), findsOneWidget);
      expect(find.text('播放控制'), findsOneWidget);
    });
  });
}
