import 'dart:async';
import 'dart:io';

import 'package:bangumi_player/core/database/app_database.dart';
import 'package:bangumi_player/features/bangumi/data/bangumi_api_service.dart';
import 'package:bangumi_player/features/bangumi/data/bangumi_repository.dart';
import 'package:bangumi_player/features/bangumi/domain/bangumi_models.dart';
import 'package:bangumi_player/features/bangumi/domain/bangumi_sync_guard.dart';
import 'package:bangumi_player/features/danmaku/data/dandan_api_service.dart';
import 'package:bangumi_player/features/settings/data/settings_repository.dart';
import 'package:dio/dio.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

class _StubSettingsRepo extends Fake implements SettingsRepository {
  String token = 'test-token';
  double threshold = 0.85;

  @override
  Future<BangumiSettingsConfig> loadBangumiConfig() async {
    return BangumiSettingsConfig(
      personalAccessToken: token,
      syncThreshold: threshold,
    );
  }
}

class _StubDandanApi extends Fake implements DandanApiService {}

class _ControllableBangumiApi extends Fake implements BangumiApiService {
  Future<BangumiUser> Function()? onGetMe;
  Future<int?> Function(String username, int subjectId)? onGetCollectionType;
  Future<void> Function(int episodeId)? onMarkEpisodeWatched;

  int getMeCalls = 0;
  int getCollectionCalls = 0;
  final List<int> markedEpisodeIds = <int>[];

  @override
  Future<BangumiUser> getMe() async {
    getMeCalls++;
    if (onGetMe != null) return onGetMe!();
    return const BangumiUser(id: 1, username: 'tester', nickname: 'Tester');
  }

  @override
  Future<int?> getUserSubjectCollectionType({
    required String username,
    required int subjectId,
  }) async {
    getCollectionCalls++;
    if (onGetCollectionType != null) {
      return onGetCollectionType!(username, subjectId);
    }
    return BangumiCollectionType.doing;
  }

  @override
  Future<void> markEpisodeWatched(int episodeId) async {
    markedEpisodeIds.add(episodeId);
    if (onMarkEpisodeWatched != null) {
      await onMarkEpisodeWatched!(episodeId);
    }
  }
}

DioException _dioError({
  DioExceptionType type = DioExceptionType.connectionError,
  int? statusCode,
}) {
  final req = RequestOptions(path: '/v0/test');
  return DioException(
    requestOptions: req,
    type: type,
    response: statusCode == null
        ? null
        : Response<void>(requestOptions: req, statusCode: statusCode),
  );
}

void main() {
  group('BangumiSyncGuard.extractSubjectIdFromUrl', () {
    test('extracts subject id from standard bgm.tv and bangumi.tv URLs', () {
      expect(
        BangumiSyncGuard.extractSubjectIdFromUrl(
          'https://bgm.tv/subject/400602',
        ),
        equals(400602),
      );
      expect(
        BangumiSyncGuard.extractSubjectIdFromUrl(
          'http://bangumi.tv/subject/12345?from=dandan',
        ),
        equals(12345),
      );
      expect(BangumiSyncGuard.extractSubjectIdFromUrl(''), isNull);
      expect(BangumiSyncGuard.extractSubjectIdFromUrl(null), isNull);
      expect(
        BangumiSyncGuard.extractSubjectIdFromUrl('https://bgm.tv/ep/999'),
        isNull,
      );
    });
  });

  group('BangumiSyncGuard watching-only state machine', () {
    test('allows marking episode watched ONLY when Bangumi status is doing (3)', () {
      final result = BangumiSyncGuard.evaluateEligibility(
        hasToken: true,
        bgmSubjectId: 400602,
        bgmEpisodeId: 123456,
        bangumiCollectionType: BangumiCollectionType.doing,
        alreadySynced: false,
        progressRatio: 0.86,
        threshold: 0.85,
      );
      expect(result, equals(BangumiSyncOutcome.synced));
    });

    test('skips non-watching states (uncollected, wish, collect, onHold, dropped)', () {
      for (final status in <int?>[
        null,
        BangumiCollectionType.wish,
        BangumiCollectionType.collect,
        BangumiCollectionType.onHold,
        BangumiCollectionType.dropped,
      ]) {
        final result = BangumiSyncGuard.evaluateEligibility(
          hasToken: true,
          bgmSubjectId: 400602,
          bgmEpisodeId: 123456,
          bangumiCollectionType: status,
          alreadySynced: false,
          progressRatio: 0.95,
          threshold: 0.85,
        );
        expect(
          result,
          equals(BangumiSyncOutcome.skippedNotWatching),
          reason: 'Collection status $status must not trigger episode marking',
        );
      }
    });

    test('skips when below threshold, already synced, or missing token/mapping', () {
      expect(
        BangumiSyncGuard.evaluateEligibility(
          hasToken: true,
          bgmSubjectId: 400602,
          bgmEpisodeId: 123456,
          bangumiCollectionType: BangumiCollectionType.doing,
          alreadySynced: false,
          progressRatio: 0.50,
          threshold: 0.85,
        ),
        equals(BangumiSyncOutcome.skippedBelowThreshold),
      );

      expect(
        BangumiSyncGuard.evaluateEligibility(
          hasToken: true,
          bgmSubjectId: 400602,
          bgmEpisodeId: 123456,
          bangumiCollectionType: BangumiCollectionType.doing,
          alreadySynced: true,
          progressRatio: 0.99,
          threshold: 0.85,
        ),
        equals(BangumiSyncOutcome.skippedAlreadySynced),
      );

      expect(
        BangumiSyncGuard.evaluateEligibility(
          hasToken: false,
          bgmSubjectId: 400602,
          bgmEpisodeId: 123456,
          bangumiCollectionType: BangumiCollectionType.doing,
          alreadySynced: false,
          progressRatio: 0.95,
          threshold: 0.85,
        ),
        equals(BangumiSyncOutcome.skippedNoToken),
      );

      expect(
        BangumiSyncGuard.evaluateEligibility(
          hasToken: true,
          bgmSubjectId: 400602,
          bgmEpisodeId: null,
          bangumiCollectionType: BangumiCollectionType.doing,
          alreadySynced: false,
          progressRatio: 0.95,
          threshold: 0.85,
        ),
        equals(BangumiSyncOutcome.skippedNoMapping),
      );
    });
  });

  group('BangumiRepository offline queueing & replay hardening', () {
    late AppDatabase db;
    late _ControllableBangumiApi api;
    late _StubSettingsRepo settings;
    late BangumiRepository repo;

    setUp(() {
      db = AppDatabase(NativeDatabase.memory());
      api = _ControllableBangumiApi();
      settings = _StubSettingsRepo();
      repo = BangumiRepository(
        db: db,
        bangumiApi: api,
        dandanApi: _StubDandanApi(),
        settingsRepo: settings,
      );
    });

    tearDown(() async {
      await db.close();
    });

    Future<int> insertMedia({
      String filePath = '/tmp/ep01.mkv',
      int? subjectId = 400602,
      int? episodeId = 123456,
      bool bgmSynced = false,
    }) {
      return db.into(db.localMediaFiles).insert(
            LocalMediaFilesCompanion.insert(
              filePath: filePath,
              fileName: 'ep01.mkv',
              fileSize: 1024,
              fileHash16mb: 'hash',
              bgmSubjectId: Value(subjectId),
              bgmEpisodeId: Value(episodeId),
              bgmSynced: Value(bgmSynced),
            ),
          );
    }

    test(
      'queues offline when network fails and cached collectionType is null instead of false skippedNotWatching',
      () async {
        await insertMedia();
        api.onGetCollectionType = (_, _) async => throw _dioError();

        final outcome = await repo.trySyncEpisodeWatched(
          filePath: '/tmp/ep01.mkv',
          progressRatio: 0.92,
        );

        expect(outcome, equals(BangumiSyncOutcome.queuedOffline));
        final queue = await db.select(db.syncQueue).get();
        expect(queue, hasLength(1));
        expect(queue.single.bgmEpisodeId, equals(123456));
        expect(queue.single.status, equals('pending'));
        expect(api.markedEpisodeIds, isEmpty);
      },
    );

    test(
      'queues offline when getMe fails with SocketException and collectionType is unknown',
      () async {
        await insertMedia();
        api.onGetMe = () async => throw const SocketException('offline');

        final outcome = await repo.trySyncEpisodeWatched(
          filePath: '/tmp/ep01.mkv',
          progressRatio: 0.90,
        );

        expect(outcome, equals(BangumiSyncOutcome.queuedOffline));
        final queue = await db.select(db.syncQueue).get();
        expect(queue, hasLength(1));
      },
    );

    test(
      'still skips offline when cached collectionType is explicitly non-watching (wish)',
      () async {
        await insertMedia();
        await db.into(db.animeSubjects).insert(
              AnimeSubjectsCompanion.insert(
                bgmSubjectId: const Value(400602),
                title: 'Test Anime',
                collectionType: const Value(BangumiCollectionType.wish),
              ),
            );
        api.onGetCollectionType = (_, _) async => throw _dioError();

        final outcome = await repo.trySyncEpisodeWatched(
          filePath: '/tmp/ep01.mkv',
          progressRatio: 0.95,
        );

        expect(outcome, equals(BangumiSyncOutcome.skippedNotWatching));
        expect(await db.select(db.syncQueue).get(), isEmpty);
      },
    );

    test(
      'returns skippedNotWatching without queueing when online lookup returns 404 (null)',
      () async {
        await insertMedia();
        api.onGetCollectionType = (_, _) async => null;

        final outcome = await repo.trySyncEpisodeWatched(
          filePath: '/tmp/ep01.mkv',
          progressRatio: 0.95,
        );

        expect(outcome, equals(BangumiSyncOutcome.skippedNotWatching));
        expect(await db.select(db.syncQueue).get(), isEmpty);
      },
    );

    test(
      'returns skippedNoToken on 401 auth failure instead of misleading skippedNotWatching',
      () async {
        await insertMedia();
        api.onGetMe = () async => throw _dioError(
          type: DioExceptionType.badResponse,
          statusCode: 401,
        );

        final outcome = await repo.trySyncEpisodeWatched(
          filePath: '/tmp/ep01.mkv',
          progressRatio: 0.95,
        );

        expect(outcome, equals(BangumiSyncOutcome.skippedNoToken));
        expect(await db.select(db.syncQueue).get(), isEmpty);
      },
    );

    test(
      'replaySyncQueue preserves retry budget on transient network/401 errors and fails after 5 4xx business errors',
      () async {
        final mediaId = await insertMedia();
        await db.into(db.syncQueue).insert(
              SyncQueueCompanion.insert(
                mediaFileId: mediaId,
                bgmSubjectId: 400602,
                bgmEpisodeId: 123456,
              ),
            );

        // 6 次断网/超时不应消耗 retryCount
        api.onGetCollectionType = (_, _) async => throw _dioError(
          type: DioExceptionType.connectionTimeout,
        );
        for (var i = 0; i < 6; i++) {
          expect(await repo.replaySyncQueue(), equals(0));
        }
        var row = await db.select(db.syncQueue).getSingle();
        expect(row.status, equals('pending'));
        expect(row.retryCount, equals(0));

        // 401 令牌过期同样不消耗配额
        api.onGetCollectionType = (_, _) async => BangumiCollectionType.doing;
        api.onMarkEpisodeWatched = (_) async => throw _dioError(
          type: DioExceptionType.badResponse,
          statusCode: 401,
        );
        expect(await repo.replaySyncQueue(), equals(0));
        row = await db.select(db.syncQueue).getSingle();
        expect(row.status, equals('pending'));
        expect(row.retryCount, equals(0));

        // 明确 422 业务错误累计 5 次后转入 failed
        api.onMarkEpisodeWatched = (_) async => throw _dioError(
          type: DioExceptionType.badResponse,
          statusCode: 422,
        );
        for (var i = 1; i <= 4; i++) {
          await repo.replaySyncQueue();
          row = await db.select(db.syncQueue).getSingle();
          expect(row.retryCount, equals(i));
          expect(row.status, equals('pending'));
        }
        await repo.replaySyncQueue();
        row = await db.select(db.syncQueue).getSingle();
        expect(row.retryCount, equals(5));
        expect(row.status, equals('failed'));
      },
    );

    test(
      'replaySyncQueue guards against concurrent re-entrancy and skips non-watching items safely',
      () async {
        final mediaId1 = await insertMedia(
          filePath: '/tmp/ep01.mkv',
          subjectId: 400602,
          episodeId: 123456,
        );
        final mediaId2 = await insertMedia(
          filePath: '/tmp/ep02.mkv',
          subjectId: 400603,
          episodeId: 123457,
        );
        await db.into(db.syncQueue).insert(
              SyncQueueCompanion.insert(
                mediaFileId: mediaId1,
                bgmSubjectId: 400602,
                bgmEpisodeId: 123456,
              ),
            );
        await db.into(db.syncQueue).insert(
              SyncQueueCompanion.insert(
                mediaFileId: mediaId2,
                bgmSubjectId: 400603,
                bgmEpisodeId: 123457,
              ),
            );

        final gate = Completer<void>();
        api.onGetCollectionType = (_, subjectId) async {
          return subjectId == 400602
              ? BangumiCollectionType.doing
              : BangumiCollectionType.onHold;
        };
        api.onMarkEpisodeWatched = (_) => gate.future;

        final first = repo.replaySyncQueue();
        await Future<void>.delayed(Duration.zero);
        final second = repo.replaySyncQueue();
        gate.complete();

        final results = await Future.wait([first, second]);
        expect(results, equals([1, 0]));
        expect(api.markedEpisodeIds, equals([123456]));

        final rows = await db.select(db.syncQueue).get();
        expect(rows.every((r) => r.status == 'done'), isTrue);

        final media1 = await (db.select(db.localMediaFiles)
              ..where((t) => t.id.equals(mediaId1)))
            .getSingle();
        final media2 = await (db.select(db.localMediaFiles)
              ..where((t) => t.id.equals(mediaId2)))
            .getSingle();
        expect(media1.bgmSynced, isTrue);
        expect(media2.bgmSynced, isFalse);
      },
    );
  });
}
