import 'package:bangumi_player/core/database/app_database.dart';
import 'package:bangumi_player/features/bangumi/data/bangumi_api_service.dart';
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
  final String token;

  @override
  Future<String> loadBangumiToken() async => token;
}

class _NullAccount extends CollectionAccount {
  @override
  Future<String?> build() async => null;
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
                  'total': 4,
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
}
