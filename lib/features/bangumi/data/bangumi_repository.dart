import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart';
import '../../danmaku/data/dandan_api_service.dart';
import '../../settings/data/settings_repository.dart';
import '../domain/bangumi_models.dart';
import '../domain/bangumi_sync_guard.dart';
import 'bangumi_api_service.dart';

class BangumiRepository {
  BangumiRepository({
    required AppDatabase db,
    required BangumiApiService bangumiApi,
    required DandanApiService dandanApi,
    required SettingsRepository settingsRepo,
  })  : _db = db,
        _bangumiApi = bangumiApi,
        _dandanApi = dandanApi,
        _settingsRepo = settingsRepo;

  final AppDatabase _db;
  final BangumiApiService _bangumiApi;
  final DandanApiService _dandanApi;
  final SettingsRepository _settingsRepo;

  String? _cachedUsername;

  Future<String?> _resolveUsername() async {
    if (_cachedUsername != null && _cachedUsername!.isNotEmpty) {
      return _cachedUsername;
    }
    final config = await _settingsRepo.loadBangumiConfig();
    if (!config.hasToken) return null;
    try {
      final me = await _bangumiApi.getMe();
      _cachedUsername = me.username;
      return me.username;
    } catch (_) {
      return null;
    }
  }

  /// Resolves `dandanAnimeId -> bgm_subject_id -> bgm_episode_id`, caches
  /// Bangumi poster / Chinese title / collection status into `anime_subjects`,
  /// and binds `bgm_subject_id` + `bgm_episode_id` onto `local_media_files`.
  Future<void> resolveAndCacheMapping({
    required String filePath,
    required int dandanAnimeId,
    double? episodeSort,
  }) async {
    final existingFile = await (_db.select(_db.localMediaFiles)
          ..where((t) => t.filePath.equals(filePath)))
        .getSingleOrNull();

    // 媒体库的条目映射由刮削预览确认，播放时的弹幕识别不能绕过确认或改写季度。
    if (existingFile?.folderId != null) return;

    // Respect manual binding if already mapped
    if (existingFile != null &&
        existingFile.matchSource == 'manual' &&
        existingFile.bgmSubjectId != null &&
        existingFile.bgmEpisodeId != null) {
      await refreshSubjectMetadata(existingFile.bgmSubjectId!, dandanAnimeId);
      return;
    }

    int? subjectId = existingFile?.bgmSubjectId;
    if (subjectId == null) {
      final bangumiUrl = await _dandanApi.getBangumiUrlByAnimeId(dandanAnimeId);
      subjectId = BangumiSyncGuard.extractSubjectIdFromUrl(bangumiUrl);
    }
    if (subjectId == null) return;

    await refreshSubjectMetadata(subjectId, dandanAnimeId);

    int? episodeId = existingFile?.bgmEpisodeId;
    final targetSort = episodeSort ?? existingFile?.episodeSort;
    if (episodeId == null && targetSort != null) {
      final episodes = await _bangumiApi.getMainEpisodes(subjectId);
      for (final ep in episodes) {
        if ((ep.sort - targetSort).abs() < 0.001) {
          episodeId = ep.id;
          break;
        }
      }
    }

    if (existingFile != null) {
      await (_db.update(_db.localMediaFiles)
            ..where((t) => t.id.equals(existingFile.id) & t.folderId.isNull()))
          .write(
        LocalMediaFilesCompanion(
          bgmSubjectId: Value(subjectId),
          bgmEpisodeId:
              episodeId != null ? Value(episodeId) : const Value.absent(),
        ),
      );
    }
  }

  /// Pulls subject cover, Chinese title, total episodes, and read-only user
  /// collection status from Bangumi into `anime_subjects`.
  Future<int?> refreshSubjectMetadata(
    int subjectId,
    int? dandanAnimeId,
  ) async {
    final subject = await _bangumiApi.getSubject(subjectId);
    int? collectionType;

    final username = await _resolveUsername();
    if (username != null) {
      try {
        collectionType = await _bangumiApi.getUserSubjectCollectionType(
          username: username,
          subjectId: subjectId,
        );
      } catch (_) {
        // Keep previously cached collectionType if network hiccups
      }
    }

    final existing = await (_db.select(_db.animeSubjects)
          ..where((t) => t.bgmSubjectId.equals(subjectId)))
        .getSingleOrNull();

    if (existing == null) {
      await _db.into(_db.animeSubjects).insert(
            AnimeSubjectsCompanion.insert(
              bgmSubjectId: Value(subjectId),
              dandanAnimeId: Value(dandanAnimeId),
              title: subject.name,
              titleCn: Value(subject.nameCn),
              coverUrl: Value(subject.coverUrl),
              totalEpisodes: Value(subject.totalEpisodes),
              collectionType: Value(collectionType),
              updatedAt: Value(DateTime.now()),
            ),
          );
    } else {
      await (_db.update(_db.animeSubjects)
            ..where((t) => t.id.equals(existing.id)))
          .write(
        AnimeSubjectsCompanion(
          dandanAnimeId: dandanAnimeId != null
              ? Value(dandanAnimeId)
              : const Value.absent(),
          title: Value(subject.name),
          titleCn: Value(subject.nameCn),
          coverUrl: Value(subject.coverUrl),
          totalEpisodes: Value(subject.totalEpisodes),
          collectionType: collectionType != null
              ? Value(collectionType)
              : const Value.absent(),
          updatedAt: Value(DateTime.now()),
        ),
      );
    }

    return collectionType ?? existing?.collectionType;
  }

  /// Checks watch progress against the strict "Bangumi-first, watching-only"
  /// state machine and marks the single episode as watched if eligible.
  Future<BangumiSyncOutcome> trySyncEpisodeWatched({
    required String filePath,
    required double progressRatio,
  }) async {
    final settings = await _settingsRepo.loadBangumiConfig();
    final media = await (_db.select(_db.localMediaFiles)
          ..where((t) => t.filePath.equals(filePath)))
        .getSingleOrNull();

    if (media == null) {
      return BangumiSyncOutcome.skippedNoMapping;
    }

    // Fetch live Bangumi collection status (Bangumi-first); fall back to cache
    // only if offline.
    int? collectionType;
    if (media.bgmSubjectId != null) {
      final cachedSubject = await (_db.select(_db.animeSubjects)
            ..where((t) => t.bgmSubjectId.equals(media.bgmSubjectId!)))
          .getSingleOrNull();
      collectionType = cachedSubject?.collectionType;

      if (settings.hasToken) {
        final username = await _resolveUsername();
        if (username != null) {
          try {
            collectionType = await _bangumiApi.getUserSubjectCollectionType(
              username: username,
              subjectId: media.bgmSubjectId!,
            );
            if (cachedSubject != null) {
              await (_db.update(_db.animeSubjects)
                    ..where((t) => t.id.equals(cachedSubject.id)))
                  .write(
                AnimeSubjectsCompanion(
                  collectionType: Value(collectionType),
                  updatedAt: Value(DateTime.now()),
                ),
              );
            }
          } catch (_) {
            // Offline: rely on cached collectionType
          }
        }
      }
    }

    final eligibility = BangumiSyncGuard.evaluateEligibility(
      hasToken: settings.hasToken,
      bgmSubjectId: media.bgmSubjectId,
      bgmEpisodeId: media.bgmEpisodeId,
      bangumiCollectionType: collectionType,
      alreadySynced: media.bgmSynced,
      progressRatio: progressRatio,
      threshold: settings.syncThreshold,
    );

    if (eligibility != BangumiSyncOutcome.synced) {
      return eligibility;
    }

    try {
      await _bangumiApi.markEpisodeWatched(media.bgmEpisodeId!);
      await (_db.update(_db.localMediaFiles)
            ..where((t) => t.id.equals(media.id)))
          .write(const LocalMediaFilesCompanion(bgmSynced: Value(true)));
      return BangumiSyncOutcome.synced;
    } catch (_) {
      // Queue for offline retry (single-episode only)
      await _enqueueOfflineSync(
        mediaFileId: media.id,
        bgmSubjectId: media.bgmSubjectId!,
        bgmEpisodeId: media.bgmEpisodeId!,
      );
      return BangumiSyncOutcome.queuedOffline;
    }
  }

  Future<void> _enqueueOfflineSync({
    required int mediaFileId,
    required int bgmSubjectId,
    required int bgmEpisodeId,
  }) async {
    final existing = await (_db.select(_db.syncQueue)
          ..where(
            (t) =>
                t.bgmEpisodeId.equals(bgmEpisodeId) &
                t.status.equals('pending'),
          ))
        .getSingleOrNull();
    if (existing != null) return;

    await _db.into(_db.syncQueue).insert(
          SyncQueueCompanion.insert(
            mediaFileId: mediaFileId,
            bgmSubjectId: bgmSubjectId,
            bgmEpisodeId: bgmEpisodeId,
            targetType: const Value(2),
          ),
        );
  }

  /// Replays pending offline single-episode sync items while still enforcing
  /// the watching-only guard.
  Future<int> replaySyncQueue() async {
    final settings = await _settingsRepo.loadBangumiConfig();
    if (!settings.hasToken) return 0;

    final username = await _resolveUsername();
    if (username == null) return 0;

    final pending = await (_db.select(_db.syncQueue)
          ..where((t) => t.status.equals('pending')))
        .get();

    var syncedCount = 0;
    for (final item in pending) {
      try {
        final collectionType = await _bangumiApi.getUserSubjectCollectionType(
          username: username,
          subjectId: item.bgmSubjectId,
        );

        if (collectionType != BangumiCollectionType.doing) {
          // User changed status away from Watching on Bangumi; do not write.
          await (_db.update(_db.syncQueue)
                ..where((t) => t.id.equals(item.id)))
              .write(const SyncQueueCompanion(status: Value('done')));
          continue;
        }

        await _bangumiApi.markEpisodeWatched(item.bgmEpisodeId);
        await (_db.update(_db.syncQueue)..where((t) => t.id.equals(item.id)))
            .write(const SyncQueueCompanion(status: Value('done')));
        await (_db.update(_db.localMediaFiles)
              ..where((t) => t.id.equals(item.mediaFileId)))
            .write(const LocalMediaFilesCompanion(bgmSynced: Value(true)));
        syncedCount++;
      } catch (_) {
        final nextRetry = item.retryCount + 1;
        await (_db.update(_db.syncQueue)..where((t) => t.id.equals(item.id)))
            .write(
          SyncQueueCompanion(
            retryCount: Value(nextRetry),
            status: nextRetry >= 5
                ? const Value('failed')
                : const Value('pending'),
          ),
        );
      }
    }

    return syncedCount;
  }
}

final bangumiRepositoryProvider = Provider<BangumiRepository>((ref) {
  return BangumiRepository(
    db: ref.watch(appDatabaseProvider),
    bangumiApi: ref.watch(bangumiApiServiceProvider),
    dandanApi: ref.watch(dandanApiServiceProvider),
    settingsRepo: ref.watch(settingsRepositoryProvider),
  );
});
