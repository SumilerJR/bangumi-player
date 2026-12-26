import 'dart:convert';

import 'package:bangumi_player/core/database/app_database.dart';
import 'package:bangumi_player/core/network/dandan_auth_interceptor.dart';
import 'package:bangumi_player/features/danmaku/data/dandan_api_service.dart';
import 'package:bangumi_player/features/danmaku/data/danmaku_repository.dart';
import 'package:bangumi_player/features/danmaku/domain/danmaku_models.dart';
import 'package:dio/dio.dart';
import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

String _buildSampleCommentsJson(int count) {
  final comments = [
    for (var i = 0; i < count; i++)
      {
        'cid': 10000 + i,
        'p': '${(i * 0.5).toStringAsFixed(2)},1,16777215,u$i',
        'm': '第 $i 条弹幕 前方高能预警 作画太强了 233333',
      },
  ];
  return jsonEncode({'count': count, 'comments': comments});
}

class _StubDandanApi extends DandanApiService {
  _StubDandanApi(this.payload) : super(Dio());

  final String payload;
  int fetchCount = 0;

  @override
  Future<String> fetchCommentsRawJson(int episodeId) async {
    fetchCount += 1;
    return payload;
  }
}

void main() {
  group('弹幕缓存 gzip 压缩与过期自动清理维护', () {
    test('encodeCachePayload / decodeCachePayload 显著缩小 JSON 体积并兼容历史明文', () {
      final raw = _buildSampleCommentsJson(200);
      final encoded = DanmakuRepository.encodeCachePayload(raw);

      expect(encoded.startsWith(DanmakuRepository.gzipCachePrefix), isTrue);
      expect(encoded.length, lessThan(raw.length ~/ 2));
      expect(DanmakuRepository.decodeCachePayload(encoded), equals(raw));

      // 历史未压缩明文直接原样返回
      expect(DanmakuRepository.decodeCachePayload(raw), equals(raw));
    });

    test('写入弹幕缓存自动压缩落盘，二次命中无损解压', () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);

      final raw = _buildSampleCommentsJson(120);
      final api = _StubDandanApi(raw);
      final repo = DanmakuRepository(
        db: db,
        apiService: api,
      );

      final (firstComments, firstFromCache) =
          await repo.loadCommentsByEpisodeId(1001);
      expect(firstFromCache, isFalse);
      expect(firstComments, hasLength(120));
      expect(api.fetchCount, 1);

      final storedRow = await (db.select(db.danmakuCache)
            ..where((t) => t.dandanEpisodeId.equals(1001)))
          .getSingle();
      expect(
        storedRow.commentsJson.startsWith(DanmakuRepository.gzipCachePrefix),
        isTrue,
      );
      expect(storedRow.commentsJson.length, lessThan(raw.length ~/ 2));

      final (secondComments, secondFromCache) =
          await repo.loadCommentsByEpisodeId(1001);
      expect(secondFromCache, isTrue);
      expect(secondComments, hasLength(120));
      expect(secondComments.first.text, firstComments.first.text);
      expect(api.fetchCount, 1);
    });

    test('runCacheMaintenance 清理过期缓存、按上限淘汰旧池、平滑压缩历史明文并清理已完成同步队列',
        () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);

      final now = DateTime(2026, 12, 25, 21, 0);
      final raw = _buildSampleCommentsJson(80);

      // 1 条已过期（30 小时前）
      await db.into(db.danmakuCache).insert(
            DanmakuCacheCompanion.insert(
              dandanEpisodeId: const Value(1),
              commentsJson: raw,
              commentCount: 80,
              fetchedAt: Value(now.subtract(const Duration(hours: 30))),
            ),
          );
      // 3 条未过期历史明文（分别为 5h、3h、1h 前）
      for (final (epId, hoursAgo) in [(2, 5), (3, 3), (4, 1)]) {
        await db.into(db.danmakuCache).insert(
              DanmakuCacheCompanion.insert(
                dandanEpisodeId: Value(epId),
                commentsJson: raw,
                commentCount: 80,
                fetchedAt: Value(now.subtract(Duration(hours: hoursAgo))),
              ),
            );
      }

      // sync_queue：1 条 10 天前 done（应清理），1 条 1 天前 done（保留），1 条 10 天前 pending（保留）
      await db.into(db.syncQueue).insert(
            SyncQueueCompanion.insert(
              mediaFileId: 1,
              bgmSubjectId: 100,
              bgmEpisodeId: 1001,
              status: const Value('done'),
              createdAt: Value(now.subtract(const Duration(days: 10))),
            ),
          );
      await db.into(db.syncQueue).insert(
            SyncQueueCompanion.insert(
              mediaFileId: 2,
              bgmSubjectId: 100,
              bgmEpisodeId: 1002,
              status: const Value('done'),
              createdAt: Value(now.subtract(const Duration(days: 1))),
            ),
          );
      await db.into(db.syncQueue).insert(
            SyncQueueCompanion.insert(
              mediaFileId: 3,
              bgmSubjectId: 100,
              bgmEpisodeId: 1003,
              status: const Value('pending'),
              createdAt: Value(now.subtract(const Duration(days: 10))),
            ),
          );

      final repo = DanmakuRepository(
        db: db,
        apiService: _StubDandanApi(raw),
      );

      // 设 maxEntries = 2：删掉过期的 #1，再淘汰较旧的 #2，保留 #3/#4 并平滑压缩
      final report = await repo.runCacheMaintenance(
        nowOverride: now,
        maxEntries: 2,
      );

      expect(report.expiredDeleted, 1);
      expect(report.excessDeleted, 1);
      expect(report.migratedCompressed, 2);
      expect(report.staleSyncDeleted, 1);

      final remainingCache = await (db.select(db.danmakuCache)
            ..orderBy([(t) => OrderingTerm.asc(t.dandanEpisodeId)]))
          .get();
      expect(remainingCache.map((r) => r.dandanEpisodeId).toList(), [3, 4]);
      for (final row in remainingCache) {
        expect(
          row.commentsJson.startsWith(DanmakuRepository.gzipCachePrefix),
          isTrue,
        );
        expect(DanmakuRepository.decodeCachePayload(row.commentsJson), raw);
      }

      final remainingQueue = await db.select(db.syncQueue).get();
      expect(remainingQueue, hasLength(2));
      expect(
        remainingQueue.map((r) => r.mediaFileId).toSet(),
        equals({2, 3}),
      );
    });

    test('自定义代理下两部不同番剧拿到相同临时 episodeId (10003) 时缓存键严格隔离，绝不串弹幕', () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);

      final kurumiJson = jsonEncode({
        'count': 1,
        'comments': [
          {'cid': 1, 'p': '10.0,1,16777215,u1', 'm': '去当演员可能比玩FX赚'},
        ],
      });
      final summonerJson = jsonEncode({
        'count': 1,
        'comments': [
          {'cid': 2, 'p': '10.0,1,16777215,u2', 'm': '黑暗召唤师密室名场面'},
        ],
      });

      final responses = <String>[kurumiJson, summonerJson];
      final api = _QueuedDandanApi(responses);
      final repo = DanmakuRepository(
        db: db,
        apiService: api,
        authConfigLoader: () async => const DandanAuthConfig(
          appId: '',
          appSecret: '',
          customProxyUrl: 'https://danmu.example.com/secret',
          skipSignatureWhenUsingProxy: true,
        ),
      );

      const kurumiItem = DandanSearchEpisodeItem(
        episodeId: 10003,
        animeId: 51705,
        animeTitle: 'FX战士久留美 (Animeko)',
        episodeTitle: '第2话 外汇入门',
      );
      const summonerItem = DandanSearchEpisodeItem(
        episodeId: 10003,
        animeId: 630160,
        animeTitle: '黑暗召唤师在地下恋爱中 (Animeko)',
        episodeTitle: '第2话 黑暗召唤师被困密室',
      );

      final keyKurumi = DanmakuRepository.resolveCacheKeyForItem(
        kurumiItem,
        useCustomProxy: true,
      );
      final keySummoner = DanmakuRepository.resolveCacheKeyForItem(
        summonerItem,
        useCustomProxy: true,
      );
      expect(keyKurumi, isNegative);
      expect(keySummoner, isNegative);
      expect(keyKurumi, isNot(equals(keySummoner)));

      // 先加载《久留美》第 2 话（拿到临时 ID 10003）
      final track1 = await repo.loadTrackForSearchItem(kurumiItem);
      expect(track1.fromCache, isFalse);
      expect(track1.comments.single.text, '去当演员可能比玩FX赚');

      // 再加载《黑暗召唤师》第 2 话（Serverless 重置后同样拿到临时 ID 10003）-> 绝不命中《久留美》缓存！
      final track2 = await repo.loadTrackForSearchItem(summonerItem);
      expect(track2.fromCache, isFalse);
      expect(track2.comments.single.text, '黑暗召唤师密室名场面');

      // 再次打开《黑暗召唤师》第 2 话 -> 精准命中自己的缓存，不再走网络
      final track2Cached = await repo.loadTrackForSearchItem(summonerItem);
      expect(track2Cached.fromCache, isTrue);
      expect(track2Cached.comments.single.text, '黑暗召唤师密室名场面');
      expect(api.fetchCount, 2);
    });
  });
}

class _QueuedDandanApi extends DandanApiService {
  _QueuedDandanApi(this.queue) : super(Dio());

  final List<String> queue;
  int fetchCount = 0;

  @override
  Future<String> fetchCommentsRawJson(int episodeId) async {
    fetchCount += 1;
    return queue.removeAt(0);
  }
}
