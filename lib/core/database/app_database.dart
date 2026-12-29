import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'tables/anime_subjects.dart';
import 'tables/danmaku_cache.dart';
import 'tables/folder_bindings.dart';
import 'tables/library_folders.dart';
import 'tables/local_media_files.dart';
import 'tables/sync_queue.dart';

part 'app_database.g.dart';

@DriftDatabase(
  tables: [
    LibraryFolders,
    FolderBindings,
    AnimeSubjects,
    LocalMediaFiles,
    DanmakuCache,
    SyncQueue,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? executor]) : super(executor ?? _openConnection());

  @override
  int get schemaVersion => 3;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (Migrator m) async {
      await m.createAll();
    },
    onUpgrade: (m, from, to) async {
      await transaction(() async {
        // 历史记录没有经过用户确认，不能从已有文件反推整目录的绑定。
        if (from < 2) await m.createTable(folderBindings);
        if (from < 3) {
          final tables = await customSelect(
            "SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'local_media_files'",
          ).get();
          // v1 起就有媒体表，缺表意味着旧库不完整，创建空表会掩盖历史数据缺失。
          if (tables.isEmpty) {
            throw StateError('数据库升级失败，缺少 local_media_files 表');
          }
          final columns = await customSelect(
            "PRAGMA table_info('local_media_files')",
          ).get();
          final hasEpisodeType = columns.any(
            (row) => row.read<String>('name') == 'episode_type',
          );
          if (!hasEpisodeType) {
            await m.addColumn(localMediaFiles, localMediaFiles.episodeType);
          }
        }
      });
    },
    beforeOpen: (OpeningDetails details) async {
      await customStatement('PRAGMA foreign_keys = ON');
      // 启用 WAL 顺序日志模式与 NORMAL 同步，显著降低播放进度定期保存的 SSD 写放大与锁冲突
      try {
        await customStatement('PRAGMA journal_mode = WAL');
        await customStatement('PRAGMA synchronous = NORMAL');
      } catch (_) {}
    },
  );

  static QueryExecutor _openConnection() {
    return driftDatabase(name: 'bangumi_player');
  }
}

final appDatabaseProvider = Provider<AppDatabase>((ref) {
  final db = AppDatabase();
  ref.onDispose(db.close);
  return db;
});
