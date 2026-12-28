import 'dart:convert';
import 'dart:io';

import 'package:bangumi_player/core/database/app_database.dart';
import 'package:bangumi_player/features/bangumi/data/bangumi_api_service.dart';
import 'package:bangumi_player/features/bangumi/data/bangumi_repository.dart';
import 'package:bangumi_player/features/bangumi/domain/bangumi_models.dart';
import 'package:bangumi_player/features/danmaku/data/dandan_api_service.dart';
import 'package:bangumi_player/features/danmaku/data/danmaku_repository.dart';
import 'package:bangumi_player/features/library/data/library_repository.dart';
import 'package:bangumi_player/features/library/data/library_scanner.dart';
import 'package:bangumi_player/features/library/domain/episode_match.dart';
import 'package:bangumi_player/features/settings/data/settings_repository.dart';
import 'package:dio/dio.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

const _subject = BangumiSubject(id: 111, name: '作品', nameCn: '动画');
BangumiEpisode _ep(int n) => BangumiEpisode(
  id: 1000 + n,
  subjectId: 111,
  type: 0,
  sort: n.toDouble(),
  name: '第 $n 话',
);

class _Catalog extends Fake implements BangumiApiService {
  int calls = 0;
  int searchCalls = 0;
  @override
  Future<List<BangumiSubject>> searchAnime(String input) async {
    searchCalls++;
    return [_subject];
  }

  @override
  Future<List<BangumiEpisode>> getMainEpisodes(int subjectId) async {
    calls++;
    expect(subjectId, 111);
    return [_ep(1), _ep(2), _ep(3)];
  }
}

class _Settings extends Fake implements SettingsRepository {}

class _CatalogWithSpecials extends _Catalog {
  @override
  Future<List<BangumiEpisode>> getSpecialEpisodes(int subjectId) async => [
    const BangumiEpisode(
      id: 2001,
      subjectId: 111,
      type: 1,
      sort: 1,
      name: 'SP 1',
    ),
  ];
}

void main() {
  late AppDatabase db;
  late Directory root;
  late LibraryRepository repo;
  late _Catalog api;
  setUp(() async {
    root = await Directory.systemTemp.createTemp('bangumi_binding_');
    db = AppDatabase(NativeDatabase.memory());
    api = _Catalog();
    repo = LibraryRepository(db: db, catalog: api);
  });
  tearDown(() async {
    await db.close();
    await root.delete(recursive: true);
  });
  Future<File> add(String filename) async {
    final file = File(p.join(root.path, filename));
    await file.parent.create(recursive: true);
    return file.writeAsString('测试视频', encoding: utf8);
  }

  test('旧版数据库只增加规则表，已存在的目录保留原编号和路径', () async {
    await db.close();
    db = AppDatabase(
      NativeDatabase.memory(
        setup: (db) {
          db.execute(
            'CREATE TABLE library_folders (id INTEGER PRIMARY KEY, path TEXT, name TEXT, last_scanned_at INTEGER)',
          );
          db.execute(
            "INSERT INTO library_folders VALUES (7, '/local', '番剧', NULL)",
          );
          db.execute('PRAGMA user_version = 1');
        },
      ),
    );
    expect(await db.select(db.folderBindings).get(), isEmpty);
    final folder = await db.select(db.libraryFolders).getSingle();
    expect(folder.id, 7);
    expect(folder.path, '/local');
  });

  test('字幕组文件按标题分组，手动预览不写库，确认后才映射正片及目录', () async {
    await add(
      '[BeanSub&FZSD&VCB-Studio] Jujutsu Kaisen [01][Ma10p_1080p][x265_flac].mkv',
    );
    await add('[字幕组] Jujutsu Kaisen [02v2][1080p].mkv');
    final group = (await repo.inspect(root.path)).single;
    expect(group.keyword, 'Jujutsu Kaisen');
    expect(group.files, hasLength(2));
    expect((await repo.loadSnapshot()).folders, isEmpty);
    expect(await db.select(db.localMediaFiles).get(), isEmpty);
    final count = await repo.confirm(group, _subject, [_ep(1), _ep(2)], 0);
    expect(count, 2);
    final result = await repo.loadSnapshot();
    expect(result.folders.single.path, root.path);
    expect(result.animeGroups.single.episodes.map((e) => e.bgmEpisodeId), [
      1001,
      1002,
    ]);
    expect(await repo.inspect(root.path), isEmpty);
    expect(api.calls, 0);
    expect(await db.select(db.syncQueue).get(), isEmpty);
  });

  test('首次扫描不写入推断，已确认目录按偏移补新集，其他季或子目录不继承', () async {
    await add('动画 S02E25.mp4');
    final folder = await repo.addFolder(root.path);
    await repo.scanFolder(folder);
    expect(api.calls, 0);
    final pending = (await repo.loadSnapshot()).pending.single;
    expect(pending.preview([_ep(1)], 0).single.episode, isNull);
    await db
        .update(db.localMediaFiles)
        .write(
          const LocalMediaFilesCompanion(
            lastPositionMs: Value(27000),
            dandanEpisodeId: Value(222),
            matchSource: Value('manual'),
          ),
        );
    await repo.confirm(pending, _subject, [_ep(1)], -24);
    await add('动画 S02E26.mp4');
    await add('动画 S02E27.mp4');
    await add('动画 S03E25.mp4');
    await add('别的作品 S02E25.mp4');
    await add('子目录/动画 S02E25.mp4');
    await repo.scanFolder(folder);
    expect(api.calls, 1);
    final snapshot = await repo.loadSnapshot();
    final episodes = snapshot.animeGroups.single.episodes;
    expect(episodes.map((e) => e.bgmEpisodeId), [1001, 1002, 1003]);
    expect(episodes.first.lastPositionMs, 27000);
    expect(episodes.first.dandanEpisodeId, 222);
    expect(episodes.first.matchSource, 'manual');
    expect(snapshot.unmatchedFiles.length, 3);
    await repo.scanFolder(folder);
    expect(api.calls, 1);
    await repo.removeFolder(folder.id);
    expect(await db.select(db.folderBindings).get(), isEmpty);
    expect(await db.select(db.localMediaFiles).get(), hasLength(6));
  });

  test('括号中的季度与作品名参与分组，避免同一目录跨季套用规则', () async {
    for (final file in [
      '[组][作品甲][S01][01].mkv',
      '[组][作品甲][S02][02].mkv',
      '[组][作品乙][S02][01].mkv',
      '[组][作品乙][S02][02].mkv',
    ]) {
      await add(file);
    }
    final groups = await repo.inspect(root.path);
    expect(groups.length, 3);
    expect(groups.where((g) => g.keyword == '作品乙').single.files.length, 2);
  });

  test('纯数字文件从目录提取名称，跨作品或重复剧集不能确认', () async {
    await add('番剧名/Season 2/01.mkv');
    final group = (await repo.inspect(root.path)).single;
    expect(group.keyword, '番剧名');
    expect(group.preview([_ep(1), _ep(1)], 0).single.episode, isNull);
    await expectLater(
      repo.confirm(group, const BangumiSubject(id: 222, name: '其他'), [
        _ep(1),
      ], 0),
      throwsStateError,
    );
    expect(await db.select(db.libraryFolders).get(), isEmpty);
    expect(await db.select(db.folderBindings).get(), isEmpty);
    expect(await db.select(db.animeSubjects).get(), isEmpty);
  });

  test('特典、合并集、未知编号与越界话数跳过，文件变更时整个预览失效', () async {
    for (final name in [
      'NCOP [01].mkv',
      '动画 [01-02].mkv',
      'OVA [01].mp4',
      '动画 [08].mp4',
      '无编号.mp4',
    ]) {
      await add(name);
    }
    final groups = VideoGroup.split(
      await LibraryScanner.scanDirectory(root.path),
    );
    expect(
      groups
          .expand((group) => group.preview([_ep(1)], 0))
          .every((m) => m.episode == null),
      isTrue,
    );
    final changed = await add('第一季/01.mkv');
    final group = (await repo.inspect(changed.parent.path)).single;
    await changed.writeAsString('文件发生改变', encoding: utf8);
    await expectLater(
      repo.confirm(group, _subject, [_ep(1)], 0),
      throwsStateError,
    );
    expect(await db.select(db.localMediaFiles).get(), isEmpty);
  });

  test('检索只发送作品关键词，正片接口排除跨条目、非正片和无效数据', () async {
    final dio = Dio();
    addTearDown(() => dio.close(force: true));
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          final search = options.path == '/v0/search/subjects';
          if (search) {
            expect(options.data, {
              'keyword': '片名',
              'filter': {
                'type': [2],
              },
            });
          } else {
            expect(options.path, '/v0/episodes');
            expect(options.queryParameters['subject_id'], 111);
            expect(options.queryParameters['type'], 0);
          }
          handler.resolve(
            Response<Map<String, dynamic>>(
              requestOptions: options,
              data: {
                'data': search
                    ? [
                        {'id': 111, 'type': 2, 'name': '片名'},
                        {'id': 222, 'type': 1, 'name': '书籍'},
                      ]
                    : [
                        {'id': 123, 'subject_id': 111, 'type': 0, 'sort': 1},
                        {'id': 124, 'subject_id': 112, 'type': 0, 'sort': 1},
                        {'id': 125, 'subject_id': 111, 'type': 1, 'sort': 1},
                        {'id': 126, 'subject_id': 111, 'type': 0},
                      ],
              },
            ),
          );
        },
      ),
    );
    final catalog = BangumiApiService(dio);
    await expectLater(catalog.searchAnime('/用户/媒体库'), throwsFormatException);
    expect((await catalog.searchAnime('片名')).single.id, 111);
    expect((await catalog.getMainEpisodes(111)).single.id, 123);
  });

  test('播放时弹幕相似候选不能跳过媒体库的确认步骤', () async {
    final file = await add('动画 [01].mkv');
    final folder = await repo.addFolder(root.path);
    await repo.scanFolder(folder);
    final dio = Dio();
    addTearDown(() => dio.close(force: true));
    var calls = 0;
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (request, handler) {
          calls++;
          expect(request.path, '/api/v2/match');
          handler.resolve(
            Response<Map<String, dynamic>>(
              requestOptions: request,
              data: {
                'isMatched': false,
                'matches': [
                  {'animeId': 66, 'episodeId': 123},
                ],
              },
            ),
          );
        },
      ),
    );
    final dandan = DandanApiService(dio);
    final danmaku = DanmakuRepository(db: db, apiService: dandan);
    final media = await db.select(db.localMediaFiles).getSingle();
    expect(
      await danmaku.loadForLocalFile(
        filePath: file.path,
        fileHash16mb: media.fileHash16mb,
        durationSeconds: 300,
      ),
      isNull,
    );
    await BangumiRepository(
      db: db,
      bangumiApi: api,
      dandanApi: dandan,
      settingsRepo: _Settings(),
    ).resolveAndCacheMapping(
      filePath: file.path,
      dandanAnimeId: 66,
      episodeSort: 1,
    );
    final after = await db.select(db.localMediaFiles).getSingle();
    expect(after.bgmSubjectId, isNull);
    expect(after.dandanAnimeId, isNull);
    expect(calls, 1);
  });

  test('OVA 等自动跳过文件支持手动指定正片或 SP 剧集关联，且不锁死公共目录自动规则', () async {
    final ovaFile = await add('OVA.mp4');
    final group = (await repo.inspect(root.path)).single;
    final ep1 = _ep(1);
    const sp1 = BangumiEpisode(
      id: 2001,
      subjectId: 111,
      type: 1,
      sort: 1,
      name: 'SP 特典',
    );

    // 默认自动匹配仍保守跳过 OVA.mp4
    final autoMatch = group.preview([ep1, sp1], 0).single;
    expect(autoMatch.episode, isNull);
    expect(autoMatch.reason, '特典或多集文件');

    // 手动指定 SP 剧集后立即匹配成功并标记 isManual
    final manualMap = <String, BangumiEpisode?>{ovaFile.path: sp1};
    final manualMatch = group
        .preview([ep1, sp1], 0, manualSelections: manualMap)
        .single;
    expect(manualMatch.episode?.id, 2001);
    expect(manualMatch.isManual, isTrue);

    // 确认落库：关联到目标条目与 SP 集，matchSource 为 manual，且不写入目录自动绑定规则
    final count = await repo.confirm(
      group,
      _subject,
      [ep1, sp1],
      0,
      manualSelections: manualMap,
    );
    expect(count, 1);
    final media = await db.select(db.localMediaFiles).getSingle();
    expect(media.bgmSubjectId, 111);
    expect(media.bgmEpisodeId, 2001);
    expect(media.matchSource, 'manual');
    expect(await db.select(db.folderBindings).get(), isEmpty);
  });

  test('pruneMissingFiles 自动清理已删除的孤立或目录视频记录，但不误删未挂载外接卷', () async {
    final existingFile = await add('保留.mp4');
    final deletedFile = await add('OVA.mp4');

    await db
        .into(db.localMediaFiles)
        .insert(
          LocalMediaFilesCompanion.insert(
            filePath: existingFile.path,
            fileName: '保留.mp4',
            fileSize: 12,
            fileHash16mb: 'h1',
          ),
        );
    await db
        .into(db.localMediaFiles)
        .insert(
          LocalMediaFilesCompanion.insert(
            filePath: deletedFile.path,
            fileName: 'OVA.mp4',
            fileSize: 12,
            fileHash16mb: 'h2',
          ),
        );
    await db
        .into(db.localMediaFiles)
        .insert(
          LocalMediaFilesCompanion.insert(
            filePath: '/Volumes/__unmounted_test_disk_999__/EP01.mkv',
            fileName: 'EP01.mkv',
            fileSize: 12,
            fileHash16mb: 'h3',
          ),
        );

    await deletedFile.delete();
    final pruned = await repo.pruneMissingFiles();
    expect(pruned, 1);

    final remaining = await db.select(db.localMediaFiles).get();
    expect(
      remaining.map((f) => f.fileName).toList(),
      unorderedEquals(['保留.mp4', 'EP01.mkv']),
    );
  });

  test(
    'autoScrapePending 静默自动保存可明确匹配的作品集数，跳过 OVA.mp4 与 SPs/NCOP 且不发多余检索请求',
    () async {
      await add('动画 [01].mp4');
      await add('OVA.mp4');
      await add('SPs/[Group] Jujutsu Kaisen [NCOP01_EP01-02].mkv');
      await add('SPs/[Group] Jujutsu Kaisen [Juju Sanpo 03].mkv');
      final folder = await repo.addFolder(root.path);
      await repo.scanFolder(folder);

      final summary = await repo.autoScrapePending();
      expect(summary.matchedFiles, 1);
      expect(summary.matchedGroups, 1);
      expect(summary.remainingFiles, 3);
      // 仅对「动画 [01].mp4」发起 1 次检索，绝不对 OVA / NCOP / SPs 发无效请求
      expect(api.searchCalls, 1);

      final snap = await repo.loadSnapshot();
      expect(snap.animeGroups.single.episodes.single.fileName, '动画 [01].mp4');
      expect(
        snap.unmatchedFiles.every(
          (f) => VideoGroup.isExtraMediaPath(f.filePath),
        ),
        isTrue,
      );
    },
  );

  test('autoScrapePending 将正片同目录的 SPnn 文件自动对应到 Bangumi 唯一同编号 SP 章节', () async {
    final spApi = _CatalogWithSpecials();
    repo = LibraryRepository(db: db, catalog: spApi);
    await add('[VCB-Studio] 动画 [01][Ma10p_1080p].mkv');
    await add('[VCB-Studio] 动画 [SP01][Ma10p_1080p].mkv');
    await add('[VCB-Studio] 动画 [SP02][Ma10p_1080p].mkv');
    await add('SPs/[VCB-Studio] 动画 [NCOP][Ma10p_1080p].mkv');
    final folder = await repo.addFolder(root.path);
    await repo.scanFolder(folder);

    final summary = await repo.autoScrapePending();
    expect(summary.matchedFiles, 2);

    final linked = {
      for (final f in await db.select(db.localMediaFiles).get())
        p.basename(f.filePath): f.bgmEpisodeId,
    };
    expect(linked['[VCB-Studio] 动画 [01][Ma10p_1080p].mkv'], 1001);
    expect(linked['[VCB-Studio] 动画 [SP01][Ma10p_1080p].mkv'], 2001);
    // Bangumi 无 SP 2 章节、NCOP 无对应章节时保持未关联
    expect(linked['[VCB-Studio] 动画 [SP02][Ma10p_1080p].mkv'], isNull);
    expect(linked['[VCB-Studio] 动画 [NCOP][Ma10p_1080p].mkv'], isNull);
  });

  test(
    'bindSingleFileToEpisode 与 unbindSingleFile 支持单文件精准绑定与解绑并保留播放进度',
    () async {
      final ova = await add('OVA.mp4');
      await db
          .into(db.localMediaFiles)
          .insert(
            LocalMediaFilesCompanion.insert(
              filePath: ova.path,
              fileName: 'OVA.mp4',
              fileSize: await ova.length(),
              fileHash16mb: 'old_hash',
              lastPositionMs: const Value(42000),
            ),
          );
      const sp1 = BangumiEpisode(
        id: 2001,
        subjectId: 111,
        type: 1,
        sort: 1,
        name: 'SP 1',
      );

      await repo.bindSingleFileToEpisode(
        filePath: ova.path,
        subject: _subject,
        episode: sp1,
      );
      var row = await db.select(db.localMediaFiles).getSingle();
      expect(row.bgmSubjectId, 111);
      expect(row.bgmEpisodeId, 2001);
      expect(row.matchSource, 'manual');
      expect(row.lastPositionMs, 42000);
      expect(await db.select(db.folderBindings).get(), isEmpty);

      await repo.unbindSingleFile(ova.path);
      row = await db.select(db.localMediaFiles).getSingle();
      expect(row.bgmSubjectId, isNull);
      expect(row.bgmEpisodeId, isNull);
      expect(row.lastPositionMs, 42000);
    },
  );
}
