import 'package:bangumi_player/core/player/mpv_player_engine.dart';
import 'package:bangumi_player/features/bangumi/data/bangumi_comments_repository.dart';
import 'package:bangumi_player/features/bangumi/data/bangumi_subject_detail_service.dart';
import 'package:bangumi_player/features/bangumi/domain/bangumi_comment_models.dart';
import 'package:bangumi_player/features/bangumi/domain/bangumi_models.dart';
import 'package:bangumi_player/features/bangumi/domain/bangumi_subject_detail.dart';
import 'package:bangumi_player/features/bangumi/presentation/bangumi_comment_widgets.dart';
import 'package:bangumi_player/features/bangumi/presentation/collection_providers.dart';
import 'package:bangumi_player/features/bangumi/presentation/subject_detail_page.dart';
import 'package:bangumi_player/features/library/data/local_anime_index.dart';
import 'package:bangumi_player/features/player/presentation/player_controller.dart';
import 'package:bangumi_player/features/player/presentation/player_page.dart';
import 'package:bangumi_player/features/settings/data/settings_repository.dart';
import 'package:dio/dio.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/desktop_drop.dart';

class _FakeSettingsRepo extends Fake implements SettingsRepository {
  _FakeSettingsRepo(this.token);
  final String token;

  @override
  Future<String> loadBangumiToken() async => token;
}

class _NullAccount extends CollectionAccount {
  @override
  Future<String?> build() async => null;
}

class _IdlePlayerEngine extends Fake implements MpvPlayerEngine {
  @override
  bool get isPlaying => false;
  @override
  Duration get currentPosition => Duration.zero;
  @override
  Duration get currentDuration => const Duration(minutes: 24);
  @override
  double get currentVolume => 100;
  @override
  double get currentRate => 1.0;
  @override
  Stream<Duration> get positionStream => const Stream.empty();
  @override
  Stream<Duration> get durationStream => const Stream.empty();
  @override
  Stream<bool> get playingStream => const Stream.empty();
  @override
  Stream<double> get volumeStream => const Stream.empty();
  @override
  Stream<double> get rateStream => const Stream.empty();
}

void main() {
  setUpDesktopDropForTests();

  group('BangumiBbcodeParser', () {
    test('正确解析 (bgm38) 表情、[mask] 黑幕、嵌套 [quote] 引用并拦截非法协议链接', () {
      expect(
        BangumiBbcodeParser.emojiUrlForCode(38),
        'https://bgm.tv/img/smiles/tv/15.gif',
      );
      expect(
        BangumiBbcodeParser.emojiUrlForCode(1),
        'https://bgm.tv/img/smiles/bgm/01.png',
      );

      final nodes = BangumiBbcodeParser.parse(
        '[quote]前层引用[/quote]五条悟真帅(bgm38)[mask]涉谷事变封印[/mask]'
        '[url=javascript:alert(1)]危险链接[/url]'
        '[url=https://bgm.tv/ep/978053]本集链接[/url]',
      );

      expect(nodes.whereType<BangumiBbQuote>(), hasLength(1));
      expect(nodes.whereType<BangumiBbEmoji>().single.code, 38);
      expect(nodes.whereType<BangumiBbMask>(), hasLength(1));
      // javascript: 协议应被降级为纯文本，仅保留合法 https 链接
      final links = nodes.whereType<BangumiBbLink>().toList();
      expect(links, hasLength(1));
      expect(links.single.url, 'https://bgm.tv/ep/978053');
    });
  });

  group('BangumiCommentsRepository', () {
    test('吐槽箱分页过滤空评，且未绑定本地视频可自动只读匹配对应章节单集讨论', () async {
      final nextDio = Dio();
      final v0Dio = Dio();
      addTearDown(() {
        nextDio.close(force: true);
        v0Dio.close(force: true);
      });

      nextDio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            if (options.path == '/p1/subjects/294993/comments') {
              handler.resolve(
                Response<Map<String, dynamic>>(
                  requestOptions: options,
                  data: {
                    'total': 25,
                    'data': [
                      {
                        'id': 1,
                        'type': 2,
                        'rate': 9,
                        'comment': '作画炸裂！',
                        'updatedAt': 1700000000,
                        'user': {'id': 10, 'username': 'u1', 'nickname': '阿宅'},
                      },
                      {
                        'id': 2,
                        'type': 2,
                        'rate': 8,
                        'comment': '   ', // 仅打分无文字，应自动跳过
                        'updatedAt': 1700000010,
                        'user': {'id': 11, 'username': 'u2', 'nickname': '路人'},
                      },
                    ],
                  },
                ),
              );
              return;
            }
            if (options.path == '/p1/episodes/978053/comments') {
              handler.resolve(
                Response<List<dynamic>>(
                  requestOptions: options,
                  data: [
                    {
                      'id': 501,
                      'createdAt': 1601658000,
                      'content': 'OP 画面太潮了(bgm38)',
                      'state': 0,
                      'user': {'id': 20, 'username': 'a', 'nickname': '虎杖'},
                      'replies': [
                        {
                          'id': 502,
                          'createdAt': 1601658100,
                          'content': 'Eve 神曲！',
                          'state': 0,
                          'user': {'id': 21, 'username': 'b', 'nickname': '伏黑'},
                        },
                      ],
                    },
                  ],
                ),
              );
              return;
            }
            handler.resolve(
              Response<Map<String, dynamic>>(
                requestOptions: options,
                data: const {'total': 0, 'data': []},
              ),
            );
          },
        ),
      );

      v0Dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            if (options.path == '/v0/search/subjects') {
              handler.resolve(
                Response<Map<String, dynamic>>(
                  requestOptions: options,
                  data: {
                    'data': [
                      {
                        'id': 294993,
                        'type': 2,
                        'name': '呪術廻戦',
                        'name_cn': '咒术回战',
                      },
                    ],
                  },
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
                      {
                        'id': 978053,
                        'subject_id': 294993,
                        'type': 0,
                        'sort': 1,
                        'name': '両面宿儺',
                        'name_cn': '两面宿傩',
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

      final repo = BangumiCommentsRepository(
        nextDio: nextDio,
        publicV0Dio: v0Dio,
      );

      final paged = await repo.fetchSubjectComments(294993, limit: 20);
      expect(paged.total, 25);
      expect(paged.items, hasLength(1));
      expect(paged.items.single.comment, '作画炸裂！');
      expect(paged.hasMore, isTrue);

      final resolved = await repo.resolveAndFetchForPlayback(
        filePath: '/Movies/[Sub] Jujutsu Kaisen [01][1080p].mkv',
        episodeSort: 1.0,
      );
      expect(resolved, isNotNull);
      expect(resolved!.episodeId, 978053);
      expect(resolved.subjectTitle, '咒术回战');
      expect(resolved.episodeTitle, '两面宿傩');
      expect(resolved.comments.single.floorLabel, '#1');
      expect(resolved.comments.single.replies.single.content, 'Eve 神曲！');
    });
  });

  testWidgets('黑幕 [mask] 默认隐藏剧透文字色，鼠标悬停或点击即可刮开显示', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Center(
            child: BangumiBbcodeView(rawText: '注意[mask]大结局真相[/mask]别剧透'),
          ),
        ),
      ),
    );

    final spoilerFinder = find.text('大结局真相');
    expect(spoilerFinder, findsOneWidget);
    // 默认未刮开时文字颜色为全透明
    expect(tester.widget<Text>(spoilerFinder).style?.color, Colors.transparent);

    // 鼠标移入时自动显露黑幕内容
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: const Offset(2, 2));
    await tester.pump();
    await mouse.moveTo(tester.getCenter(spoilerFinder));
    await tester.pump();
    expect(
      tester.widget<Text>(spoilerFinder).style?.color,
      isNot(Colors.transparent),
    );
  });

  testWidgets('番剧详情页支持查看吐槽箱/长评/讨论版、单集楼中楼讨论并撰写保存个人吐槽',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 920);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final nextDio = Dio();
    final v0Dio = Dio();
    final authDio = Dio();
    addTearDown(() {
      nextDio.close(force: true);
      v0Dio.close(force: true);
      authDio.close(force: true);
    });

    Object? postedCollectionPayload;

    nextDio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          if (options.path == '/p1/subjects/294993/comments') {
            handler.resolve(
              Response<Map<String, dynamic>>(
                requestOptions: options,
                data: {
                  'total': 1,
                  'data': [
                    {
                      'id': 88,
                      'type': 2,
                      'rate': 9,
                      'comment': 'MAPPA 战斗分镜顶级！',
                      'updatedAt': 1700000000,
                      'user': {'id': 1, 'username': 'u1', 'nickname': '七海建人'},
                    },
                  ],
                },
              ),
            );
            return;
          }
          if (options.path == '/p1/subjects/294993/reviews') {
            handler.resolve(
              Response<Map<String, dynamic>>(
                requestOptions: options,
                data: {
                  'total': 1,
                  'data': [
                    {
                      'id': 1,
                      'user': {'id': 2, 'username': 'u2', 'nickname': '长评作者'},
                      'entry': {
                        'id': 383305,
                        'title': '论现代少年漫的诅咒美学',
                        'summary': '深度长评摘要内容',
                        'replies': 12,
                        'updatedAt': 1700000000,
                      },
                    },
                  ],
                },
              ),
            );
            return;
          }
          if (options.path == '/p1/subjects/294993/topics') {
            handler.resolve(
              Response<Map<String, dynamic>>(
                requestOptions: options,
                data: {
                  'total': 1,
                  'data': [
                    {
                      'id': 35866,
                      'title': 'OP 细节考据汇总帖',
                      'replyCount': 24,
                      'updatedAt': 1700000000,
                      'creator': {'id': 3, 'username': 'u3', 'nickname': '考据党'},
                    },
                  ],
                },
              ),
            );
            return;
          }
          if (options.path == '/p1/episodes/978053/comments') {
            handler.resolve(
              Response<List<dynamic>>(
                requestOptions: options,
                data: [
                  {
                    'id': 901,
                    'createdAt': 1601658000,
                    'content': '第一话宿傩登场气场拉满！',
                    'state': 0,
                    'user': {'id': 5, 'username': 'u5', 'nickname': '五条老师'},
                    'replies': const [],
                  },
                ],
              ),
            );
            return;
          }
          handler.resolve(
            Response<Map<String, dynamic>>(
              requestOptions: options,
              data: const {'total': 0, 'data': []},
            ),
          );
        },
      ),
    );

    v0Dio.interceptors.add(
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
                data: {'id': 99, 'username': 'me', 'nickname': 'Me'},
              ),
            );
            return;
          }
          if (options.method == 'GET' &&
              options.path == '/v0/users/me/collections/294993') {
            handler.resolve(
              Response<Map<String, dynamic>>(
                requestOptions: options,
                data: {
                  'subject_id': 294993,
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
                  'total': 1,
                  'data': [
                    {
                      'type': BangumiEpisodeStatus.watched,
                      'episode': {
                        'id': 978053,
                        'subject_id': 294993,
                        'type': 0,
                        'sort': 1,
                        'name': '両面宿儺',
                        'name_cn': '两面宿傩',
                      },
                    },
                  ],
                },
              ),
            );
            return;
          }
          if (options.method == 'POST' &&
              options.path == '/v0/users/-/collections/294993') {
            postedCollectionPayload = options.data;
          }
          handler.resolve(
            Response<void>(requestOptions: options, statusCode: 204),
          );
        },
      ),
    );

    final detailService = BangumiSubjectDetailService(
      publicDio: v0Dio,
      authDio: authDio,
      settingsRepo: _FakeSettingsRepo('pat_ok'),
    );
    final commentsRepo = BangumiCommentsRepository(
      nextDio: nextDio,
      publicV0Dio: v0Dio,
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          bangumiSubjectDetailServiceProvider.overrideWithValue(detailService),
          bangumiCommentsRepositoryProvider.overrideWithValue(commentsRepo),
          collectionAccountProvider.overrideWith(_NullAccount.new),
          localAnimeIndexProvider.overrideWith((_) => Stream.value(const {})),
        ],
        child: const MaterialApp(home: SubjectDetailPage(subjectId: 294993)),
      ),
    );
    await tester.pumpAndSettle();

    // 1. 点击章节格子「01」验证弹窗内展示单集讨论
    await tester.tap(find.text('01'));
    await tester.pumpAndSettle();
    expect(find.text('第一话宿傩登场气场拉满！'), findsOneWidget);
    await tester.tap(find.byTooltip('关闭'));
    await tester.pumpAndSettle();

    // 2. 点击顶部合一「评分与吐槽」按钮，在同一个收藏盒弹窗内同时打 9 星并填写短评，一次请求原子提交
    await tester.tap(find.byKey(const ValueKey('open_review_dialog_button')));
    await tester.pumpAndSettle();
    expect(find.text('我的评分与吐槽'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('review_star_9')));
    await tester.pump();
    expect(find.text('神作 (9)'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '今年最爽的一部半年番！');
    await tester.tap(find.text('保存评价'));
    await tester.pumpAndSettle();
    expect(postedCollectionPayload, {
      'rate': 9,
      'comment': '今年最爽的一部半年番！',
    });
    expect(find.text('我的评分 9 ★ · 编辑吐槽'), findsOneWidget);
    expect(find.text('我的吐槽：今年最爽的一部半年番！'), findsOneWidget);

    // 3. 滚动至底部验证「吐槽箱 / 长评日志 / 讨论版」三栏内容
    await tester.scrollUntilVisible(
      find.text('社区评价与讨论'),
      220,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(find.text('MAPPA 战斗分镜顶级！'), findsOneWidget);

    await tester.tap(find.textContaining('长评日志'));
    await tester.pumpAndSettle();
    expect(find.text('论现代少年漫的诅咒美学'), findsOneWidget);

    await tester.tap(find.textContaining('讨论版'));
    await tester.pumpAndSettle();
    expect(find.text('OP 细节考据汇总帖'), findsOneWidget);
  });

  testWidgets('播放页右侧工作台支持切换「吐槽」页签并渲染当前播放集的单集讨论与楼中楼',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 760);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final nextDio = Dio();
    final v0Dio = Dio();
    addTearDown(() {
      nextDio.close(force: true);
      v0Dio.close(force: true);
    });

    nextDio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          if (options.path == '/p1/episodes/978053/comments') {
            handler.resolve(
              Response<List<dynamic>>(
                requestOptions: options,
                data: [
                  {
                    'id': 1001,
                    'createdAt': 1601658000,
                    'content': '边看边刷第一集讨论太舒服了',
                    'state': 0,
                    'user': {'id': 8, 'username': 'u8', 'nickname': '钉崎野蔷薇'},
                    'replies': [
                      {
                        'id': 1002,
                        'createdAt': 1601658200,
                        'content': '+1 氛围拉满',
                        'state': 0,
                        'user': {'id': 9, 'username': 'u9', 'nickname': '熊猫前辈'},
                      },
                    ],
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

    final commentsRepo = BangumiCommentsRepository(
      nextDio: nextDio,
      publicV0Dio: v0Dio,
    );

    // 验证 PlayerPage 右侧三页签（弹幕源 / 选集 / 吐槽）切换零溢出
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          playerEngineProvider.overrideWithValue(_IdlePlayerEngine()),
          bangumiCommentsRepositoryProvider.overrideWithValue(commentsRepo),
        ],
        child: const MaterialApp(home: PlayerPage()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('吐槽'));
    await tester.pumpAndSettle();
    expect(
      find.text('打开番剧视频后，即可在此边看边刷 Bangumi 本集吐槽与楼中楼讨论'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('播放已绑定剧集时，右侧吐槽工作台拉取并渲染本集楼层与楼中楼回复',
      (tester) async {
    final nextDio = Dio();
    final v0Dio = Dio();
    addTearDown(() {
      nextDio.close(force: true);
      v0Dio.close(force: true);
    });

    nextDio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          if (options.path == '/p1/episodes/978053/comments') {
            handler.resolve(
              Response<List<dynamic>>(
                requestOptions: options,
                data: [
                  {
                    'id': 1001,
                    'createdAt': 1601658000,
                    'content': '边看边刷第一集讨论太舒服了',
                    'state': 0,
                    'user': {'id': 8, 'username': 'u8', 'nickname': '钉崎野蔷薇'},
                    'replies': [
                      {
                        'id': 1002,
                        'createdAt': 1601658200,
                        'content': '+1 氛围拉满',
                        'state': 0,
                        'user': {'id': 9, 'username': 'u9', 'nickname': '熊猫前辈'},
                      },
                    ],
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

    final commentsRepo = BangumiCommentsRepository(
      nextDio: nextDio,
      publicV0Dio: v0Dio,
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          bangumiCommentsRepositoryProvider.overrideWithValue(commentsRepo),
        ],
        child: const MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 344,
              height: 640,
              child: PlayerEpisodeCommentsTab(
                viewState: PlayerViewState(
                  filePath: '/Movies/Jujutsu Kaisen 01.mkv',
                  fileName: 'Jujutsu Kaisen 01.mkv',
                  subjectTitle: '咒术回战',
                  bgmSubjectId: 294993,
                  bgmEpisodeId: 978053,
                  parsedEpisode: 1.0,
                ),
                active: true,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('本集吐槽（1 楼）'), findsOneWidget);
    expect(find.text('边看边刷第一集讨论太舒服了'), findsOneWidget);
    expect(find.text('+1 氛围拉满'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
