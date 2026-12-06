import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../../core/constants/app_constants.dart';
import '../../../core/database/app_database.dart';
import '../domain/danmaku_models.dart';
import '../domain/danmaku_parser.dart';
import 'dandan_api_service.dart';

class DanmakuLoadResult {
  const DanmakuLoadResult({
    required this.dandanEpisodeId,
    required this.dandanAnimeId,
    required this.comments,
    required this.fromCache,
    required this.matchSource,
    this.animeTitle,
    this.episodeTitle,
  });

  final int dandanEpisodeId;
  final int? dandanAnimeId;
  final List<DanmakuComment> comments;
  final bool fromCache;
  final String matchSource;
  final String? animeTitle;
  final String? episodeTitle;
}

class DanmakuRepository {
  DanmakuRepository({
    required AppDatabase db,
    required DandanApiService apiService,
  })  : _db = db,
        _apiService = apiService;

  final AppDatabase _db;
  final DandanApiService _apiService;

  /// Resolves DanDanPlay episode ID (preferring cached DB binding) and returns
  /// parsed comments (preferring non-expired 24h `danmaku_cache`).
  Future<DanmakuLoadResult?> loadForLocalFile({
    required String filePath,
    required String fileHash16mb,
    required int durationSeconds,
    double? parsedEpisode,
    bool forceRefreshComments = false,
  }) async {
    final existing = await (_db.select(_db.localMediaFiles)
          ..where((t) => t.filePath.equals(filePath)))
        .getSingleOrNull();

    int? dandanEpisodeId = existing?.dandanEpisodeId;
    int? dandanAnimeId = existing?.dandanAnimeId;
    String matchSource = existing?.matchSource ?? 'auto';
    String? animeTitle;
    String? episodeTitle;

    if (dandanEpisodeId == null) {
      final file = File(filePath);
      final fileSize = file.existsSync() ? file.lengthSync() : 0;
      final fileName = p.basename(filePath);

      final matchResult = await _apiService.matchVideo(
        fileName: fileName,
        fileHash: fileHash16mb,
        fileSize: fileSize,
        videoDurationSeconds: durationSeconds,
      );

      if (matchResult.matches.isEmpty) {
        await _upsertLocalMediaFile(
          filePath: filePath,
          fileName: fileName,
          fileSize: fileSize,
          fileHash16mb: fileHash16mb,
          durationMs: durationSeconds * 1000,
          episodeSort: parsedEpisode,
        );
        return null;
      }

      final best = matchResult.matches.first;
      dandanEpisodeId = best.episodeId;
      dandanAnimeId = best.animeId;
      animeTitle = best.animeTitle;
      episodeTitle = best.episodeTitle;
      matchSource = 'auto';

      await _upsertLocalMediaFile(
        filePath: filePath,
        fileName: fileName,
        fileSize: fileSize,
        fileHash16mb: fileHash16mb,
        durationMs: durationSeconds * 1000,
        dandanAnimeId: dandanAnimeId,
        dandanEpisodeId: dandanEpisodeId,
        episodeSort: parsedEpisode,
        matchSource: matchSource,
      );
    }

    final (comments, fromCache) = await loadCommentsByEpisodeId(
      dandanEpisodeId,
      forceRefresh: forceRefreshComments,
    );

    return DanmakuLoadResult(
      dandanEpisodeId: dandanEpisodeId,
      dandanAnimeId: dandanAnimeId,
      comments: comments,
      fromCache: fromCache,
      matchSource: matchSource,
      animeTitle: animeTitle,
      episodeTitle: episodeTitle,
    );
  }

  /// Manually re-binds a local file to a chosen DanDanPlay episode and marks
  /// `match_source = 'manual'` so automatic rescans never overwrite it.
  Future<DanmakuLoadResult> manualBindEpisode({
    required String filePath,
    required String fileHash16mb,
    required int durationSeconds,
    required DandanSearchEpisodeItem selected,
  }) async {
    final file = File(filePath);
    final fileSize = file.existsSync() ? file.lengthSync() : 0;
    final fileName = p.basename(filePath);

    await _upsertLocalMediaFile(
      filePath: filePath,
      fileName: fileName,
      fileSize: fileSize,
      fileHash16mb: fileHash16mb,
      durationMs: durationSeconds * 1000,
      dandanAnimeId: selected.animeId,
      dandanEpisodeId: selected.episodeId,
      matchSource: 'manual',
    );

    final (comments, fromCache) = await loadCommentsByEpisodeId(
      selected.episodeId,
    );

    return DanmakuLoadResult(
      dandanEpisodeId: selected.episodeId,
      dandanAnimeId: selected.animeId,
      comments: comments,
      fromCache: fromCache,
      matchSource: 'manual',
      animeTitle: selected.animeTitle,
      episodeTitle: selected.episodeTitle,
    );
  }

  Future<List<DandanSearchEpisodeItem>> searchEpisodes({
    required String anime,
    String? episode,
  }) {
    return _apiService.searchEpisodes(anime: anime, episode: episode);
  }

  Future<(List<DanmakuComment>, bool)> loadCommentsByEpisodeId(
    int episodeId, {
    bool forceRefresh = false,
  }) async {
    if (!forceRefresh) {
      final cached = await (_db.select(_db.danmakuCache)
            ..where((t) => t.dandanEpisodeId.equals(episodeId)))
          .getSingleOrNull();

      if (cached != null) {
        final age = DateTime.now().difference(cached.fetchedAt);
        if (age < AppConstants.danmakuCacheTtl) {
          final parsed =
              await DanmakuParser.parseCommentsJson(cached.commentsJson);
          return (parsed, true);
        }
      }
    }

    final rawJson = await _apiService.fetchCommentsRawJson(episodeId);
    final parsed = await DanmakuParser.parseCommentsJson(rawJson);

    await _db.into(_db.danmakuCache).insertOnConflictUpdate(
          DanmakuCacheCompanion.insert(
            dandanEpisodeId: Value(episodeId),
            commentsJson: rawJson,
            commentCount: parsed.length,
            fetchedAt: Value(DateTime.now()),
          ),
        );

    return (parsed, false);
  }

  Future<void> _upsertLocalMediaFile({
    required String filePath,
    required String fileName,
    required int fileSize,
    required String fileHash16mb,
    required int durationMs,
    int? dandanAnimeId,
    int? dandanEpisodeId,
    double? episodeSort,
    String? matchSource,
  }) async {
    final existing = await (_db.select(_db.localMediaFiles)
          ..where((t) => t.filePath.equals(filePath)))
        .getSingleOrNull();

    if (existing == null) {
      await _db.into(_db.localMediaFiles).insert(
            LocalMediaFilesCompanion.insert(
              filePath: filePath,
              fileName: fileName,
              fileSize: fileSize,
              fileHash16mb: fileHash16mb,
              durationMs: Value(durationMs),
              dandanAnimeId: Value(dandanAnimeId),
              dandanEpisodeId: Value(dandanEpisodeId),
              episodeSort: Value(episodeSort),
              matchSource: Value(matchSource ?? 'auto'),
              lastPlayedAt: Value(DateTime.now()),
            ),
          );
      return;
    }

    final shouldUpdateBinding =
        matchSource == 'manual' || existing.matchSource != 'manual';

    await (_db.update(_db.localMediaFiles)
          ..where((t) => t.id.equals(existing.id)))
        .write(
      LocalMediaFilesCompanion(
        fileSize: Value(fileSize),
        fileHash16mb: Value(fileHash16mb),
        durationMs: durationMs > 0 ? Value(durationMs) : const Value.absent(),
        dandanAnimeId: shouldUpdateBinding && dandanAnimeId != null
            ? Value(dandanAnimeId)
            : const Value.absent(),
        dandanEpisodeId: shouldUpdateBinding && dandanEpisodeId != null
            ? Value(dandanEpisodeId)
            : const Value.absent(),
        matchSource: shouldUpdateBinding && matchSource != null
            ? Value(matchSource)
            : const Value.absent(),
        lastPlayedAt: Value(DateTime.now()),
      ),
    );
  }
}

final danmakuRepositoryProvider = Provider<DanmakuRepository>((ref) {
  return DanmakuRepository(
    db: ref.watch(appDatabaseProvider),
    apiService: ref.watch(dandanApiServiceProvider),
  );
});
