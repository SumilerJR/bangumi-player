import 'dart:io';

import 'package:bangumi_player/app/browse_shell.dart';
import 'package:bangumi_player/core/database/app_database.dart';
import 'package:bangumi_player/features/bangumi/data/bangumi_collection_service.dart';
import 'package:bangumi_player/features/bangumi/data/bangumi_subject_detail_service.dart';
import 'package:bangumi_player/features/bangumi/domain/bangumi_subject_detail.dart';
import 'package:bangumi_player/features/bangumi/presentation/collection_page.dart';
import 'package:bangumi_player/features/bangumi/presentation/collection_providers.dart';
import 'package:bangumi_player/features/library/data/local_anime_index.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/desktop_drop.dart';

class _Account extends CollectionAccount {
  _Account(this.name);
  final String? name;

  @override
  Future<String?> build() async => name;

  @override
  Future<void> select(String? username) async => state = AsyncData(username);
}

class _Service implements BangumiCollectionService {
  bool offline = false;

  @override
  Future<List<AnimeCollection>> fetch(String username, int type) async {
    if (offline) throw const SocketException('模拟断网');
    if (type != 3) return [];
    return const [
      AnimeCollection(subjectId: 1, title: '已入库的作品', watched: 2, total: 12),
      AnimeCollection(subjectId: 2, title: '尚未入库的作品', summary: '作品简介'),
    ];
  }
}

class _DetailService extends Fake implements BangumiSubjectDetailService {
  @override
  Future<BangumiSubjectDetailBundle> fetchBundle(
    int subjectId, {
    String? publicUsername,
    int? fallbackCollectionType,
  }) async {
    if (subjectId == 1) {
      return BangumiSubjectDetailBundle(
        subject: const BangumiSubjectFullDetail(
          id: 1,
          name: '已入库的作品',
          nameCn: '已入库的作品',
          totalEpisodes: 12,
        ),
        episodes: [
          for (var i = 1; i <= 12; i++)
            BangumiDetailedEpisode(
              id: 100 + i,
              subjectId: 1,
              type: 0,
              sort: i.toDouble(),
              name: '第 $i 话',
              userStatus: i <= 2
                  ? BangumiEpisodeStatus.watched
                  : BangumiEpisodeStatus.none,
            ),
        ],
        characters: const [],
        relatedSubjects: const [],
        userStatus: const BangumiUserSubjectStatus(
          collectionType: 3,
          rate: 0,
          epStatus: 2,
          comment: '',
        ),
        hasWriteToken: false,
      );
    }
    return const BangumiSubjectDetailBundle(
      subject: BangumiSubjectFullDetail(
        id: 2,
        name: '尚未入库的作品',
        nameCn: '尚未入库的作品',
        summary: '作品简介',
      ),
      episodes: [],
      characters: [],
      relatedSubjects: [],
      hasWriteToken: false,
    );
  }
}

class _VideoFile extends Fake implements File {
  _VideoFile(this.path);
  @override
  final String path;

  @override
  Future<bool> exists() async => path == '/测试/01.mkv';
}

LocalMediaFile _episode(int id) => LocalMediaFile(
  id: id,
  filePath: '/测试/0$id.mkv',
  fileName: '0$id.mkv',
  fileSize: 100,
  fileHash16mb: '',
  durationMs: 1800000,
  lastPositionMs: id == 1 ? 20000 : 0,
  bgmSubjectId: 1,
  episodeSort: id.toDouble(),
  matchSource: 'auto',
  bgmSynced: false,
);

Future<GoRouter> _mount(
  WidgetTester tester, {
  String? account = 'viewer',
  double width = 1280,
  _Service? service,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, 720);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final router = GoRouter(
    routes: [
      ShellRoute(
        builder: (_, state, child) =>
            BrowseShell(location: state.uri.path, child: child),
        routes: [
          GoRoute(path: '/', builder: (_, _) => const CollectionPage()),
          GoRoute(path: '/library', builder: (_, _) => const Text('本地媒体库')),
          GoRoute(path: '/settings', builder: (_, _) => const Text('个人设置')),
        ],
      ),
      GoRoute(
        path: '/player',
        builder: (_, state) => Text('播放路径 ${state.extra}'),
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        collectionAccountProvider.overrideWith(() => _Account(account)),
        collectionServiceProvider.overrideWithValue(service ?? _Service()),
        bangumiSubjectDetailServiceProvider.overrideWithValue(_DetailService()),
        localAnimeIndexProvider.overrideWith(
          (_) => Stream.value({
            1: [_episode(1), _episode(2)],
          }),
        ),
      ],
      child: MaterialApp.router(routerConfig: router),
    ),
  );
  await tester.pumpAndSettle();
  return router;
}

Future<void> _tap(WidgetTester tester, String label) async {
  await tester.tap(find.text(label));
  await tester.pumpAndSettle();
}

Future<void> _filter(WidgetTester tester, String label) async {
  await tester.tap(find.byTooltip('筛选本地关联'));
  await tester.pumpAndSettle();
  await tester.tap(
    find.ancestor(
      of: find.text(label),
      matching: find.byWidgetPredicate((w) => w is CheckedPopupMenuItem),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  setUpDesktopDropForTests();

  testWidgets('首次输入用户名或收藏链接，拒绝第三方地址，窄窗使用底部导航', (tester) async {
    await _mount(tester, account: null, width: 390);
    expect(find.byType(NavigationBar), findsOneWidget);
    await _tap(tester, '输入用户名或链接');
    await tester.enterText(
      find.byType(TextField),
      'https://example.com/user/test',
    );
    await _tap(tester, '查看追番');
    expect(find.text('请输入有效的 Bangumi 用户名或链接'), findsOneWidget);
    await tester.enterText(
      find.byType(TextField),
      'https://bgm.tv/anime/list/viewer',
    );
    await _tap(tester, '查看追番');
    expect(find.text('@viewer'), findsOneWidget);
    expect(find.text('已看 2 / 12 话'), findsOneWidget);
    await _tap(tester, '想看');
    expect(find.text('暂无公开的「想看」动画'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('默认在看，能筛选本地关联，未关联仅引导到媒体库', (tester) async {
    await _mount(tester);
    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.text('本地已关联 1 部 · 共 2 部'), findsOneWidget);
    expect(find.text('本地 2 集'), findsOneWidget);
    expect(find.text('未关联'), findsOneWidget);
    await _filter(tester, '已关联');
    expect(find.text('显示 1 / 2 部'), findsOneWidget);
    expect(find.text('尚未入库的作品'), findsNothing);
    await _filter(tester, '未关联');
    expect(find.text('已入库的作品'), findsNothing);
    await tester.tap(find.byKey(const ValueKey(2)));
    await tester.pumpAndSettle();
    expect(find.text('作品简介'), findsOneWidget);
    expect(find.text('01.mkv'), findsNothing);
    await _tap(tester, '去本地媒体库');
    expect(find.text('本地媒体库'), findsOneWidget);
    await _tap(tester, '追番');
    expect(find.text('我的追番'), findsOneWidget);
  });

  testWidgets('已关联的剧集在详情页以章节格子附带本地标识展示，文件移走时不跳转，播放返回追番详情',
      (tester) async {
    final router = await _mount(tester);
    await tester.tap(find.byKey(const ValueKey(1)));
    await tester.pumpAndSettle();
    expect(find.text('第 1 话 · 继续播放 00:20'), findsOneWidget);
    await IOOverrides.runZoned(() async {
      // 点击第 02 话章节格子，打开单集卡片并点击附带的本地播放按钮（02.mkv 模拟不存在）
      await _tap(tester, '02');
      expect(find.text('02.mkv'), findsOneWidget);
      await _tap(tester, '播放本集');
      expect(find.text('本地文件不可用'), findsOneWidget);
      await _tap(tester, '知道了');

      // 点击第 01 话章节格子并启动播放（01.mkv 存在）
      await _tap(tester, '01');
      expect(find.text('01.mkv'), findsOneWidget);
      await _tap(tester, '播放本集');
    }, createFile: _VideoFile.new);
    expect(find.text('播放路径 /测试/01.mkv'), findsOneWidget);
    router.pop();
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();
    expect(find.text('我的追番'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('断网时允许重试且不影响本地入口', (tester) async {
    final service = _Service()..offline = true;
    await _mount(tester, service: service);
    expect(find.text('暂时无法读取 Bangumi 追番列表'), findsOneWidget);
    expect(find.text('本地'), findsOneWidget);
    service.offline = false;
    await _tap(tester, '重新加载');
    expect(find.text('已看 2 / 12 话'), findsOneWidget);
  });
}
