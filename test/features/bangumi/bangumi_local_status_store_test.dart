import 'package:bangumi_player/core/database/app_database.dart';
import 'package:bangumi_player/features/bangumi/data/bangumi_collection_service.dart';
import 'package:bangumi_player/features/bangumi/data/bangumi_local_status_store.dart';
import 'package:bangumi_player/features/bangumi/domain/bangumi_models.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  late BangumiLocalStatusStore store;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    store = BangumiLocalStatusStore(() => db);
  });

  tearDown(() async {
    await db.close();
  });

  test('BangumiCoverUrl.upgradeToMedium 将原图与历史缩略图统一规范化为 r/800 medium 地址', () {
    expect(
      BangumiCoverUrl.upgradeToMedium(
        'http://lain.bgm.tv/r/400/pic/cover/l/75/c1/431767_bX7FZ.jpg',
      ),
      'https://lain.bgm.tv/r/800/pic/cover/l/75/c1/431767_bX7FZ.jpg',
    );
    expect(
      BangumiCoverUrl.upgradeToMedium(
        'http://lain.bgm.tv/pic/cover/c/1c/b4/390200_Z9jPp.jpg',
      ),
      'https://lain.bgm.tv/r/800/pic/cover/l/1c/b4/390200_Z9jPp.jpg',
    );
    expect(
      BangumiCoverUrl.upgradeToMedium('https://evil.example.com/pic/1.jpg'),
      isNull,
    );
  });

  test('全量持久化想看/看过/在看/搁置/抛弃五类状态到本地 SQLite，保留既有弹弹映射并清理失效状态',
      () async {
    // 预先存在一条本地关联并带有 dandanAnimeId 的番剧（旧缩略图）
    await db.into(db.animeSubjects).insert(
          AnimeSubjectsCompanion.insert(
            bgmSubjectId: const Value(100),
            dandanAnimeId: const Value(8888),
            title: 'Old Title',
            coverUrl:
                const Value('http://lain.bgm.tv/pic/cover/c/aa/bb/100.jpg'),
            collectionType: const Value(BangumiCollectionType.onHold),
          ),
        );
    // 预先存在一条之后会被用户取消收藏的旧条目
    await db.into(db.animeSubjects).insert(
          AnimeSubjectsCompanion.insert(
            bgmSubjectId: const Value(999),
            title: 'Removed From Bangumi',
            collectionType: const Value(BangumiCollectionType.wish),
          ),
        );

    await store.persistAllAccountCollections({
      BangumiCollectionType.wish: const [
        AnimeCollection(subjectId: 101, title: '想看的新番'),
      ],
      BangumiCollectionType.collect: const [
        AnimeCollection(
          subjectId: 100,
          title: '已看完的本地番剧',
          originalTitle: 'Finished Local Anime',
          coverUrl: 'https://lain.bgm.tv/r/400/pic/cover/l/aa/bb/100.jpg',
          total: 12,
        ),
      ],
      BangumiCollectionType.doing: const [
        AnimeCollection(subjectId: 103, title: '在看的当季番'),
      ],
      BangumiCollectionType.onHold: const [
        AnimeCollection(subjectId: 104, title: '搁置的番剧'),
      ],
      BangumiCollectionType.dropped: const [
        AnimeCollection(subjectId: 105, title: '抛弃的番剧'),
      ],
    });

    final snapshot = await store.watchLocalStatuses().first;
    expect(snapshot, {
      101: BangumiCollectionType.wish,
      100: BangumiCollectionType.collect,
      103: BangumiCollectionType.doing,
      104: BangumiCollectionType.onHold,
      105: BangumiCollectionType.dropped,
    });

    final updatedLocal = await (db.select(db.animeSubjects)
          ..where((t) => t.bgmSubjectId.equals(100)))
        .getSingle();
    expect(updatedLocal.dandanAnimeId, 8888);
    expect(updatedLocal.collectionType, BangumiCollectionType.collect);
    expect(
      updatedLocal.coverUrl,
      'https://lain.bgm.tv/r/800/pic/cover/l/aa/bb/100.jpg',
    );

    final clearedRow = await (db.select(db.animeSubjects)
          ..where((t) => t.bgmSubjectId.equals(999)))
        .getSingle();
    expect(clearedRow.collectionType, isNull);

    // 单部番剧详情修改状态为「想看」也可直接入库，退出账号时清空状态列但保留作品行
    await store.upsertSingleSubjectStatus(
      subjectId: 555,
      collectionType: BangumiCollectionType.wish,
      title: '未关联的想看番剧',
    );
    expect(
      (await store.watchLocalStatuses().first)[555],
      BangumiCollectionType.wish,
    );

    await store.clearAllCollectionStatuses();
    expect(await store.watchLocalStatuses().first, isEmpty);
    final preservedLocal = await (db.select(db.animeSubjects)
          ..where((t) => t.bgmSubjectId.equals(100)))
        .getSingleOrNull();
    expect(preservedLocal, isNotNull);
  });
}
