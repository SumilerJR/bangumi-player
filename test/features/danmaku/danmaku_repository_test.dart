import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:bangumi_player/core/database/app_database.dart';
import 'package:bangumi_player/core/network/dandan_auth_interceptor.dart';
import 'package:bangumi_player/features/danmaku/data/dandan_api_service.dart';
import 'package:bangumi_player/features/danmaku/data/danmaku_repository.dart';
import 'package:bangumi_player/features/danmaku/domain/danmaku_models.dart';
import 'package:bangumi_player/features/danmaku/presentation/danmaku_controller.dart';
import 'package:dio/dio.dart';
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

class _FakeDandanApiService extends DandanApiService {
  _FakeDandanApiService() : super(Dio());

  int matchCalls = 0;
  final List<(String, String?)> searchCalls = [];
  final Map<int, String> commentPools = {};
  final Map<int, Future<String> Function()> delayedCommentLoaders = {};
  List<DandanSearchEpisodeItem> nextSearchItems = const [];

  @override
  Future<DandanMatchResult> matchVideo({
    required String fileName,
    required String fileHash,
    required int fileSize,
    required int videoDurationSeconds,
  }) async {
    matchCalls++;
    return const DandanMatchResult(isMatched: false, matches: []);
  }

  @override
  Future<List<DandanSearchEpisodeItem>> searchEpisodes({
    required String anime,
    String? episode,
  }) async {
    searchCalls.add((anime, episode));
    return nextSearchItems;
  }

  @override
  Future<String> fetchCommentsRawJson(int episodeId) async {
    final loader = delayedCommentLoaders[episodeId];
    if (loader != null) {
      return loader();
    }
    return commentPools[episodeId] ?? jsonEncode({'comments': <dynamic>[]});
  }
}

void main() {
  late AppDatabase db;
  late Directory tempDir;
  late _FakeDandanApiService fakeApi;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    tempDir = await Directory.systemTemp.createTemp('danmaku_repo_test_');
    fakeApi = _FakeDandanApiService();
  });

  tearDown(() async {
    await db.close();
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('未配置远程弹幕源时静默跳过请求，但仍为本地视频建档保续播进度', () async {
    final videoFile = File(p.join(tempDir.path, 'Jujutsu Kaisen [01].mkv'));
    await videoFile.writeAsBytes([1, 2, 3, 4]);

    final repo = DanmakuRepository(
      db: db,
      apiService: fakeApi,
      authConfigLoader: () async => const DandanAuthConfig(),
    );

    final result = await repo.loadForLocalFile(
      filePath: videoFile.path,
      fileHash16mb: 'abcd1234',
      durationSeconds: 1420,
      parsedEpisode: 1.0,
    );

    expect(result, isNotNull);
    expect(result!.skippedUnconfigured, isTrue);
    expect(fakeApi.matchCalls, equals(0));
    expect(fakeApi.searchCalls, isEmpty);

    final saved = await (db.select(db.localMediaFiles)
          ..where((t) => t.filePath.equals(videoFile.path)))
        .getSingleOrNull();
    expect(saved, isNotNull);
    expect(saved!.durationMs, equals(1420000));
  });

  test('同目录存在同名 .xml 弹幕时离线自动挂载为本地轨道', () async {
    final videoFile = File(p.join(tempDir.path, '01.mkv'));
    final xmlFile = File(p.join(tempDir.path, '01.xml'));
    await videoFile.writeAsBytes([1, 2, 3]);
    await xmlFile.writeAsString(
      '<i><d p="6.5,1,25,16777215,1700000000,0,u1,1">本地XML弹幕</d></i>',
    );

    final repo = DanmakuRepository(
      db: db,
      apiService: fakeApi,
      authConfigLoader: () async => const DandanAuthConfig(),
    );

    final result = await repo.loadForLocalFile(
      filePath: videoFile.path,
      fileHash16mb: 'hash01',
      durationSeconds: 1400,
      parsedEpisode: 1.0,
    );

    expect(result, isNotNull);
    expect(result!.matchSource, equals('local_file'));
    expect(result.tracks.single.platformKey, equals('local'));
    expect(result.comments.single.text, equals('本地XML弹幕'));
    expect(fakeApi.matchCalls, equals(0));
  });

  test('多阶段多源匹配：等价对齐「第一季/第1季/原名」、剔除第二季/粤语/剧场版，默认合并全部同季平台源并支持单源开关与删除',
      () async {
    final videoFile = File(
      p.join(
        tempDir.path,
        '[BeanSub&FZSD&VCB-Studio] Jujutsu Kaisen [01][Ma10p_1080p].mkv',
      ),
    );
    await videoFile.writeAsBytes([9, 8, 7]);

    await db.into(db.animeSubjects).insert(
          AnimeSubjectsCompanion.insert(
            bgmSubjectId: const Value(294993),
            title: '呪術廻戦',
            titleCn: const Value('咒术回战'),
          ),
        );
    await db.into(db.localMediaFiles).insert(
          LocalMediaFilesCompanion.insert(
            filePath: videoFile.path,
            fileName: p.basename(videoFile.path),
            fileSize: 3,
            fileHash16mb: 'hash01',
            bgmSubjectId: const Value(294993),
            bgmEpisodeId: const Value(990001),
            episodeSort: const Value(1.0),
          ),
        );

    fakeApi.nextSearchItems = const [
      // 干扰项：第二季、粤语配音、剧场版 0、续篇第 25 话 —— 均应被多阶段筛选剔除
      DandanSearchEpisodeItem(
        episodeId: 20001,
        animeId: 801,
        animeTitle: '咒术回战 第二季(2023)【日番】from tencent',
        episodeTitle: '【qq】 咒术回战 第2季 第1话 怀玉',
      ),
      DandanSearchEpisodeItem(
        episodeId: 20002,
        animeId: 802,
        animeTitle: '咒术回战 第一季（粤语版）(2020)【日番】from bilibili',
        episodeTitle: '【bilibili1】 第1话 两面宿傩',
      ),
      DandanSearchEpisodeItem(
        episodeId: 20003,
        animeId: 803,
        animeTitle: '剧场版 咒术回战 0(2021)【剧场版】from animeko',
        episodeTitle: '【animeko】 第1话',
      ),
      DandanSearchEpisodeItem(
        episodeId: 20004,
        animeId: 804,
        animeTitle: '咒术回战 怀玉･玉折 (续篇)(2023)【TV动画】from animeko',
        episodeTitle: '【animeko】 第25话 怀玉',
      ),
      // 正片第一季有效平台源：B站、腾讯、Animeko —— 应全部保留并默认合并
      DandanSearchEpisodeItem(
        episodeId: 10011,
        animeId: 501,
        animeTitle: '咒术回战 第一季(2020)【日番】from bilibili',
        episodeTitle: '【bilibili1】 第1话 两面宿傩',
      ),
      DandanSearchEpisodeItem(
        episodeId: 10012,
        animeId: 502,
        animeTitle: '咒术回战 第1季(2020)【动漫】from 360',
        episodeTitle: '【qq】 第1集',
      ),
      DandanSearchEpisodeItem(
        episodeId: 10013,
        animeId: 503,
        animeTitle: '咒术回战(2020)【TV动画】from animeko',
        episodeTitle: '【animeko】 第1话 两面宿傩',
      ),
    ];

    fakeApi.commentPools[10011] = jsonEncode({
      'comments': [
        {'p': '5.0,1,16777215,u_bili', 'm': 'B站弹幕1'},
        {'p': '12.0,1,16777215,u_bili', 'm': 'B站弹幕2'},
      ],
    });
    fakeApi.commentPools[10012] = jsonEncode({
      'comments': [
        {'p': '8.0,1,16777215,u_qq', 'm': '腾讯弹幕1'},
      ],
    });
    fakeApi.commentPools[10013] = jsonEncode({
      'comments': [
        {'p': '2.0,1,16777215,u_ani', 'm': 'Animeko弹幕1'},
      ],
    });

    final repo = DanmakuRepository(
      db: db,
      apiService: fakeApi,
      authConfigLoader: () async => const DandanAuthConfig(
        customProxyUrl: 'https://demo.vercel.app/secretToken',
      ),
    );

    final container = ProviderContainer(
      overrides: [danmakuRepositoryProvider.overrideWithValue(repo)],
    );
    addTearDown(container.dispose);

    final notifier = container.read(danmakuControllerProvider.notifier);
    await notifier.loadForFile(
      filePath: videoFile.path,
      fileHash16mb: 'hash01',
      durationSeconds: 1440,
      parsedEpisode: 1.0,
    );

    final state1 = container.read(danmakuControllerProvider);
    // 自定义代理下已关联 Bangumi 条目时，自动跳过冗余的 /api/v2/match 指纹请求
    expect(fakeApi.matchCalls, equals(0));
    expect(fakeApi.searchCalls.first, equals(('咒术回战', '1')));
    expect(
      state1.tracks.map((t) => t.platformKey).toList(),
      equals(['bilibili', 'animeko', 'qq']),
    );
    // 默认全部源启用并按时间排序合并（2.0s -> 5.0s -> 8.0s -> 12.0s）
    expect(
      state1.comments.map((c) => c.text).toList(),
      equals(['Animeko弹幕1', 'B站弹幕1', '腾讯弹幕1', 'B站弹幕2']),
    );
    // 每条弹幕携带所属平台代表色
    expect(
      state1.comments[1].sourceColorValue,
      equals(DanmakuPlatformMeta.bilibili.signatureColorValue),
    );

    // 停用腾讯源 -> 实时重算为 3 条
    notifier.toggleTrackEnabled('ep:10012', false);
    expect(
      container.read(danmakuControllerProvider).comments.map((c) => c.text),
      equals(['Animeko弹幕1', 'B站弹幕1', 'B站弹幕2']),
    );

    // 移除 Animeko 源 -> 列表只剩 2 个源，活跃池只剩 B站 2 条
    notifier.removeTrack('ep:10013');
    final stateAfterRemove = container.read(danmakuControllerProvider);
    expect(stateAfterRemove.tracks.length, equals(2));
    expect(
      stateAfterRemove.comments.map((c) => c.text),
      equals(['B站弹幕1', 'B站弹幕2']),
    );
  });

  test('流式增量装载：先返回的平台弹幕立即渲染可用，慢源到达后自动合并且失败源不阻塞整体', () async {
    final videoFile = File(p.join(tempDir.path, 'Jujutsu Kaisen 01.mkv'));
    await videoFile.writeAsBytes([1, 2, 3]);

    await db.into(db.animeSubjects).insert(
          AnimeSubjectsCompanion.insert(
            bgmSubjectId: const Value(294993),
            title: '呪術廻戦',
            titleCn: const Value('咒术回战'),
          ),
        );
    await db.into(db.localMediaFiles).insert(
          LocalMediaFilesCompanion.insert(
            filePath: videoFile.path,
            fileName: p.basename(videoFile.path),
            fileSize: 3,
            fileHash16mb: 'hash01',
            bgmSubjectId: const Value(294993),
            bgmEpisodeId: const Value(990001),
            episodeSort: const Value(1.0),
          ),
        );

    fakeApi.nextSearchItems = const [
      DandanSearchEpisodeItem(
        episodeId: 30001,
        animeId: 501,
        animeTitle: '咒术回战(2020)【TV动画】from bilibili',
        episodeTitle: '【bilibili1】 第1话 两面宿傩',
      ),
      DandanSearchEpisodeItem(
        episodeId: 30002,
        animeId: 502,
        animeTitle: '咒术回战 第1季(2020)【2D动漫】from tencent',
        episodeTitle: '【qq】 第1话 两面宿傩',
      ),
      DandanSearchEpisodeItem(
        episodeId: 30003,
        animeId: 503,
        animeTitle: '咒术回战(2020)【2D动漫】from iqiyi',
        episodeTitle: '【qiyi】 第1集 两面宿傩',
      ),
    ];

    fakeApi.commentPools[30001] = jsonEncode({
      'comments': [
        {'p': '3.0,1,16777215,u_bili', 'm': '快源B站弹幕'},
      ],
    });
    final slowQqCompleter = Completer<String>();
    fakeApi.delayedCommentLoaders[30002] = () => slowQqCompleter.future;
    fakeApi.delayedCommentLoaders[30003] =
        () => Future<String>.error(Exception('模拟单源网络波动'));

    final repo = DanmakuRepository(
      db: db,
      apiService: fakeApi,
      authConfigLoader: () async => const DandanAuthConfig(
        customProxyUrl: 'https://demo.vercel.app/secretToken',
      ),
    );
    final container = ProviderContainer(
      overrides: [danmakuRepositoryProvider.overrideWithValue(repo)],
    );
    addTearDown(container.dispose);

    final notifier = container.read(danmakuControllerProvider.notifier);
    final loadFuture = notifier.loadForFile(
      filePath: videoFile.path,
      fileHash16mb: 'hash01',
      durationSeconds: 1440,
      parsedEpisode: 1.0,
    );

    // 让事件循环推进到第 1 个快源（B站）完成、第 2 个慢源（腾讯）尚在等待中
    await Future<void>.delayed(const Duration(milliseconds: 20));
    final midState = container.read(danmakuControllerProvider);
    expect(midState.isLoading, isTrue);
    expect(midState.pendingTrackTotal, equals(3));
    expect(midState.tracks.map((t) => t.platformKey), equals(['bilibili']));
    expect(midState.comments.map((c) => c.text), equals(['快源B站弹幕']));

    // 释放慢源（腾讯），第 3 源（爱奇艺）抛异常应被安全隔离
    slowQqCompleter.complete(
      jsonEncode({
        'comments': [
          {'p': '1.0,1,16777215,u_qq', 'm': '后到腾讯弹幕'},
        ],
      }),
    );
    await loadFuture;

    final finalState = container.read(danmakuControllerProvider);
    expect(finalState.isLoading, isFalse);
    expect(
      finalState.tracks.map((t) => t.platformKey),
      equals(['bilibili', 'qq']),
    );
    expect(
      finalState.comments.map((c) => c.text),
      equals(['后到腾讯弹幕', '快源B站弹幕']),
    );
  });

  test('未入库独立本地视频直接播放时：自动通过只读番名提示解析中文名挂载多源弹幕，且不越权写入媒体库 bgmSubjectId',
      () async {
    final showDir = Directory(p.join(tempDir.path, 'UnboundShow'))
      ..createSync();
    final danmakuSubDir = Directory(p.join(showDir.path, 'Danmaku'))
      ..createSync();
    final videoFile = File(
      p.join(
        showDir.path,
        '[BeanSub&VCB-Studio] Jujutsu Kaisen [01][1080p].mkv',
      ),
    );
    await videoFile.writeAsBytes([4, 5, 6]);
    await File(p.join(danmakuSubDir.path, '01.xml')).writeAsString(
      '<i><d p="1.5,1,25,16777215,1700000000,0,u_loc,1">子目录本地XML</d></i>',
    );

    fakeApi.nextSearchItems = const [
      DandanSearchEpisodeItem(
        episodeId: 40001,
        animeId: 501,
        animeTitle: '咒术回战(2020)【TV动画】from bilibili',
        episodeTitle: '【bilibili1】 第1话 两面宿傩',
      ),
    ];
    fakeApi.commentPools[40001] = jsonEncode({
      'comments': [
        {'p': '4.0,1,16777215,u_bili', 'm': '自动匹配的在线B站弹幕'},
      ],
    });

    final hintedQueries = <String>[];
    final repo = DanmakuRepository(
      db: db,
      apiService: fakeApi,
      authConfigLoader: () async => const DandanAuthConfig(
        customProxyUrl: 'https://demo.vercel.app/secretToken',
      ),
      titleHintResolver: (rawKeyword) async {
        hintedQueries.add(rawKeyword);
        if (rawKeyword.toLowerCase().contains('jujutsu kaisen')) {
          return const ['咒术回战', '呪術廻戦'];
        }
        return const [];
      },
    );

    final result = await repo.loadForLocalFile(
      filePath: videoFile.path,
      fileHash16mb: 'unbound_hash',
      durationSeconds: 1420,
      parsedEpisode: 1.0,
    );

    expect(result, isNotNull);
    expect(hintedQueries, contains('Jujutsu Kaisen'));
    expect(fakeApi.searchCalls.first, equals(('咒术回战', '1')));
    expect(
      result!.tracks.map((t) => t.platformKey).toList(),
      equals(['local', 'bilibili']),
    );
    expect(
      result.comments.map((c) => c.text).toList(),
      equals(['子目录本地XML', '自动匹配的在线B站弹幕']),
    );

    // 验证未越权跳过媒体库确认步骤写入 bgmSubjectId 或 dandanAnimeId
    final mediaRow = await (db.select(db.localMediaFiles)
          ..where((t) => t.filePath.equals(videoFile.path)))
        .getSingle();
    expect(mediaRow.bgmSubjectId, isNull);
    expect(mediaRow.dandanAnimeId, isNull);
  });

  test('两层搜刮：已手动关联 Bangumi #77756 的 OVA.mp4 绕过文件名，凭 bgmSubjectId 与 OVA/续篇放行精准拉取弹幕',
      () async {
    final ovaFile = File(p.join(tempDir.path, 'OVA.mp4'));
    await ovaFile.writeAsBytes([7, 7, 7]);

    await db.into(db.animeSubjects).insert(
          AnimeSubjectsCompanion.insert(
            bgmSubjectId: const Value(77756),
            title: '生徒会の一存 Lv.2 EX',
            titleCn: const Value('学生会的一己之见 Lv.2 EX'),
            totalEpisodes: const Value(1),
          ),
        );
    await db.into(db.localMediaFiles).insert(
          LocalMediaFilesCompanion.insert(
            filePath: ovaFile.path,
            fileName: 'OVA.mp4',
            fileSize: 3,
            fileHash16mb: 'ova_hash',
            bgmSubjectId: const Value(77756),
            bgmEpisodeId: const Value(294007),
            episodeSort: const Value(1.0),
            matchSource: const Value('manual'),
          ),
        );

    fakeApi.nextSearchItems = const [
      // 同系列正片干扰项（不同 subjectId、不同标题）
      DandanSearchEpisodeItem(
        episodeId: 10002,
        animeId: 48289,
        animeTitle: '学生会的一己之见 Lv.2(2013)【TV动画】from animeko',
        episodeTitle: '【animeko】 第1话 杉崎纯爱手札',
      ),
      // 真实命中的 OVA 条目（animeId == bgmSubjectId，带 (续篇) 与 【OVA】）
      DandanSearchEpisodeItem(
        episodeId: 10012,
        animeId: 77756,
        animeTitle: '学生会的一己之见 Lv.2 EX (续篇)(2013)【OVA】from animeko',
        episodeTitle: '【animeko】 第1话 送礼的学生会',
      ),
      // 非 animeko 来源且带 (续篇) 与 【OVA】 的同名条目也应放行保留
      DandanSearchEpisodeItem(
        episodeId: 10099,
        animeId: 999999,
        animeTitle: '学生会的一己之见 Lv.2 EX (续篇)(2013)【OVA】from bilibili',
        episodeTitle: '【bilibili1】 第1话 送礼的学生会',
      ),
    ];

    fakeApi.commentPools[10012] = jsonEncode({
      'comments': [
        {'p': '989.85,1,16777215,u1', 'm': '什么时候能有第三季呀'},
      ],
    });
    fakeApi.commentPools[10099] = jsonEncode({
      'comments': [
        {'p': '12.0,1,16777215,u2', 'm': 'B站OVA弹幕'},
      ],
    });

    final repo = DanmakuRepository(
      db: db,
      apiService: fakeApi,
      authConfigLoader: () async => const DandanAuthConfig(
        customProxyUrl: 'https://demo.vercel.app/secretToken',
      ),
    );

    final result = await repo.loadForLocalFile(
      filePath: ovaFile.path,
      fileHash16mb: 'ova_hash',
      durationSeconds: 1500,
      parsedEpisode: null,
    );

    expect(result, isNotNull);
    expect(fakeApi.matchCalls, equals(0));
    expect(fakeApi.searchCalls.first, equals(('学生会的一己之见 Lv.2 EX', '1')));
    expect(
      result!.tracks.map((t) => t.episodeId).toList(),
      equals([10099, 10012]),
    );
    expect(
      result.comments.map((c) => c.text).toList(),
      equals(['B站OVA弹幕', '什么时候能有第三季呀']),
    );
  });

  test('已关联 Bangumi 第 0 话（episodeSort == 0）时允许检索第 0 话弹幕', () async {
    final ep0File = File(p.join(tempDir.path, 'SP0.mp4'));
    await ep0File.writeAsBytes([1, 2]);

    await db.into(db.animeSubjects).insert(
          AnimeSubjectsCompanion.insert(
            bgmSubjectId: const Value(48289),
            title: '生徒会の一存 Lv.2',
            titleCn: const Value('学生会的一己之见 Lv.2'),
            totalEpisodes: const Value(10),
          ),
        );
    await db.into(db.localMediaFiles).insert(
          LocalMediaFilesCompanion.insert(
            filePath: ep0File.path,
            fileName: 'SP0.mp4',
            fileSize: 2,
            fileHash16mb: 'ep0_hash',
            bgmSubjectId: const Value(48289),
            bgmEpisodeId: const Value(200000),
            episodeSort: const Value(0.0),
          ),
        );

    fakeApi.nextSearchItems = const [
      DandanSearchEpisodeItem(
        episodeId: 10013,
        animeId: 5151909,
        animeTitle: '学生会的一己之见 Lv.2(2012)【WEB动画】from bilibili',
        episodeTitle: '【bilibili1】 第0话 杉崎纯爱手札',
      ),
    ];
    fakeApi.commentPools[10013] = jsonEncode({
      'comments': [
        {'p': '5.0,1,16777215,u_bili', 'm': '第0话弹幕'},
      ],
    });

    final repo = DanmakuRepository(
      db: db,
      apiService: fakeApi,
      authConfigLoader: () async => const DandanAuthConfig(
        customProxyUrl: 'https://demo.vercel.app/secretToken',
      ),
    );

    final result = await repo.loadForLocalFile(
      filePath: ep0File.path,
      fileHash16mb: 'ep0_hash',
      durationSeconds: 1400,
    );

    expect(result, isNotNull);
    expect(fakeApi.searchCalls.first, equals(('学生会的一己之见 Lv.2', '0')));
    expect(result!.comments.single.text, equals('第0话弹幕'));
  });

  test('danmu_api v1.23.0: (N/A) 年份归一化不误杀 5dm/lanerc，且完整拉取 11 平台并按动漫优先排序', () async {
    final epFile = File(p.join(tempDir.path, 'FX - 04.mkv'))
      ..writeAsBytesSync([1, 2, 3]);

    await db.into(db.animeSubjects).insert(
          AnimeSubjectsCompanion.insert(
            bgmSubjectId: const Value(500001),
            title: 'FX戦士くるみちゃん',
            titleCn: const Value('FX战士久留美'),
          ),
        );
    await db.into(db.localMediaFiles).insert(
          LocalMediaFilesCompanion.insert(
            filePath: epFile.path,
            fileName: 'FX - 04.mkv',
            fileSize: 3,
            fileHash16mb: 'fx_hash_04',
            bgmSubjectId: const Value(500001),
            bgmEpisodeId: const Value(500004),
            episodeSort: const Value(4.0),
          ),
        );

    // 故意乱序注入 11 个源，其中 5dm / lanerc 带 (N/A) 与 （N/A） 无年份标记
    fakeApi.nextSearchItems = const [
      DandanSearchEpisodeItem(
        episodeId: 2011,
        animeId: 3011,
        animeTitle: 'FX战士久留美(2026)【动漫】from imgo',
        episodeTitle: '【imgo】 第4集',
      ),
      DandanSearchEpisodeItem(
        episodeId: 2010,
        animeId: 3010,
        animeTitle: 'FX战士久留美(2026)【动漫】from iqiyi',
        episodeTitle: '【iqiyi】 第4集',
      ),
      DandanSearchEpisodeItem(
        episodeId: 2009,
        animeId: 3009,
        animeTitle: 'FX战士久留美(2026)【动漫】from tencent',
        episodeTitle: '【qq】 第4集',
      ),
      DandanSearchEpisodeItem(
        episodeId: 2008,
        animeId: 3008,
        animeTitle: 'FX战士久留美(N/A)【日漫】from 5dm',
        episodeTitle: '【5dm】 第04集',
      ),
      DandanSearchEpisodeItem(
        episodeId: 2007,
        animeId: 3007,
        animeTitle: 'FX战士久留美（N/A）【日漫】from lanerc',
        episodeTitle: '【lanerc】 第04集',
      ),
      DandanSearchEpisodeItem(
        episodeId: 2006,
        animeId: 3006,
        animeTitle: 'FX战士久留美(2026)【日漫】from jcy',
        episodeTitle: '【jcy】 第04集',
      ),
      DandanSearchEpisodeItem(
        episodeId: 2005,
        animeId: 3005,
        animeTitle: 'FX战士久留美(2026)【动漫】from dongmanguo',
        episodeTitle: '【dongmanguo】 第04集',
      ),
      DandanSearchEpisodeItem(
        episodeId: 2004,
        animeId: 3004,
        animeTitle: 'FX战士久留美(2026)【TV动画】from animeko',
        episodeTitle: '【animeko】 第4话',
      ),
      DandanSearchEpisodeItem(
        episodeId: 2003,
        animeId: 3003,
        animeTitle: 'FX战士久留美(2026)【TV动画】from bahamut',
        episodeTitle: '【bahamut】 第4集',
      ),
      DandanSearchEpisodeItem(
        episodeId: 2002,
        animeId: 3002,
        animeTitle: 'FX战士久留美(2026)【TV动画】from bilibili',
        episodeTitle: '【bilibili】 第4话',
      ),
      DandanSearchEpisodeItem(
        episodeId: 2001,
        animeId: 3001,
        animeTitle: 'FX战士久留美(2026)【TV动画】from dandan',
        episodeTitle: '【dandan】 第4话',
      ),
    ];

    for (var id = 2001; id <= 2011; id++) {
      fakeApi.commentPools[id] = jsonEncode({
        'comments': [
          {'p': '${id - 2000}.0,1,16777215,u_$id', 'm': '源$id专属弹幕'},
        ],
      });
    }

    final repo = DanmakuRepository(
      db: db,
      apiService: fakeApi,
      authConfigLoader: () async => const DandanAuthConfig(
        customProxyUrl: 'https://demo.vercel.app/secretToken',
      ),
    );

    final result = await repo.loadForLocalFile(
      filePath: epFile.path,
      fileHash16mb: 'fx_hash_04',
      durationSeconds: 1440,
      parsedEpisode: 4.0,
    );

    expect(result, isNotNull);
    expect(result!.tracks.length, equals(11));
    expect(
      result.tracks.map((t) => t.platformKey).toList(),
      equals([
        'dandan',
        'bilibili',
        'bahamut',
        'animeko',
        'dongmanguo',
        'jcy',
        'lanerc',
        '5dm',
        'qq',
        'iqiyi',
        'imgo',
      ]),
    );
    expect(
      result.tracks.firstWhere((t) => t.platformKey == 'dongmanguo').platformLabel,
      equals('动漫共和国'),
    );
    expect(
      result.tracks.firstWhere((t) => t.platformKey == 'jcy').platformLabel,
      equals('囧次元'),
    );
    expect(
      result.tracks.firstWhere((t) => t.platformKey == 'lanerc').platformLabel,
      equals('Lanerc'),
    );
    expect(
      result.tracks.firstWhere((t) => t.platformKey == '5dm').platformLabel,
      equals('5dm'),
    );
  });

  test('DanmakuLoadResult.mergeEnabledTracks 仅跨不同轨道轻量去重，保留同轨正常刷屏与高优来源', () {
    final dandanTrack = DanmakuSourceTrack(
      id: 'ep:1',
      episodeId: 1,
      platformKey: 'dandan',
      platformLabel: '弹弹play',
      signatureColorValue: DanmakuPlatformMeta.dandan.signatureColorValue,
      animeTitle: '测试番剧',
      episodeTitle: '第1话',
      comments: [
        // 同轨正常刷屏 3 条（时间非常接近）-> 必须全部保留！
        DanmakuComment(
          timeSeconds: 10.0,
          mode: DanmakuMode.scroll,
          colorValue: 0xFFFFFFFF,
          userId: 'u1',
          text: '前方高能',
          sourceId: 'ep:1',
          sourceColorValue: DanmakuPlatformMeta.dandan.signatureColorValue,
        ),
        DanmakuComment(
          timeSeconds: 10.3,
          mode: DanmakuMode.scroll,
          colorValue: 0xFFFFFFFF,
          userId: 'u2',
          text: '前方高能',
          sourceId: 'ep:1',
          sourceColorValue: DanmakuPlatformMeta.dandan.signatureColorValue,
        ),
        DanmakuComment(
          timeSeconds: 10.6,
          mode: DanmakuMode.scroll,
          colorValue: 0xFFFFFFFF,
          userId: 'u3',
          text: '前方高能',
          sourceId: 'ep:1',
          sourceColorValue: DanmakuPlatformMeta.dandan.signatureColorValue,
        ),
        DanmakuComment(
          timeSeconds: 20.0,
          mode: DanmakuMode.scroll,
          colorValue: 0xFFFFFFFF,
          userId: 'u4',
          text: 'Hello   World',
          sourceId: 'ep:1',
          sourceColorValue: DanmakuPlatformMeta.dandan.signatureColorValue,
        ),
      ],
    );

    final biliTrack = DanmakuSourceTrack(
      id: 'ep:2',
      episodeId: 2,
      platformKey: 'bilibili',
      platformLabel: 'B站',
      signatureColorValue: DanmakuPlatformMeta.bilibili.signatureColorValue,
      animeTitle: '测试番剧',
      episodeTitle: '第1话',
      comments: [
        // 跨轨重复（与 dandan 10.6s 差 0.4s，同模式同文本）-> 应被去重丢弃
        DanmakuComment(
          timeSeconds: 11.0,
          mode: DanmakuMode.scroll,
          colorValue: 0xFFFFFFFF,
          userId: 'b1',
          text: '  前方高能  ',
          sourceId: 'ep:2',
          sourceColorValue: DanmakuPlatformMeta.bilibili.signatureColorValue,
        ),
        // 跨轨大小写/多空格重复（与 dandan 20.0s 差 1.2s）-> 应被去重丢弃
        DanmakuComment(
          timeSeconds: 21.2,
          mode: DanmakuMode.scroll,
          colorValue: 0xFFFFFFFF,
          userId: 'b2',
          text: 'hello world',
          sourceId: 'ep:2',
          sourceColorValue: DanmakuPlatformMeta.bilibili.signatureColorValue,
        ),
        // 同文本但模式不同（top vs scroll）-> 保留
        DanmakuComment(
          timeSeconds: 10.5,
          mode: DanmakuMode.top,
          colorValue: 0xFFFFFFFF,
          userId: 'b3',
          text: '前方高能',
          sourceId: 'ep:2',
          sourceColorValue: DanmakuPlatformMeta.bilibili.signatureColorValue,
        ),
        // 同文本同模式但时间差 > 1.5s（30.0s）-> 保留
        DanmakuComment(
          timeSeconds: 30.0,
          mode: DanmakuMode.scroll,
          colorValue: 0xFFFFFFFF,
          userId: 'b4',
          text: '前方高能',
          sourceId: 'ep:2',
          sourceColorValue: DanmakuPlatformMeta.bilibili.signatureColorValue,
        ),
      ],
    );

    // 故意把低优的 biliTrack 放在列表前面，验证仍严格按平台优先级保留 dandanTrack 的条目
    final merged = DanmakuLoadResult.mergeEnabledTracks([biliTrack, dandanTrack]);

    // dandan 4 条全保留 + bilibili 仅保留不同模式 (10.5s) 与超时窗 (30.0s) 共 2 条 = 6 条
    expect(merged.length, equals(6));
    final scrollHighEnergyAt10 = merged.where(
      (c) =>
          c.text.trim() == '前方高能' &&
          c.mode == DanmakuMode.scroll &&
          c.timeSeconds < 15.0,
    );
    expect(scrollHighEnergyAt10.length, equals(3));
    expect(
      scrollHighEnergyAt10.every((c) => c.sourceId == 'ep:1'),
      isTrue,
    );
    expect(
      merged.any(
        (c) => c.sourceId == 'ep:2' && c.mode == DanmakuMode.top && c.timeSeconds == 10.5,
      ),
      isTrue,
    );
    expect(
      merged.any((c) => c.sourceId == 'ep:2' && c.timeSeconds == 30.0),
      isTrue,
    );

    // 停用 dandan 后，bilibili 的全部 4 条弹幕立即完整恢复
    final biliOnly = DanmakuLoadResult.mergeEnabledTracks([
      biliTrack,
      dandanTrack.copyWith(enabled: false),
    ]);
    expect(biliOnly.length, equals(4));
  });
}
