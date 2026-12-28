import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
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
    BangumiAuthUsernameCache? usernameCache,
  })  : _db = db,
        _bangumiApi = bangumiApi,
        _dandanApi = dandanApi,
        _settingsRepo = settingsRepo,
        _usernameCache = usernameCache;

  final AppDatabase _db;
  final BangumiApiService _bangumiApi;
  final DandanApiService _dandanApi;
  final SettingsRepository _settingsRepo;
  final BangumiAuthUsernameCache? _usernameCache;

  String? _cachedUsername;
  bool _isReplayingQueue = false;

  /// 判断异常是否属于瞬时网络/服务端故障（断网、DNS、超时、408/429/5xx）。
  static bool isTransientNetworkError(Object error) {
    if (error is SocketException ||
        error is TimeoutException ||
        error is HandshakeException ||
        error is HttpException) {
      return true;
    }
    if (error is DioException) {
      final status = error.response?.statusCode;
      if (status == null) return true;
      return status == 408 || status == 429 || status >= 500;
    }
    return false;
  }

  /// 判断离线队列重放时的异常是否应保护重试配额（不计入 5 次永久失败次数）：
  /// 包括瞬时网络/5xx 故障以及 401/403 令牌失效（用户更新令牌后仍可恢复同步）。
  static bool isNonDestructiveReplayError(Object error) {
    if (isTransientNetworkError(error)) return true;
    if (error is DioException) {
      final status = error.response?.statusCode;
      return status == 401 || status == 403;
    }
    return false;
  }

  static bool _isAuthError(Object error) {
    if (error is DioException) {
      final status = error.response?.statusCode;
      return status == 401 || status == 403;
    }
    return false;
  }

  void _clearCachedUsername() {
    _cachedUsername = null;
    _usernameCache?.invalidate();
  }

  Future<({String? username, bool transientError, bool authError})>
  _resolveUsernameResult() async {
    if (_usernameCache != null) {
      try {
        final resolved = await _usernameCache.resolve(throwOnError: true);
        return (
          username: resolved,
          transientError: false,
          authError: false,
        );
      } catch (e) {
        return (
          username: null,
          transientError: isTransientNetworkError(e),
          authError: _isAuthError(e),
        );
      }
    }
    if (_cachedUsername != null && _cachedUsername!.isNotEmpty) {
      return (
        username: _cachedUsername,
        transientError: false,
        authError: false,
      );
    }
    final config = await _settingsRepo.loadBangumiConfig();
    if (!config.hasToken) {
      return (username: null, transientError: false, authError: false);
    }
    try {
      final me = await _bangumiApi.getMe();
      _cachedUsername = me.username;
      return (username: me.username, transientError: false, authError: false);
    } catch (e) {
      return (
        username: null,
        transientError: isTransientNetworkError(e),
        authError: _isAuthError(e),
      );
    }
  }

  Future<String?> _resolveUsername() async {
    final result = await _resolveUsernameResult();
    return result.username;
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
          episodeType:
              episodeId != null ? const Value(0) : const Value.absent(),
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

    // 先检查纯本地前置门禁（无令牌 / 未映射 / 已同步 / 未达阈值），避免无谓网络请求
    if (!settings.hasToken) {
      return BangumiSyncOutcome.skippedNoToken;
    }
    if (media.bgmSubjectId == null || media.bgmEpisodeId == null) {
      return BangumiSyncOutcome.skippedNoMapping;
    }
    if (media.bgmSynced) {
      return BangumiSyncOutcome.skippedAlreadySynced;
    }
    if (progressRatio < settings.syncThreshold) {
      return BangumiSyncOutcome.skippedBelowThreshold;
    }

    // Fetch live Bangumi collection status (Bangumi-first); fall back to cache
    // or offline queue when network lookup fails transiently.
    final cachedSubject = await (_db.select(_db.animeSubjects)
          ..where((t) => t.bgmSubjectId.equals(media.bgmSubjectId!)))
        .getSingleOrNull();
    var collectionType = cachedSubject?.collectionType;
    var collectionLookupNetworkFailed = false;
    var authFailed = false;

    final userResult = await _resolveUsernameResult();
    if (userResult.transientError) {
      collectionLookupNetworkFailed = true;
    } else if (userResult.authError) {
      authFailed = true;
      _clearCachedUsername();
    } else if (userResult.username != null) {
      try {
        collectionType = await _bangumiApi.getUserSubjectCollectionType(
          username: userResult.username!,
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
      } catch (e) {
        if (isTransientNetworkError(e)) {
          collectionLookupNetworkFailed = true;
        } else if (_isAuthError(e)) {
          authFailed = true;
          _clearCachedUsername();
        }
        // Offline / transient error: keep cached collectionType if present
      }
    }

    if (authFailed) {
      return BangumiSyncOutcome.skippedNoToken;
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

    // 断网/超时导致无法拉取远端收藏状态，且本地没有明确缓存为「非在看（想看/看过/搁置/抛弃）」：
    // 入离线队列而非误判为 skippedNotWatching；联网重放时会再次强制校验远端 collectionType == doing。
    if (eligibility == BangumiSyncOutcome.skippedNotWatching &&
        collectionLookupNetworkFailed &&
        collectionType == null) {
      await _enqueueOfflineSync(
        mediaFileId: media.id,
        bgmSubjectId: media.bgmSubjectId!,
        bgmEpisodeId: media.bgmEpisodeId!,
      );
      return BangumiSyncOutcome.queuedOffline;
    }

    if (eligibility != BangumiSyncOutcome.synced) {
      return eligibility;
    }

    try {
      await _bangumiApi.markEpisodeWatched(media.bgmEpisodeId!);
      await (_db.update(_db.localMediaFiles)
            ..where((t) => t.id.equals(media.id)))
          .write(const LocalMediaFilesCompanion(bgmSynced: Value(true)));
      return BangumiSyncOutcome.synced;
    } catch (e) {
      if (_isAuthError(e)) {
        _clearCachedUsername();
      }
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
  ///
  /// 并发重入自动合并；纯网络/超时/5xx/401/403 故障保留 `pending` 且不消耗 5 次失败配额，
  /// 仅对明确的 4xx 业务错误递增 `retryCount` 并在第 5 次转入 `failed`。
  Future<int> replaySyncQueue() async {
    if (_isReplayingQueue) return 0;
    _isReplayingQueue = true;
    try {
      final settings = await _settingsRepo.loadBangumiConfig();
      if (!settings.hasToken) return 0;

      final pending = await (_db.select(_db.syncQueue)
            ..where((t) => t.status.equals('pending')))
          .get();
      if (pending.isEmpty) return 0;

      final userResult = await _resolveUsernameResult();
      if (userResult.authError) {
        _clearCachedUsername();
        return 0;
      }
      final username = userResult.username;
      if (username == null) return 0;

      var syncedCount = 0;
      for (final item in pending) {
        final media = await (_db.select(_db.localMediaFiles)
              ..where((t) => t.id.equals(item.mediaFileId)))
            .getSingleOrNull();
        if (media != null && media.bgmSynced) {
          await (_db.update(_db.syncQueue)
                ..where((t) => t.id.equals(item.id)))
              .write(const SyncQueueCompanion(status: Value('done')));
          continue;
        }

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
        } catch (e) {
          if (isNonDestructiveReplayError(e)) {
            if (_isAuthError(e)) {
              _clearCachedUsername();
            }
            break;
          }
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
    } finally {
      _isReplayingQueue = false;
    }
  }
}

final bangumiRepositoryProvider = Provider<BangumiRepository>((ref) {
  return BangumiRepository(
    db: ref.watch(appDatabaseProvider),
    bangumiApi: ref.watch(bangumiApiServiceProvider),
    dandanApi: ref.watch(dandanApiServiceProvider),
    settingsRepo: ref.watch(settingsRepositoryProvider),
    usernameCache: ref.watch(bangumiAuthUsernameCacheProvider),
  );
});
