import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../../core/database/app_database.dart';
import '../../../core/utils/file_hash_util.dart';
import '../../../core/utils/episode_parser.dart';
import '../../bangumi/data/bangumi_api_service.dart';
import '../../bangumi/domain/bangumi_models.dart';
import '../domain/episode_match.dart';
import 'library_scanner.dart';

class LibraryAnimeGroup {
  const LibraryAnimeGroup({required this.subject, required this.episodes});

  final AnimeSubject subject;
  final List<LocalMediaFile> episodes;

  String get displayTitle =>
      (subject.titleCn != null && subject.titleCn!.trim().isNotEmpty)
      ? subject.titleCn!.trim()
      : subject.title;

  int get syncedCount => episodes.where((e) => e.bgmSynced).length;

  // 公开刮削不会读取同步账号收藏，未知状态不能显示为「未收藏」。
  String get statusLabel => subject.collectionType == null
      ? '已关联'
      : BangumiCollectionType.labelOf(subject.collectionType);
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

  List<VideoGroup> get pending => VideoGroup.split(
    unmatchedFiles
        .where(
          (file) =>
              file.bgmSubjectId == null &&
              file.bgmEpisodeId == null &&
              !file.bgmSynced,
        )
        .map(
          (file) => ScannedVideoFile(
            filePath: file.filePath,
            fileName: file.fileName,
            fileSize: file.fileSize,
            parsedEpisode: EpisodeParser.parse(file.fileName),
          ),
        ),
  );
}

class LibraryRepository {
  LibraryRepository({required AppDatabase db, required this.catalog})
    : _db = db;

  final AppDatabase _db;
  final BangumiApiService catalog;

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
        LibraryAnimeGroup(subject: subjectByBgmId[entry.key]!, episodes: eps),
      );
    }

    int statusPriority(int? type) => switch (type) {
          BangumiCollectionType.doing => 0,
          BangumiCollectionType.wish => 1,
          BangumiCollectionType.collect => 2,
          BangumiCollectionType.onHold => 3,
          BangumiCollectionType.dropped => 4,
          _ => 5,
        };

    animeGroups.sort((a, b) {
      final pa = statusPriority(a.subject.collectionType);
      final pb = statusPriority(b.subject.collectionType);
      if (pa != pb) return pa.compareTo(pb);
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
    final normalized = _directory(rawPath);
    final existing = await (_db.select(
      _db.libraryFolders,
    )..where((t) => t.path.equals(normalized))).getSingleOrNull();
    if (existing != null) return existing;

    final name = p.basename(normalized);
    final id = await _db
        .into(_db.libraryFolders)
        .insert(
          LibraryFoldersCompanion.insert(
            path: normalized,
            name: name.isEmpty ? normalized : name,
          ),
        );

    return (_db.select(
      _db.libraryFolders,
    )..where((t) => t.id.equals(id))).getSingle();
  }

  Future<void> removeFolder(int folderId) async {
    await (_db.delete(
      _db.libraryFolders,
    )..where((t) => t.id.equals(folderId))).go();
  }

  static String _directory(String raw) {
    final path = p.normalize(raw.trim());
    if (!p.isAbsolute(path) ||
        path.contains('\u0000') ||
        path == p.rootPrefix(path)) {
      throw const FormatException('请选择具体的番剧目录');
    }
    return path;
  }

  /// 从追番页选目录时只读取文件名和大小。放弃预览不新增目录或媒体记录。
  Future<List<VideoGroup>> inspect(String path) async {
    final files = await LibraryScanner.scanDirectory(_directory(path));
    final assigned =
        await (_db.select(_db.localMediaFiles)..where(
              (t) =>
                  t.bgmSubjectId.isNotNull() |
                  t.bgmEpisodeId.isNotNull() |
                  t.bgmSynced,
            ))
            .map((f) => f.filePath)
            .get();
    final skip = assigned.toSet();
    return VideoGroup.split(
      files.where((file) => !skip.contains(file.filePath)),
    );
  }

  Future<LocalMediaFile?> _lookup(String path) => (_db.select(
    _db.localMediaFiles,
  )..where((f) => f.filePath.equals(path))).getSingleOrNull();

  Future<FolderBinding?> _rule(SeriesKey key) =>
      (_db.select(_db.folderBindings)..where(
            (r) =>
                r.directory.equals(key.directory) &
                r.seriesKey.equals(key.series),
          ))
          .getSingleOrNull();

  /// 普通扫描只登记视频。仅复用已经确认的目录规则，不再请求弹弹play判定番剧。
  Future<int> scanFolder(
    LibraryFolder folder, {
    void Function(String)? onProgress,
  }) async {
    onProgress?.call('正在扫描 ${folder.name}…');
    final files = await LibraryScanner.scanDirectory(folder.path);
    final pending = <ScannedVideoFile>[];
    var count = 0;
    for (final file in files) {
      onProgress?.call('正在处理 (${++count}/${files.length}) ${file.fileName}');
      final existing = await _lookup(file.filePath);
      if (existing == null) {
        final hash = await FileHashUtil.computeFirst16MbMd5(file.filePath);
        await _db
            .into(_db.localMediaFiles)
            .insert(
              _newFile(folder.id, file, hash),
              mode: InsertMode.insertOrIgnore,
            );
      } else if (existing.fileSize != file.fileSize) {
        // 同路径被替换后旧指纹已不再适用；已确认的老映射不能静默套在另一部视频上。
        final hash = await FileHashUtil.computeFirst16MbMd5(file.filePath);
        if (existing.bgmSubjectId != null && hash != existing.fileHash16mb) {
          throw StateError('文件内容已变更，请核对 ${file.fileName} 的关联');
        }
        await (_db.update(
          _db.localMediaFiles,
        )..where((t) => t.id.equals(existing.id))).write(
          LocalMediaFilesCompanion(
            folderId: Value(folder.id),
            fileSize: Value(file.fileSize),
            fileHash16mb: Value(hash),
          ),
        );
      } else if (existing.folderId == null) {
        await (_db.update(_db.localMediaFiles)
              ..where((t) => t.id.equals(existing.id)))
            .write(LocalMediaFilesCompanion(folderId: Value(folder.id)));
      }
      if (existing?.bgmSubjectId == null &&
          existing?.bgmEpisodeId == null &&
          existing?.bgmSynced != true) {
        pending.add(file);
      }
    }

    final cache = <int, List<BangumiEpisode>>{};
    for (final group in VideoGroup.split(pending)) {
      final rule = await _rule(group.key);
      if (rule == null) continue;
      final episodes = cache[rule.subjectId] ??= await catalog.getMainEpisodes(
        rule.subjectId,
      );
      final matches = group.preview(episodes, rule.episodeOffset);
      await _db.transaction(() async {
        if (await _rule(group.key) != rule) return;
        for (final match in matches) {
          if (match.episode != null) {
            await _link(
              match,
              folderId: rule.folderId,
              subjectId: rule.subjectId,
            );
          }
        }
      });
    }
    await (_db.update(_db.libraryFolders)..where((t) => t.id.equals(folder.id)))
        .write(LibraryFoldersCompanion(lastScannedAt: Value(DateTime.now())));
    return files.length;
  }

  LocalMediaFilesCompanion _newFile(
    int folderId,
    ScannedVideoFile file,
    String hash,
  ) => LocalMediaFilesCompanion.insert(
    folderId: Value(folderId),
    filePath: file.filePath,
    fileName: file.fileName,
    fileSize: file.fileSize,
    fileHash16mb: hash,
    episodeSort: Value(file.parsedEpisode),
  );

  /// 存储条件在事务中再次检查，避免预览期间的重扫、播放或另一次绑定覆盖用户数据。
  Future<int> _link(
    EpisodeMatch match, {
    required int folderId,
    required int subjectId,
  }) {
    final ep = match.episode!;
    if (ep.subjectId != subjectId) throw StateError('剧集与所选番剧不一致');
    return (_db.update(_db.localMediaFiles)..where(
          (file) =>
              file.filePath.equals(match.file.filePath) &
              file.bgmSubjectId.isNull() &
              file.bgmEpisodeId.isNull() &
              file.bgmSynced.equals(false),
        ))
        .write(
          LocalMediaFilesCompanion(
            folderId: Value(folderId),
            bgmSubjectId: Value(subjectId),
            bgmEpisodeId: Value(ep.id),
            episodeSort: Value(ep.sort),
            matchSource: match.isManual
                ? const Value('manual')
                : const Value.absent(),
          ),
        );
  }

  /// 哈希和磁盘检查放在事务外，确认时统一落库。既有弹幕绑定与本地进度均保留。
  /// 当所有生效条目均为用户手动指定（如单集 OVA / 剧场版）时，仅落库文件映射而不写入目录自动规则，
  /// 避免在公共目录（如 `Movies/`）中锁定其他无关文件。
  Future<int> confirm(
    VideoGroup group,
    BangumiSubject subject,
    List<BangumiEpisode> episodes,
    int offset, {
    Map<String, BangumiEpisode?> manualSelections = const {},
  }) async {
    final directory = _directory(group.key.directory);
    if (subject.id <= 0 ||
        subject.displayTitle.trim().isEmpty ||
        offset.abs() > 9999) {
      throw const FormatException('作品或集数偏移无效');
    }
    final matches = group
        .preview(episodes, offset, manualSelections: manualSelections)
        .where((m) => m.episode != null)
        .toList();
    if (matches.isEmpty) throw StateError('没有可关联的剧集');
    for (final match in matches) {
      if (match.episode!.subjectId != subject.id) {
        throw StateError('剧集与所选番剧不一致');
      }
    }
    final hasAutoMatches = matches.any((m) => !m.isManual);
    final hashes = <String, String>{};
    for (final match in matches) {
      final file = match.file;
      if (p.dirname(file.filePath) != directory ||
          await FileSystemEntity.type(file.filePath, followLinks: false) !=
              FileSystemEntityType.file ||
          await File(file.filePath).length() != file.fileSize) {
        throw StateError('文件已变动，请重新扫描');
      }
      final existing = await _lookup(file.filePath);
      if (existing == null) {
        hashes[file.filePath] = await FileHashUtil.computeFirst16MbMd5(
          file.filePath,
        );
      } else if (existing.fileSize != file.fileSize) {
        throw StateError('文件已变动，请重新扫描');
      }
    }
    return _db.transaction(() async {
      if (hasAutoMatches) {
        final previous = await _rule(group.key);
        if (previous != null &&
            (previous.subjectId != subject.id ||
                previous.episodeOffset != offset)) {
          throw StateError('已有其他绑定规则，请先在媒体库移除原目录规则');
        }
      }
      final roots = await _db.select(_db.libraryFolders).get();
      roots.sort((a, b) => b.path.length.compareTo(a.path.length));
      final folder =
          roots
              .where(
                (f) =>
                    p.equals(f.path, directory) ||
                    p.isWithin(f.path, directory),
              )
              .firstOrNull ??
          await addFolder(directory);
      if (hasAutoMatches) {
        final rule = FolderBinding(
          folderId: folder.id,
          directory: directory,
          seriesKey: group.key.series,
          subjectId: subject.id,
          episodeOffset: offset,
        );
        await _db.into(_db.folderBindings).insertOnConflictUpdate(rule);
      }
      final metadata = AnimeSubjectsCompanion.insert(
        bgmSubjectId: Value(subject.id),
        title: subject.name,
        titleCn: Value(subject.nameCn),
        coverUrl: Value(subject.coverUrl),
        totalEpisodes: Value(subject.totalEpisodes),
        updatedAt: Value(DateTime.now()),
      );
      await _db
          .into(_db.animeSubjects)
          .insert(
            metadata,
            onConflict: DoUpdate(
              (_) => metadata,
              target: [_db.animeSubjects.bgmSubjectId],
            ),
          );
      for (final match in matches) {
        final hash = hashes[match.file.filePath];
        if (hash != null) {
          await _db
              .into(_db.localMediaFiles)
              .insert(
                _newFile(folder.id, match.file, hash),
                mode: InsertMode.insertOrIgnore,
              );
        }
        if (await _link(
              match,
              folderId: folder.id,
              subjectId: subject.id,
            ) !=
            1) {
          throw StateError('关联已变更，请刷新后重新预览');
        }
      }
      return matches.length;
    });
  }
}

final libraryRepositoryProvider = Provider<LibraryRepository>((ref) {
  return LibraryRepository(
    db: ref.watch(appDatabaseProvider),
    catalog: BangumiApiService(ref.watch(publicBangumiDioProvider)),
  );
});
