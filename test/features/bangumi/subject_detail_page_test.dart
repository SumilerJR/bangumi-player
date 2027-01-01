import 'dart:async';

import 'package:bangumi_player/core/database/app_database.dart';
import 'package:bangumi_player/features/bangumi/data/bangumi_api_service.dart';
import 'package:bangumi_player/features/bangumi/data/bangumi_collection_service.dart';
import 'package:bangumi_player/features/bangumi/data/bangumi_subject_detail_service.dart';
import 'package:bangumi_player/features/bangumi/domain/bangumi_models.dart';
import 'package:bangumi_player/features/bangumi/domain/bangumi_subject_detail.dart';
import 'package:bangumi_player/features/bangumi/presentation/collection_providers.dart';
import 'package:bangumi_player/features/bangumi/presentation/subject_detail_page.dart';
import 'package:bangumi_player/features/library/data/local_anime_index.dart';
import 'package:bangumi_player/features/settings/data/settings_repository.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _FakeSettingsRepo extends Fake implements SettingsRepository {
  _FakeSettingsRepo({required this.token});
  String token;

  @override
  Future<String> loadBangumiToken() async => token;
}

class _NullAccount extends CollectionAccount {
  @override
  Future<String?> build() async => null;
}

class _FixedAccount extends CollectionAccount {
  _FixedAccount(this.username);
  final String username;

  @override
  Future<String?> build() async => username;
}

void main() {
  testWidgets('渲染 Bangumi 番剧完整详情（评分分布、角色声优、制作档案、关联条目）并支持单集点格子与手动批量修改进度',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 900);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final publicDio = Dio();
    final authDio = Dio();
    addTearDown(() {
      publicDio.close(force: true);
      authDio.close(force: true);
    });

    final authCalls = <({String method, String path, Object? data})>[];

    publicDio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          if (options.path == '/v0/subjects/294993') {
            handler.resolve(
              Response<Map<String, dynamic>>(
                requestOptions: options,
                data: {
                  'id': 294993,
                  'name': '呪術廻戦',
                  'name_cn': '咒术回战',
                  'date': '2020-10-02',
                  'platform': 'TV',
                  'eps': 4,
                  'total_episodes': 4,
                  'summary': '少年虎杖悠仁吞下两面宿傩手指后踏入咒术高专的故事。',
                  'rating': {
                    'rank': 2264,
                    'total': 18073,
                    'score': 7.1,
                    'count': {'7': 8081, '8': 4775},
                  },
                  'collection': {
                    'wish': 2031,
                    'doing': 2328,
                    'collect': 32576,
                    'on_hold': 1056,
                    'dropped': 1026,
                  },
                  'tags': [
                    {'name': '战斗', 'count': 4163},
                    {'name': 'MAPPA', 'count': 3903},
                  ],
                  'infobox': [
                    {'key': '导演', 'value': '朴性厚'},
                    {'key': '动画制作', 'value': 'MAPPA'},
                  ],
                },
              ),
            );
            return;
          }
          if (options.path == '/v0/subjects/294993/characters') {
            handler.resolve(
              Response<List<dynamic>>(
                requestOptions: options,
                data: [
                  {
                    'id': 73336,
                    'name': '虎杖悠仁',
                    'relation': '主角',
                    'actors': [
                      {'name': '榎木淳弥'},
                    ],
                  },
                ],
              ),
            );
            return;
          }
          if (options.path == '/v0/subjects/294993/subjects') {
            handler.resolve(
              Response<List<dynamic>>(
                requestOptions: options,
                data: [
                  {
                    'id': 331559,
                    'type': 2,
                    'relation': '前传',
                    'name': '劇場版 呪術廻戦 0',
                    'name_cn': '剧场版 咒术回战 0',
                  },
                ],
              ),
            );
            return;
          }
          handler.reject(DioException(requestOptions: options));
        },
      ),
    );

    authDio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          authCalls.add((
            method: options.method,
            path: options.path,
            data: options.data,
          ));
          if (options.method == 'GET' && options.path == '/v0/me') {
            handler.resolve(
              Response<Map<String, dynamic>>(
                requestOptions: options,
                data: {
                  'id': 10001,
                  'username': 'tester',
                  'nickname': 'Tester',
                },
              ),
            );
            return;
          }
          if (options.method == 'GET' &&
              options.path == '/v0/users/tester/collections/294993') {
            handler.resolve(
              Response<Map<String, dynamic>>(
                requestOptions: options,
                data: {
                  'subject_id': 294993,
                  'subject_type': 2,
                  'type': BangumiCollectionType.doing,
                  'rate': 8,
                  'ep_status': 1,
                  'comment': '',
                },
              ),
            );
            return;
          }
          if (options.method == 'GET' &&
              options.path == '/v0/users/-/collections/294993/episodes') {
            handler.resolve(
              Response<Map<String, dynamic>>(
                requestOptions: options,
                data: {
                  'total': 3,
                  'data': [
                    for (var i = 1; i <= 4; i++)
                      {
                        'type': i == 1
                            ? BangumiEpisodeStatus.watched
                            : BangumiEpisodeStatus.none,
                        'updated_at': 0,
                        'episode': {
                          'id': 9000 + i,
                          'subject_id': 294993,
                          'type': 0,
                          'sort': i,
                          'name': 'EP$i 原名',
                          'name_cn': '第$i话中文名',
                          'airdate': '2020-10-0$i',
                          'duration': '24m',
                          'comment': 120 + i,
                        },
                      },
                  ],
                },
              ),
            );
            return;
          }
          // 所有写操作（PUT / PATCH / POST）返回 204 成功
          handler.resolve(
            Response<void>(requestOptions: options, statusCode: 204),
          );
        },
      ),
    );

    final detailService = BangumiSubjectDetailService(
      publicDio: publicDio,
      authDio: authDio,
      settingsRepo: _FakeSettingsRepo(token: 'pat_test_token'),
    );

    final localEp1 = LocalMediaFile(
      id: 1,
      filePath: '/Movies/Jujutsu Kaisen 01.mkv',
      fileName: 'Jujutsu Kaisen 01.mkv',
      fileSize: 1024,
      fileHash16mb: 'abc',
      durationMs: 1440000,
      lastPositionMs: 64000,
      bgmSubjectId: 294993,
      bgmEpisodeId: 9001,
      episodeSort: 1.0,
      matchSource: 'auto',
      bgmSynced: true,
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          publicBangumiDioProvider.overrideWithValue(publicDio),
          bangumiDioProvider.overrideWithValue(authDio),
          bangumiSubjectDetailServiceProvider.overrideWithValue(detailService),
          collectionAccountProvider.overrideWith(_NullAccount.new),
          localAnimeIndexProvider.overrideWith(
            (_) => Stream.value({
              294993: [localEp1],
            }),
          ),
        ],
        child: const MaterialApp(
          home: SubjectDetailPage(subjectId: 294993),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 1. 验证 Bangumi 详情全维度资讯展示
    expect(find.text('咒术回战'), findsWidgets);
    expect(find.text('呪術廻戦'), findsOneWidget);
    expect(find.text('Rank #2264'), findsOneWidget);
    expect(find.text('7.1'), findsOneWidget);
    expect(find.text('已看 1 / 4 话'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('剧场版 咒术回战 0'),
      220,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(find.text('虎杖悠仁'), findsOneWidget);
    expect(find.text('CV: 榎木淳弥'), findsOneWidget);
    expect(find.text('MAPPA'), findsOneWidget);
    expect(find.text('剧场版 咒术回战 0'), findsOneWidget);

    // 滚回顶部验证进度修改操作
    await tester.drag(find.byType(ListView).first, const Offset(0, 900));
    await tester.pumpAndSettle();

    // 2. 点击「看下一集」(+1)：应将 EP 02 (id=9002) 标记为看过，进度变为 2 / 4 话
    await tester.tap(find.text('看下一集'));
    await tester.pumpAndSettle();
    expect(
      authCalls.any(
        (c) =>
            c.method == 'PUT' &&
            c.path == '/v0/users/-/collections/-/episodes/9002',
      ),
      isTrue,
    );
    expect(find.text('已看 2 / 4 话'), findsOneWidget);

    // 3. 点击章节格子「04」-> 选择网页端同款「看到本集」批量更新至 4 / 4 话
    await tester.tap(find.text('04'));
    await tester.pumpAndSettle();
    expect(find.text('第4话中文名'), findsOneWidget);
    await tester.tap(find.text('看到本集'));
    await tester.pumpAndSettle();
    expect(
      authCalls.any(
        (c) =>
            c.method == 'PATCH' &&
            c.path == '/v0/users/-/collections/294993/episodes',
      ),
      isTrue,
    );
    expect(find.text('已看 4 / 4 话'), findsOneWidget);

    // 4. 点击「修改进度」手动输入数字 1，批量回退进度至 1 / 4 话
    await tester.tap(find.text('修改进度'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '1');
    await tester.tap(find.text('更新进度'));
    await tester.pumpAndSettle();
    expect(find.text('已看 1 / 4 话'), findsOneWidget);

    // 5. 切换整番收藏状态为「看过」
    await tester.tap(find.widgetWithText(ChoiceChip, '看过'));
    await tester.pumpAndSettle();
    expect(
      authCalls.any(
        (c) =>
            c.method == 'POST' &&
            c.path == '/v0/users/-/collections/294993',
      ),
      isTrue,
    );
  });

  testWidgets('未配置 Bangumi PAT 时点击修改进度弹出顶部樱花粉提示条，并在 3 秒后自动消失不滞留',
      (tester) async {
    final publicDio = Dio();
    final authDio = Dio();
    addTearDown(() {
      publicDio.close(force: true);
      authDio.close(force: true);
    });

    publicDio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          if (options.path == '/v0/subjects/294993') {
            handler.resolve(
              Response<Map<String, dynamic>>(
                requestOptions: options,
                data: {'id': 294993, 'name': '呪術廻戦', 'name_cn': '咒术回战'},
              ),
            );
            return;
          }
          if (options.path == '/v0/episodes') {
            handler.resolve(
              Response<Map<String, dynamic>>(
                requestOptions: options,
                data: {
                  'total': 1,
                  'data': [
                    {'id': 9001, 'type': 0, 'sort': 1, 'name': '両面宿儺'},
                  ],
                },
              ),
            );
            return;
          }
          handler.resolve(
            Response<List<dynamic>>(requestOptions: options, data: const []),
          );
        },
      ),
    );

    final detailService = BangumiSubjectDetailService(
      publicDio: publicDio,
      authDio: authDio,
      settingsRepo: _FakeSettingsRepo(token: ''),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          bangumiSubjectDetailServiceProvider.overrideWithValue(detailService),
          collectionAccountProvider.overrideWith(_NullAccount.new),
          localAnimeIndexProvider.overrideWith((_) => Stream.value(const {})),
        ],
        child: const MaterialApp(
          home: SubjectDetailPage(subjectId: 294993),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('修改进度'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(
      find.text('修改进度或收藏状态需先在「设置」中填写 Bangumi Personal Access Token'),
      findsOneWidget,
    );

    // 等待超过 3 秒，验证带「去设置」按钮的提示条会自动消失而不会一直停留在底部
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    expect(
      find.text('修改进度或收藏状态需先在「设置」中填写 Bangumi Personal Access Token'),
      findsNothing,
    );
  });

  testWidgets('整部番剧直接标记为「看过」而未逐集点格子时，详情页高亮看过状态并显示 14/14 全集已看',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 900);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final publicDio = Dio();
    final authDio = Dio();
    addTearDown(() {
      publicDio.close(force: true);
      authDio.close(force: true);
    });

    publicDio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          if (options.path == '/v0/subjects/500001') {
            handler.resolve(
              Response<Map<String, dynamic>>(
                requestOptions: options,
                data: {
                  'id': 500001,
                  'name': '無職転生Ⅲ ～異世界行ったら本気だす～',
                  'name_cn': '无职转生 第三季 ～到了异世界就拿出真本事～',
                  'date': '2026-07-04',
                  'platform': 'TV',
                  'eps': 14,
                  'total_episodes': 14,
                },
              ),
            );
            return;
          }
          handler.resolve(
            Response<List<dynamic>>(requestOptions: options, data: const []),
          );
        },
      ),
    );

    authDio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          // 严格禁止请求不存在的 GET /v0/users/-/collections/{subject_id}
          if (options.method == 'GET' &&
              options.path == '/v0/users/-/collections/500001') {
            handler.reject(
              DioException(
                requestOptions: options,
                response: Response(requestOptions: options, statusCode: 404),
              ),
            );
            return;
          }
          if (options.method == 'GET' && options.path == '/v0/me') {
            handler.resolve(
              Response<Map<String, dynamic>>(
                requestOptions: options,
                data: {'id': 888, 'username': 'sumiler'},
              ),
            );
            return;
          }
          if (options.method == 'GET' &&
              options.path == '/v0/users/sumiler/collections/500001') {
            handler.resolve(
              Response<Map<String, dynamic>>(
                requestOptions: options,
                data: {
                  'subject_id': 500001,
                  'subject_type': 2,
                  'type': BangumiCollectionType.collect,
                  'rate': 0,
                  'ep_status': 0,
                },
              ),
            );
            return;
          }
          if (options.method == 'GET' &&
              options.path == '/v0/users/-/collections/500001/episodes') {
            handler.resolve(
              Response<Map<String, dynamic>>(
                requestOptions: options,
                data: {
                  'total': 14,
                  'data': [
                    for (var i = 1; i <= 14; i++)
                      {
                        'type': BangumiEpisodeStatus.none,
                        'episode': {
                          'id': 6000 + i,
                          'subject_id': 500001,
                          'type': 0,
                          'sort': i,
                          'name': '第 $i 话',
                        },
                      },
                  ],
                },
              ),
            );
            return;
          }
          handler.resolve(
            Response<void>(requestOptions: options, statusCode: 204),
          );
        },
      ),
    );

    final detailService = BangumiSubjectDetailService(
      publicDio: publicDio,
      authDio: authDio,
      settingsRepo: _FakeSettingsRepo(token: 'pat_real_token'),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          bangumiSubjectDetailServiceProvider.overrideWithValue(detailService),
          collectionAccountProvider.overrideWith(_NullAccount.new),
          localAnimeIndexProvider.overrideWith((_) => Stream.value(const {})),
        ],
        child: const MaterialApp(
          home: SubjectDetailPage(subjectId: 500001),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final collectChip = tester.widget<ChoiceChip>(
      find.widgetWithText(ChoiceChip, '看过'),
    );
    expect(collectChip.selected, isTrue);
    expect(find.text('已看 14 / 14 话'), findsOneWidget);
  });

  test('收藏状态接口超时时，鉴权单集进度仍并行成功返回，且同一账号绝不重复请求公开收藏接口', () async {
    final publicDio = Dio();
    final authDio = Dio();
    addTearDown(() {
      publicDio.close(force: true);
      authDio.close(force: true);
    });

    final publicPaths = <String>[];
    final authPaths = <String>[];

    publicDio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          publicPaths.add(options.path);
          if (options.path == '/v0/subjects/630160') {
            handler.resolve(
              Response<Map<String, dynamic>>(
                requestOptions: options,
                data: {
                  'id': 630160,
                  'name': 'ダークサモナーとデキている',
                  'name_cn': '黑暗召唤师在地下恋爱中',
                  'eps': 12,
                  'rating': {'score': 7.5, 'total': 500, 'rank': 1200},
                },
              ),
            );
            return;
          }
          if (options.path == '/v0/subjects/630160/characters' ||
              options.path == '/v0/subjects/630160/subjects') {
            handler.resolve(
              Response<List<dynamic>>(requestOptions: options, data: const []),
            );
            return;
          }
          handler.reject(
            DioException(
              requestOptions: options,
              type: DioExceptionType.receiveTimeout,
            ),
          );
        },
      ),
    );

    authDio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          authPaths.add(options.path);
          if (options.path == '/v0/me') {
            handler.resolve(
              Response<Map<String, dynamic>>(
                requestOptions: options,
                data: {'id': 1, 'username': 'sumiler'},
              ),
            );
            return;
          }
          if (options.path == '/v0/users/sumiler/collections/630160') {
            // 模拟 Bangumi 收藏状态接口超时
            handler.reject(
              DioException(
                requestOptions: options,
                type: DioExceptionType.receiveTimeout,
              ),
            );
            return;
          }
          if (options.path == '/v0/users/-/collections/630160/episodes') {
            handler.resolve(
              Response<Map<String, dynamic>>(
                requestOptions: options,
                data: {
                  'total': 2,
                  'data': [
                    {
                      'type': BangumiEpisodeStatus.watched,
                      'episode': {
                        'id': 1751629,
                        'subject_id': 630160,
                        'type': 0,
                        'sort': 1,
                        'name': 'EP 1',
                      },
                    },
                    {
                      'type': BangumiEpisodeStatus.none,
                      'episode': {
                        'id': 1751630,
                        'subject_id': 630160,
                        'type': 0,
                        'sort': 2,
                        'name': 'EP 2',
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

    final service = BangumiSubjectDetailService(
      publicDio: publicDio,
      authDio: authDio,
      settingsRepo: _FakeSettingsRepo(token: 'pat_token'),
    );

    final bundle = await service.fetchBundle(
      630160,
      publicUsername: 'sumiler',
      fallbackCollectionType: BangumiCollectionType.doing,
    );

    expect(bundle.subject.displayTitle, equals('黑暗召唤师在地下恋爱中'));
    expect(bundle.subject.rating.score, equals(7.5));
    expect(bundle.episodes, hasLength(2));
    expect(bundle.watchedMainEpisodeCount, equals(1));
    expect(bundle.episodesLoadFailed, isFalse);
    expect(bundle.userStatus?.collectionType, equals(BangumiCollectionType.doing));

    // 同一用户名不向 publicDio 重复发公开收藏查询，且无需回退公开 /v0/episodes
    expect(publicPaths, isNot(contains('/v0/users/sumiler/collections/630160')));
    expect(publicPaths, isNot(contains('/v0/episodes')));
    expect(authPaths, contains('/v0/users/-/collections/630160/episodes'));
  });

  testWidgets('公开章节接口超时时不连坐丢弃番剧主体，展示评分/简介并在章节区显示重试提示条', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 900);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final publicDio = Dio();
    final authDio = Dio();
    addTearDown(() {
      publicDio.close(force: true);
      authDio.close(force: true);
    });

    publicDio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          if (options.path == '/v0/subjects/630160') {
            handler.resolve(
              Response<Map<String, dynamic>>(
                requestOptions: options,
                data: {
                  'id': 630160,
                  'name': 'ダークサモナーとデキている',
                  'name_cn': '黑暗召唤师在地下恋爱中',
                  'summary': '依然完整呈现的故事简介。',
                  'eps': 12,
                  'rating': {'score': 7.8, 'total': 400, 'rank': 999},
                },
              ),
            );
            return;
          }
          if (options.path == '/v0/episodes') {
            handler.reject(
              DioException(
                requestOptions: options,
                type: DioExceptionType.receiveTimeout,
              ),
            );
            return;
          }
          handler.resolve(
            Response<List<dynamic>>(requestOptions: options, data: const []),
          );
        },
      ),
    );

    final service = BangumiSubjectDetailService(
      publicDio: publicDio,
      authDio: authDio,
      settingsRepo: _FakeSettingsRepo(token: ''),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          bangumiSubjectDetailServiceProvider.overrideWithValue(service),
          collectionAccountProvider.overrideWith(_NullAccount.new),
          localAnimeIndexProvider.overrideWith((_) => Stream.value(const {})),
        ],
        child: const MaterialApp(home: SubjectDetailPage(subjectId: 630160)),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('7.8'), findsOneWidget);
    expect(find.text('依然完整呈现的故事简介。'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('subject_episodes_error_banner')),
      findsOneWidget,
    );
  });

  testWidgets('主体元数据加载失败时展示顶部错误提示条，点击重试后正常恢复', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 900);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final publicDio = Dio();
    final authDio = Dio();
    addTearDown(() {
      publicDio.close(force: true);
      authDio.close(force: true);
    });

    var attempt = 0;
    publicDio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          if (options.path == '/v0/subjects/630160') {
            attempt++;
            if (attempt == 1) {
              handler.reject(
                DioException(
                  requestOptions: options,
                  type: DioExceptionType.receiveTimeout,
                ),
              );
              return;
            }
            handler.resolve(
              Response<Map<String, dynamic>>(
                requestOptions: options,
                data: {
                  'id': 630160,
                  'name': 'Dark Summoner',
                  'name_cn': '黑暗召唤师在地下恋爱中',
                  'rating': {'score': 8.1, 'total': 500},
                },
              ),
            );
            return;
          }
          if (options.path == '/v0/episodes') {
            handler.resolve(
              Response<Map<String, dynamic>>(
                requestOptions: options,
                data: {'total': 0, 'data': const []},
              ),
            );
            return;
          }
          handler.resolve(
            Response<List<dynamic>>(requestOptions: options, data: const []),
          );
        },
      ),
    );

    final service = BangumiSubjectDetailService(
      publicDio: publicDio,
      authDio: authDio,
      settingsRepo: _FakeSettingsRepo(token: ''),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          bangumiSubjectDetailServiceProvider.overrideWithValue(service),
          collectionAccountProvider.overrideWith(_NullAccount.new),
          localAnimeIndexProvider.overrideWith((_) => Stream.value(const {})),
        ],
        child: const MaterialApp(home: SubjectDetailPage(subjectId: 630160)),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('subject_detail_error_banner')),
      findsOneWidget,
    );

    await tester.tap(
      find.descendant(
        of: find.byKey(const ValueKey('subject_detail_error_banner')),
        matching: find.text('重试'),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('subject_detail_error_banner')),
      findsNothing,
    );
    expect(find.text('8.1'), findsOneWidget);
  });

  test('点亮单集仅精准失效当前所属分类（不触发 5 分类雪崩），切换分类仅失效旧+新共 2 个分类', () async {
    final publicDio = Dio();
    final authDio = Dio();
    addTearDown(() {
      publicDio.close(force: true);
      authDio.close(force: true);
    });

    publicDio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          if (options.path == '/v0/subjects/294993') {
            handler.resolve(
              Response<Map<String, dynamic>>(
                requestOptions: options,
                data: {'id': 294993, 'name': 'JJK', 'eps': 2},
              ),
            );
            return;
          }
          handler.resolve(
            Response<List<dynamic>>(requestOptions: options, data: const []),
          );
        },
      ),
    );
    authDio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          if (options.method == 'GET' && options.path == '/v0/me') {
            handler.resolve(
              Response<Map<String, dynamic>>(
                requestOptions: options,
                data: {'id': 1, 'username': 'tester'},
              ),
            );
            return;
          }
          if (options.method == 'GET' &&
              options.path == '/v0/users/tester/collections/294993') {
            handler.resolve(
              Response<Map<String, dynamic>>(
                requestOptions: options,
                data: {'type': BangumiCollectionType.doing, 'ep_status': 0},
              ),
            );
            return;
          }
          if (options.method == 'GET' &&
              options.path == '/v0/users/-/collections/294993/episodes') {
            handler.resolve(
              Response<Map<String, dynamic>>(
                requestOptions: options,
                data: {
                  'total': 1,
                  'data': [
                    {
                      'type': BangumiEpisodeStatus.none,
                      'episode': {
                        'id': 9001,
                        'subject_id': 294993,
                        'type': 0,
                        'sort': 1,
                        'name': 'EP1',
                      },
                    },
                  ],
                },
              ),
            );
            return;
          }
          handler.resolve(
            Response<void>(requestOptions: options, statusCode: 204),
          );
        },
      ),
    );

    final builds = <int, int>{};
    final service = BangumiSubjectDetailService(
      publicDio: publicDio,
      authDio: authDio,
      settingsRepo: _FakeSettingsRepo(token: 'pat_tok'),
    );

    final container = ProviderContainer(
      overrides: [
        bangumiSubjectDetailServiceProvider.overrideWithValue(service),
        collectionAccountProvider.overrideWith(() => _FixedAccount('tester')),
        for (final type in BangumiCollectionType.allTypes)
          collectionsProvider(type).overrideWith((_) {
            builds[type] = (builds[type] ?? 0) + 1;
            return const <AnimeCollection>[];
          }),
      ],
    );
    addTearDown(container.dispose);

    // 监听三个分类与详情页
    final subs = [
      for (final type in [
        BangumiCollectionType.doing,
        BangumiCollectionType.collect,
        BangumiCollectionType.wish,
      ])
        container.listen(collectionsProvider(type), (_, _) {}),
      container.listen(subjectDetailProvider(294993), (_, _) {}),
    ];
    addTearDown(() {
      for (final s in subs) {
        s.close();
      }
    });

    await container.read(subjectDetailProvider(294993).future);
    for (final type in [
      BangumiCollectionType.doing,
      BangumiCollectionType.collect,
      BangumiCollectionType.wish,
    ]) {
      await container.read(collectionsProvider(type).future);
    }
    expect(builds[BangumiCollectionType.doing], equals(1));
    expect(builds[BangumiCollectionType.collect], equals(1));
    expect(builds[BangumiCollectionType.wish], equals(1));

    // 点亮单集（分类保持 doing 不变）-> 仅 doing 重建，collect/wish 不受影响
    await container
        .read(subjectDetailProvider(294993).notifier)
        .updateSingleEpisode(9001, BangumiEpisodeStatus.watched);
    await container.read(collectionsProvider(BangumiCollectionType.doing).future);
    expect(builds[BangumiCollectionType.doing], equals(2));
    expect(builds[BangumiCollectionType.collect], equals(1));
    expect(builds[BangumiCollectionType.wish], equals(1));

    // 切换分类 doing -> collect -> 仅 doing 与 collect 重建，wish 仍不受影响
    await container
        .read(subjectDetailProvider(294993).notifier)
        .changeCollectionStatus(collectionType: BangumiCollectionType.collect);
    await container.read(collectionsProvider(BangumiCollectionType.doing).future);
    await container.read(collectionsProvider(BangumiCollectionType.collect).future);
    expect(builds[BangumiCollectionType.doing], equals(3));
    expect(builds[BangumiCollectionType.collect], equals(2));
    expect(builds[BangumiCollectionType.wish], equals(1));
  });

  test('BangumiAuthUsernameCache 合并并发 /v0/me 请求，并在令牌变更后自动刷新', () async {
    final authDio = Dio();
    addTearDown(() => authDio.close(force: true));

    var meCalls = 0;
    final gate = Completer<void>();
    authDio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) async {
          meCalls++;
          if (meCalls == 1) {
            await gate.future;
          }
          handler.resolve(
            Response<Map<String, dynamic>>(
              requestOptions: options,
              data: {'id': meCalls, 'username': 'user_$meCalls'},
            ),
          );
        },
      ),
    );

    final settings = _FakeSettingsRepo(token: 'token_A');
    final cache = BangumiAuthUsernameCache(
      bangumiApi: BangumiApiService(authDio),
      settingsRepo: settings,
    );

    final f1 = cache.resolve();
    final f2 = cache.resolve();
    final f3 = cache.resolve();
    gate.complete();

    expect(await Future.wait([f1, f2, f3]), equals(['user_1', 'user_1', 'user_1']));
    expect(meCalls, equals(1));

    // 同令牌再次读取直接命中缓存
    expect(await cache.resolve(), equals('user_1'));
    expect(meCalls, equals(1));

    // 更换令牌后自动重查
    settings.token = 'token_B';
    expect(await cache.resolve(), equals('user_2'));
    expect(meCalls, equals(2));
  });

  test('详情页内存缓存保活避免反复冷拉；加载中销毁时自动取消在途 CancelToken', () async {
    final publicDio = Dio();
    final authDio = Dio();
    addTearDown(() {
      publicDio.close(force: true);
      authDio.close(force: true);
    });

    var subjectCalls = 0;
    CancelToken? capturedCancelToken;
    var holdFirst = false;
    final holdGate = Completer<void>();

    publicDio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) async {
          if (options.path == '/v0/subjects/777') {
            subjectCalls++;
            capturedCancelToken = options.cancelToken;
            if (holdFirst) {
              await holdGate.future;
              if (options.cancelToken?.isCancelled ?? false) {
                handler.reject(
                  DioException.requestCancelled(
                    requestOptions: options,
                    reason: 'cancelled',
                  ),
                );
                return;
              }
            }
            handler.resolve(
              Response<Map<String, dynamic>>(
                requestOptions: options,
                data: {'id': 777, 'name': 'Cached Anime'},
              ),
            );
            return;
          }
          if (options.path == '/v0/episodes') {
            handler.resolve(
              Response<Map<String, dynamic>>(
                requestOptions: options,
                data: {'total': 0, 'data': const []},
              ),
            );
            return;
          }
          handler.resolve(
            Response<List<dynamic>>(requestOptions: options, data: const []),
          );
        },
      ),
    );

    final service = BangumiSubjectDetailService(
      publicDio: publicDio,
      authDio: authDio,
      settingsRepo: _FakeSettingsRepo(token: ''),
    );

    // 1. 短时保活：关闭监听后重新监听直接复用缓存（subjectCalls 保持 1）
    final container = ProviderContainer(
      overrides: [
        bangumiSubjectDetailServiceProvider.overrideWithValue(service),
        subjectDetailCacheTtlProvider.overrideWithValue(
          const Duration(seconds: 30),
        ),
        collectionAccountProvider.overrideWith(_NullAccount.new),
      ],
    );
    addTearDown(container.dispose);

    final sub1 = container.listen(subjectDetailProvider(777), (_, _) {});
    await container.read(subjectDetailProvider(777).future);
    expect(subjectCalls, equals(1));
    sub1.close();

    final sub2 = container.listen(subjectDetailProvider(777), (_, _) {});
    await container.read(subjectDetailProvider(777).future);
    expect(subjectCalls, equals(1));
    sub2.close();

    // 2. 加载中尚未拿到数据时退出 -> 立即取消在途请求
    holdFirst = true;
    final container2 = ProviderContainer(
      overrides: [
        bangumiSubjectDetailServiceProvider.overrideWithValue(service),
        subjectDetailCacheTtlProvider.overrideWithValue(
          const Duration(seconds: 30),
        ),
        collectionAccountProvider.overrideWith(_NullAccount.new),
      ],
    );
    addTearDown(container2.dispose);

    final subLoading = container2.listen(subjectDetailProvider(777), (_, _) {});
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(capturedCancelToken, isNotNull);
    expect(capturedCancelToken!.isCancelled, isFalse);

    subLoading.close();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(capturedCancelToken!.isCancelled, isTrue);
    holdGate.complete();
  });

  testWidgets('详情页按真实章节类型（SP / OP / ED）独立分组展示，评分与吐槽输入框上限对齐 Bangumi 380 字', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 960);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final publicDio = Dio();
    final authDio = Dio();
    publicDio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          if (options.path == '/v0/subjects/501234') {
            handler.resolve(
              Response<Map<String, dynamic>>(
                requestOptions: options,
                data: {
                  'id': 501234,
                  'name': 'FX戦士くるみちゃん',
                  'name_cn': 'FX战士久留美',
                  'date': '2026-10-01',
                  'platform': 'TV',
                  'eps': 2,
                  'total_episodes': 2,
                },
              ),
            );
            return;
          }
          handler.resolve(
            Response<List<dynamic>>(requestOptions: options, data: const []),
          );
        },
      ),
    );
    authDio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          if (options.path == '/v0/me') {
            handler.resolve(
              Response<Map<String, dynamic>>(
                requestOptions: options,
                data: {'id': 1, 'username': 'demo'},
              ),
            );
            return;
          }
          if (options.path == '/v0/users/demo/collections/501234') {
            handler.resolve(
              Response<Map<String, dynamic>>(
                requestOptions: options,
                data: {
                  'subject_id': 501234,
                  'subject_type': 2,
                  'type': BangumiCollectionType.doing,
                  'rate': 7,
                  'ep_status': 1,
                },
              ),
            );
            return;
          }
          if (options.path == '/v0/users/-/collections/501234/episodes') {
            handler.resolve(
              Response<Map<String, dynamic>>(
                requestOptions: options,
                data: {
                  'total': 3,
                  'data': [
                    {
                      'type': BangumiEpisodeStatus.watched,
                      'episode': {
                        'id': 1001,
                        'subject_id': 501234,
                        'type': 0,
                        'sort': 1,
                        'name': 'EP 1',
                      },
                    },
                    {
                      'type': BangumiEpisodeStatus.none,
                      'episode': {
                        'id': 1002,
                        'subject_id': 501234,
                        'type': 2,
                        'sort': 1,
                        'name': 'OP Theme',
                      },
                    },
                    {
                      'type': BangumiEpisodeStatus.none,
                      'episode': {
                        'id': 1003,
                        'subject_id': 501234,
                        'type': 3,
                        'sort': 1,
                        'name': r'$ · ¥ · €',
                      },
                    },
                  ],
                },
              ),
            );
            return;
          }
          handler.resolve(
            Response<void>(requestOptions: options, statusCode: 204),
          );
        },
      ),
    );

    final detailService = BangumiSubjectDetailService(
      publicDio: publicDio,
      authDio: authDio,
      settingsRepo: _FakeSettingsRepo(token: 'pat-token'),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          bangumiSubjectDetailServiceProvider.overrideWithValue(detailService),
          collectionAccountProvider.overrideWith(_NullAccount.new),
          localAnimeIndexProvider.overrideWith((_) => Stream.value(const {})),
        ],
        child: const MaterialApp(home: SubjectDetailPage(subjectId: 501234)),
      ),
    );
    await tester.pumpAndSettle();

    // 1. 格子视图：不再合并为「SP / 特典与其它章节」，而是按真实类型独立分节显示 OP 与 ED
    expect(find.text('SP / 特典与其它章节'), findsNothing);
    expect(find.text('片头曲 (OP)'), findsOneWidget);
    expect(find.text('片尾曲 (ED)'), findsOneWidget);
    expect(find.text('特别篇 (SP)'), findsNothing);

    // 2. 切到详单视图：同样按 OP / ED 独立分组，且徽标前缀准确为 OP 01 / ED 01（不再错标为 SP 01）
    await tester.ensureVisible(find.text('详单'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('详单'));
    await tester.pumpAndSettle();
    expect(find.text('片头曲 (OP)（1）'), findsOneWidget);
    expect(find.text('片尾曲 (ED)（1）'), findsOneWidget);
    expect(find.text('OP 01'), findsOneWidget);
    expect(find.text('ED 01'), findsOneWidget);
    expect(find.text('SP 01'), findsNothing);

    // 3. 打开「评分与吐槽」弹窗：吐槽输入框上限为 Bangumi 官方 380 字
    await tester.ensureVisible(find.textContaining('我的评分 7'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('我的评分 7'));
    await tester.pumpAndSettle();
    final commentField = tester.widget<TextField>(find.byType(TextField).last);
    expect(commentField.maxLength, 380);
    expect(find.textContaining('最多 380 字'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();

    // 4. 宽屏点击章节格子打开单集弹窗：采用左右分栏（左信息操作，右全高吐槽讨论）
    await tester.ensureVisible(find.text('格子'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('格子'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('01').first);
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('episode_action_dialog_split')),
      findsOneWidget,
    );
    final leftRect = tester.getRect(
      find.byKey(const ValueKey('episode_dialog_left_pane')),
    );
    final rightRect = tester.getRect(
      find.byKey(const ValueKey('episode_dialog_right_pane')),
    );
    expect(rightRect.left, greaterThan(leftRect.right));
    expect(rightRect.height, greaterThan(400));
  });

  testWidgets('头卡按 Bangumi 网页排布：简介位于标签上方可折叠、进度卡移至评分侧、五态横向占比图固定顺序展示',
      (tester) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(1280, 900);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final publicDio = Dio();
    final authDio = Dio();
    addTearDown(() {
      publicDio.close(force: true);
      authDio.close(force: true);
    });

    const longSummary =
        '文学少年水之江梅理科成绩极差，面临留级危机，被迫加入学生会挽救学分。'
        '怎知藤成学园的学生会毫不正常，聚集了纯情闷骚的会长、毒舌学长、腹黑会计与不幸庶务等各路奇葩。'
        '在这些怪人成员的环绕下，阿梅随即展开了一段充满青春骚动、爆笑且色彩缤纷的欢乐校园生活，'
        '每天都在意想不到的骚动中手忙脚乱地度过校园日常与各种荒诞社团事件。';

    publicDio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          if (options.path == '/v0/subjects/554779') {
            handler.resolve(
              Response<Map<String, dynamic>>(
                requestOptions: options,
                data: {
                  'id': 554779,
                  'name': '生徒会にも穴はある！',
                  'name_cn': '学生会也有洞！',
                  'summary': longSummary,
                  'platform': 'TV',
                  'date': '2026-10-03',
                  'eps': 12,
                  'rating': {
                    'rank': 426,
                    'total': 7871,
                    'score': 7.8,
                    'count': {
                      '10': 500,
                      '9': 1200,
                      '8': 3100,
                      '7': 2200,
                      '6': 600,
                      '5': 171,
                      '4': 50,
                      '3': 20,
                      '2': 15,
                      '1': 15,
                    },
                  },
                  // 故意让「看过」高于「想看」，验证五态占比条严格按固定分类顺序不重排
                  'collection': {
                    'wish': 3993,
                    'doing': 3123,
                    'collect': 9634,
                    'on_hold': 299,
                    'dropped': 652,
                  },
                  'tags': [
                    {'name': '喜剧', 'count': 2023},
                    {'name': '校园', 'count': 2202},
                  ],
                },
              ),
            );
            return;
          }
          handler.resolve(
            Response<List<dynamic>>(requestOptions: options, data: const []),
          );
        },
      ),
    );

    authDio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          if (options.path == '/v0/users/-/collections/554779/episodes') {
            handler.resolve(
              Response<Map<String, dynamic>>(
                requestOptions: options,
                data: {
                  'data': [
                    for (var i = 1; i <= 12; i++)
                      {
                        'type': i <= 5
                            ? BangumiEpisodeStatus.watched
                            : BangumiEpisodeStatus.none,
                        'episode': {
                          'id': 2000 + i,
                          'subject_id': 554779,
                          'type': 0,
                          'sort': i,
                          'name': 'EP $i',
                        },
                      },
                  ],
                },
              ),
            );
            return;
          }
          handler.resolve(
            Response<void>(requestOptions: options, statusCode: 204),
          );
        },
      ),
    );

    final detailService = BangumiSubjectDetailService(
      publicDio: publicDio,
      authDio: authDio,
      settingsRepo: _FakeSettingsRepo(token: 'pat-token'),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          bangumiSubjectDetailServiceProvider.overrideWithValue(detailService),
          collectionAccountProvider.overrideWith(_NullAccount.new),
          localAnimeIndexProvider.overrideWith((_) => Stream.value(const {})),
        ],
        child: const MaterialApp(home: SubjectDetailPage(subjectId: 554779)),
      ),
    );
    await tester.pumpAndSettle();

    // 1. 故事简介已移入头卡中列且位于社区标签上方，页面下方不再出现重复的独立「故事简介」卡片
    expect(find.text('故事简介'), findsNothing);
    final summaryRect = tester.getRect(find.text(longSummary));
    final tagFinder = find.byWidgetPredicate(
      (w) => w is RichText && w.text.toPlainText().contains('喜剧'),
    );
    final tagRect = tester.getRect(tagFinder.first);
    expect(summaryRect.bottom, lessThanOrEqualTo(tagRect.top));

    // 超长简介默认折叠为 4 行，点击「展开全文」后解除行数限制，且右侧评分柱状图保持固定 84px 高度不被拉长
    final histogramBefore = tester.getSize(
      find.byKey(const ValueKey('rating_histogram_bars')),
    );
    expect(histogramBefore.height, 84);
    expect(tester.widget<Text>(find.text(longSummary)).maxLines, 4);
    await tester.tap(find.byKey(const ValueKey('toggle_summary_expand_button')));
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(find.text(longSummary)).maxLines, isNull);
    expect(find.text('收起简介'), findsOneWidget);
    final histogramAfter = tester.getSize(
      find.byKey(const ValueKey('rating_histogram_bars')),
    );
    expect(histogramAfter.height, 84);

    // 2. 观看进度卡位于右侧栏且在评分卡上方、与中列分离
    final progressRect = tester.getRect(
      find.byKey(const ValueKey('hero_progress_panel')),
    );
    final statsBarsRect = tester.getRect(
      find.byKey(const ValueKey('collection_stats_bars')),
    );
    expect(progressRect.left, greaterThan(summaryRect.right));
    expect(progressRect.bottom, lessThan(statsBarsRect.top));
    expect(find.text('已看 5 / 12 话'), findsOneWidget);
    expect(find.text('42%'), findsOneWidget);

    // 3. 五态收藏横向占比图严格按「想看 → 在看 → 看过 → 搁置 → 抛弃」顺序展示（不按人数重排）
    final barsFinder = find.byKey(const ValueKey('collection_stats_bars'));
    final wishY = tester.getTopLeft(
      find.descendant(of: barsFinder, matching: find.text('想看')),
    ).dy;
    final doingY = tester.getTopLeft(
      find.descendant(of: barsFinder, matching: find.text('在看')),
    ).dy;
    final collectY = tester.getTopLeft(
      find.descendant(of: barsFinder, matching: find.text('看过')),
    ).dy;
    final onHoldY = tester.getTopLeft(
      find.descendant(of: barsFinder, matching: find.text('搁置')),
    ).dy;
    final droppedY = tester.getTopLeft(
      find.descendant(of: barsFinder, matching: find.text('抛弃')),
    ).dy;
    expect(wishY, lessThan(doingY));
    expect(doingY, lessThan(collectY));
    expect(collectY, lessThan(onHoldY));
    expect(onHoldY, lessThan(droppedY));

    // 验证各档占比百分比与精简人数（总计 17701：23% / 18% / 54% / 2% / 4%）
    expect(
      find.descendant(of: barsFinder, matching: find.text('54%')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: barsFinder, matching: find.text('9.6k')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: barsFinder, matching: find.text('652')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });
}
