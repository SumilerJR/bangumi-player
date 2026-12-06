import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../../core/database/app_database.dart';
import '../../../core/utils/file_hash_util.dart';
import '../../bangumi/data/bangumi_repository.dart';
import '../../danmaku/data/dandan_api_service.dart';
import 'library_scanner.dart';

class LibraryAnimeGroup {
  const LibraryAnimeGroup({
    required this.subject,
    required this.episodes,
  });

  final AnimeSubject subject;
  final List<LocalMediaFile> episodes;

  String get displayTitle =>
      (subject.titleCn != null && subject.titleCn!.trim().isNotEmpty)
          ? subject.titleCn!.trim()
          : subject.title;

  int get syncedCount => episodes.where((e) => e.bgmSynced).length;
}

class LibrarySnapshot {
  const LibrarySnapshot({
    required this.folders,
    required this.animeGroups,
    required this.unmatchedFiles,
  });

  final List<LibraryFolder> folders;
  final List<LibraryAnimeGroup> animeGroups;
  final List<LocalMediaFile> unmatchedFiles;
}

class LibraryRepository {
  LibraryRepository({
    required AppDatabase db,
    required DandanApiService dandanApi,
    required BangumiRepository bangumiRepo,
  })  : _db = db,
        _dandanApi = dandanApi,
        _bangumiRepo = bangumiRepo;

  final AppDatabase _db;
  final DandanApiService _dandanApi;
  final BangumiRepository _bangumiRepo;

  Future<LibrarySnapshot> loadSnapshot() async {
    final folders = await _db.select(_db.libraryFolders).get();
    final subjects = await _db.select(_db.animeSubjects).get();
    final files = await _db.select(_db.localMediaFiles).get();

    final subjectByBgmId = <int, AnimeSubject>{
      for (final s in subjects)
        if (s.bgmSubjectId != null) s.bgmSubjectId!: s,
    };

    final grouped = <int, List<LocalMediaFile>>{};
    final unmatched = <LocalMediaFile>[];

    for (final f in files) {
      final bgmId = f.bgmSubjectId;
      if (bgmId != null && subjectByBgmId.containsKey(bgmId)) {
        grouped.putIfAbsent(bgmId, () => <LocalMediaFile>[]).add(f);
      } else {
        unmatched.add(f);
      }
    }

    final animeGroups = <LibraryAnimeGroup>[];
    for (final entry in grouped.entries) {
      final eps = entry.value
        ..sort((a, b) {
          final sa = a.episodeSort ?? 99999;
          final sb = b.episodeSort ?? 99999;
          if (sa != sb) return sa.compareTo(sb);
          return a.fileName.compareTo(b.fileName);
        });
      animeGroups.add(
        LibraryAnimeGroup(
          subject: subjectByBgmId[entry.key]!,
          episodes: eps,
        ),
      );
    }

    animeGroups.sort((a, b) {
      // Prioritize Bangumi "Watching" (type == 3) at the top of the poster wall
      final aWatching = a.subject.collectionType == 3 ? 0 : 1;
      final bWatching = b.subject.collectionType == 3 ? 0 : 1;
      if (aWatching != bWatching) return aWatching.compareTo(bWatching);
      return a.displayTitle.compareTo(b.displayTitle);
    });

    unmatched.sort((a, b) => a.fileName.compareTo(b.fileName));

    return LibrarySnapshot(
      folders: folders,
      animeGroups: animeGroups,
      unmatchedFiles: unmatched,
    );
  }

  Future<LibraryFolder> addFolder(String rawPath) async {
    final normalized = p.normalize(rawPath.trim());
    final existing = await (_db.select(_db.libraryFolders)
          ..where((t) => t.path.equals(normalized)))
        .getSingleOrNull();
    if (existing != null) return existing;

    final name = p.basename(normalized);
    final id = await _db.into(_db.libraryFolders).insert(
          LibraryFoldersCompanion.insert(
            path: normalized,
            name: name.isEmpty ? normalized : name,
          ),
        );

    return (_db.select(_db.libraryFolders)..where((t) => t.id.equals(id)))
        .getSingle();
  }

  Future<void> removeFolder(int folderId) async {
    await (_db.delete(_db.libraryFolders)..where((t) => t.id.equals(folderId)))
        .go();
  }

  /// Scans a folder in a background Isolate, computes 16MB MD5 for new or
  /// modified files, and performs read-only DanDanPlay + Bangumi metadata
  /// enrichment without overwriting `manual` bindings.
  Future<int> scanFolder(
    LibraryFolder folder, {
    void Function(String status)? onProgress,
  }) async {
    onProgress?.call('正在扫描 ${folder.name}…');
    final scanned = await LibraryScanner.scanDirectory(folder.path);

    var processed = 0;
    for (final file in scanned) {
      processed++;
      onProgress?.call('正在处理 ($processed/${scanned.length}) ${file.fileName}');

      final existing = await (_db.select(_db.localMediaFiles)
            ..where((t) => t.filePath.equals(file.filePath)))
          .getSingleOrNull();

      final needsHash = existing == null || existing.fileSize != file.fileSize;
      final hash16mb = needsHash
          ? await FileHashUtil.computeFirst16MbMd5(file.filePath)
          : existing.fileHash16mb;

      if (existing == null) {
        await _db.into(_db.localMediaFiles).insert(
              LocalMediaFilesCompanion.insert(
                folderId: Value(folder.id),
                filePath: file.filePath,
                fileName: file.fileName,
                fileSize: file.fileSize,
                fileHash16mb: hash16mb,
                episodeSort: Value(file.parsedEpisode),
              ),
            );
      } else {
        await (_db.update(_db.localMediaFiles)
              ..where((t) => t.id.equals(existing.id)))
            .write(
          LocalMediaFilesCompanion(
            folderId: Value(folder.id),
            fileSize: Value(file.fileSize),
            fileHash16mb: Value(hash16mb),
            episodeSort: existing.episodeSort == null &&
                    file.parsedEpisode != null
                ? Value(file.parsedEpisode)
                : const Value.absent(),
          ),
        );
      }

      // Skip online metadata scraping if manual binding already complete
      final current = await (_db.select(_db.localMediaFiles)
            ..where((t) => t.filePath.equals(file.filePath)))
          .getSingle();

      if (current.bgmSubjectId != null && current.bgmEpisodeId != null) {
        continue;
      }

      try {
        int? dandanAnimeId = current.dandanAnimeId;
        int? dandanEpisodeId = current.dandanEpisodeId;

        if (dandanAnimeId == null && current.matchSource != 'manual') {
          final match = await _dandanApi.matchVideo(
            fileName: file.fileName,
            fileHash: hash16mb,
            fileSize: file.fileSize,
            videoDurationSeconds: current.durationMs ~/ 1000,
          );
          if (match.matches.isNotEmpty) {
            dandanAnimeId = match.matches.first.animeId;
            dandanEpisodeId = match.matches.first.episodeId;
            await (_db.update(_db.localMediaFiles)
                  ..where((t) => t.id.equals(current.id)))
                .write(
              LocalMediaFilesCompanion(
                dandanAnimeId: Value(dandanAnimeId),
                dandanEpisodeId: Value(dandanEpisodeId),
              ),
            );
          }
        }

        if (dandanAnimeId != null) {
          await _bangumiRepo.resolveAndCacheMapping(
            filePath: file.filePath,
            dandanAnimeId: dandanAnimeId,
            episodeSort: current.episodeSort ?? file.parsedEpisode,
          );
        }
      } catch (_) {
        // Continue scanning remaining files if API is unconfigured or offline
      }
    }

    await (_db.update(_db.libraryFolders)
          ..where((t) => t.id.equals(folder.id)))
        .write(LibraryFoldersCompanion(lastScannedAt: Value(DateTime.now())));

    return scanned.length;
  }
}

final libraryRepositoryProvider = Provider<LibraryRepository>((ref) {
  return LibraryRepository(
    db: ref.watch(appDatabaseProvider),
    dandanApi: ref.watch(dandanApiServiceProvider),
    bangumiRepo: ref.watch(bangumiRepositoryProvider),
  );
});
