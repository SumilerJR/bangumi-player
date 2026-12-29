import 'dart:io';

import 'package:bangumi_player/core/database/app_database.dart';
import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import '../../helpers/database_v1.dart';

const _v1Library =
    '''
  $databaseV1Schema
  INSERT INTO library_folders (id, path, name) VALUES (7, '/anime', '番剧');
  INSERT INTO local_media_files
    (id, folder_id, file_path, file_name, file_size, file_hash16mb, last_position_ms)
    VALUES (11, 7, '/anime/ep01.mp4', 'ep01.mp4', 100, 'abc', 42000);
''';

const _createBindings = '''
  CREATE TABLE folder_bindings (
    folder_id INTEGER NOT NULL REFERENCES library_folders(id) ON DELETE CASCADE,
    directory TEXT NOT NULL,
    series_key TEXT NOT NULL,
    subject_id INTEGER NOT NULL,
    episode_offset INTEGER NOT NULL,
    PRIMARY KEY (directory, series_key)
  );
''';

const _v2Library =
    '''
  $_v1Library
  $_createBindings
  PRAGMA user_version = 2;
''';

const _findBindings =
    "SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'folder_bindings'";

class _FailingDatabase extends AppDatabase {
  _FailingDatabase(QueryExecutor super.executor);

  @override
  Migrator createMigrator() => _FailingMigrator(this);
}

class _FailingMigrator extends Migrator {
  _FailingMigrator(super.database);

  static final failure = StateError('模拟添加 episode_type 列时失败');

  @override
  Future<void> addColumn(TableInfo table, GeneratedColumn column) async {
    // 先确认第一步已执行，再让第二步在事务提交前失败，验证两次结构变更一起回滚。
    expect(await database.customSelect(_findBindings).get(), hasLength(1));
    expect(table.actualTableName, 'local_media_files');
    expect(column.name, 'episode_type');
    await super.addColumn(table, column);
    throw failure;
  }
}

AppDatabase _openLegacyLibrary(String sql) {
  final db = AppDatabase(
    NativeDatabase.memory(setup: (raw) => raw.execute(sql)),
  );
  addTearDown(db.close);
  return db;
}

Future<File> _temporaryDatabaseFile() async {
  final directory = await Directory.systemTemp.createTemp('bangumi_migration_');
  addTearDown(() => directory.delete(recursive: true));
  return File(p.join(directory.path, 'legacy.sqlite'));
}

Future<void> _expectMigratedLibrary(
  AppDatabase db, {
  int? episodeType,
  List<FolderBinding> bindings = const [],
}) async {
  final version = await db.customSelect('PRAGMA user_version').getSingle();
  expect(version.read<int>('user_version'), 3);

  // Drift 读取缺失的可空列也可能得到 null，需要直接检查 SQLite 表结构。
  final columns = await db
      .customSelect("PRAGMA table_info('local_media_files')")
      .get();
  expect(
    columns.where((column) => column.read<String>('name') == 'episode_type'),
    hasLength(1),
  );

  expect(await db.select(db.folderBindings).get(), bindings);
  final folder = await db.select(db.libraryFolders).getSingle();
  expect(folder.id, 7);
  expect(folder.path, '/anime');
  expect(folder.name, '番剧');
  final media = await db.select(db.localMediaFiles).getSingle();
  expect(media.id, 11);
  expect(media.folderId, folder.id);
  expect(media.filePath, '/anime/ep01.mp4');
  expect(media.lastPositionMs, 42000);
  expect(media.episodeType, episodeType);
}

void main() {
  test('五张表支持增删改查，删除目录后保留媒体记录', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);

    final folderId = await db.into(db.libraryFolders).insert(
          LibraryFoldersCompanion.insert(
            path: '/anime/frieren',
            name: 'Frieren',
          ),
        );

    await db.into(db.animeSubjects).insert(
          AnimeSubjectsCompanion.insert(
            bgmSubjectId: const Value(400602),
            dandanAnimeId: const Value(18163),
            title: '葬送のフリーレン',
            titleCn: const Value('葬送的芙莉莲'),
            totalEpisodes: const Value(28),
            collectionType: const Value(3),
          ),
        );

    final mediaId = await db.into(db.localMediaFiles).insert(
          LocalMediaFilesCompanion.insert(
            folderId: Value(folderId),
            filePath: '/anime/frieren/01.mkv',
            fileName: '01.mkv',
            fileSize: 1024000,
            fileHash16mb: 'd41d8cd98f00b204e9800998ecf8427e',
            episodeSort: const Value(1.0),
          ),
        );

    await db.into(db.danmakuCache).insert(
          DanmakuCacheCompanion.insert(
            dandanEpisodeId: const Value(181630001),
            commentsJson: '[]',
            commentCount: 0,
          ),
        );

    await db.into(db.syncQueue).insert(
          SyncQueueCompanion.insert(
            mediaFileId: mediaId,
            bgmSubjectId: 400602,
            bgmEpisodeId: 123456,
          ),
        );

    // 删除目录只应解除媒体的目录关联，保留媒体记录。
    await (db.delete(db.libraryFolders)..where((t) => t.id.equals(folderId)))
        .go();

    final media = await (db.select(db.localMediaFiles)
          ..where((t) => t.id.equals(mediaId)))
        .getSingle();

    expect(media.folderId, isNull);
    expect(media.matchSource, equals('auto'));
    expect(media.bgmSynced, isFalse);

    final pendingSyncs = await db.select(db.syncQueue).get();
    expect(pendingSyncs.length, equals(1));
    expect(pendingSyncs.first.status, equals('pending'));
    expect(pendingSyncs.first.targetType, equals(2));
  });

  test('v2 升级到 v3 时保留已有的 episode_type 列及其数据', () async {
    final db = _openLegacyLibrary('''
      $_v2Library
      ALTER TABLE local_media_files ADD COLUMN episode_type INTEGER;
      UPDATE local_media_files SET episode_type = 0;
    ''');
    await _expectMigratedLibrary(db, episodeType: 0);
  });

  test('v2 升级到 v3 时补齐唯一的 episode_type 列并支持非空值读写', () async {
    final db = _openLegacyLibrary(_v2Library);
    await _expectMigratedLibrary(db);

    final updated = await db
        .update(db.localMediaFiles)
        .write(const LocalMediaFilesCompanion(episodeType: Value(1)));
    expect(updated, 1);
    final media = await db.select(db.localMediaFiles).getSingle();
    expect(media.episodeType, 1);
  });

  test('v1 直升 v3 时创建空绑定表并补齐章节类型，保留原目录与播放进度', () async {
    final db = _openLegacyLibrary(_v1Library);
    await _expectMigratedLibrary(db);
  });

  test('v1 已有绑定表时仍可升到 v3 并保留用户确认过的绑定', () async {
    final db = _openLegacyLibrary('''
      $_v1Library
      $_createBindings
      INSERT INTO folder_bindings VALUES (7, '/anime', '剧集', 123, -12);
    ''');
    await _expectMigratedLibrary(
      db,
      bindings: const [
        FolderBinding(
          folderId: 7,
          directory: '/anime',
          seriesKey: '剧集',
          subjectId: 123,
          episodeOffset: -12,
        ),
      ],
    );
  });

  test('v1 直升 v3 加列失败时回滚并保留版本 1，重新打开同一文件可重试成功', () async {
    final file = await _temporaryDatabaseFile();
    late void Function() verifyRollback;
    final failed = _FailingDatabase(
      NativeDatabase(
        file,
        setup: (raw) {
          raw.execute(_v1Library);
          // Drift 会缓存打开失败的异常，在关闭连接前直接检查 SQLite，排除关库时自动回滚。
          verifyRollback = () {
            expect(raw.autocommit, isTrue);
            expect(raw.userVersion, 1);
            expect(raw.select(_findBindings), isEmpty);
            final columns = raw.select(
              "PRAGMA table_info('local_media_files')",
            );
            expect(
              columns.map((row) => row['name']),
              isNot(contains('episode_type')),
            );
          };
        },
      ),
    );
    try {
      await expectLater(
        failed.customSelect('PRAGMA user_version').getSingle(),
        throwsA(same(_FailingMigrator.failure)),
      );
      verifyRollback();
    } finally {
      await failed.close();
    }

    final retried = AppDatabase(NativeDatabase(file));
    addTearDown(retried.close);
    await _expectMigratedLibrary(retried);
  });

  test('已有 WAL 文件库从 v1 升级到 v3 后保持 WAL 并开启外键', () async {
    final file = await _temporaryDatabaseFile();
    final db = AppDatabase(
      NativeDatabase(
        file,
        setup: (raw) {
          // 升级前就启用 WAL，确保迁移事务本身也在 WAL 模式下执行。
          final mode = raw.select('PRAGMA journal_mode = WAL');
          expect(mode.single['journal_mode'], 'wal');
          raw.execute('PRAGMA foreign_keys = OFF');
          raw.execute(_v1Library);
        },
      ),
    );
    addTearDown(db.close);
    await _expectMigratedLibrary(db);

    final mode = await db.customSelect('PRAGMA journal_mode').getSingle();
    expect(mode.read<String>('journal_mode'), 'wal');
    final keys = await db.customSelect('PRAGMA foreign_keys').getSingle();
    expect(keys.read<int>('foreign_keys'), 1);
  });

  for (final version in [1, 2]) {
    test('v$version 缺少 local_media_files 时中止迁移并保留原版本', () async {
      late int Function() readVersion;
      final db = AppDatabase(
        NativeDatabase.memory(
          setup: (raw) {
            raw.execute(version == 1 ? _v1Library : _v2Library);
            raw.execute('DROP TABLE local_media_files');
            readVersion = () => raw.userVersion;
          },
        ),
      );
      addTearDown(db.close);

      await expectLater(
        db.customSelect('PRAGMA user_version').getSingle(),
        throwsA(
          isA<StateError>().having(
            (error) => error.message,
            '异常原因',
            contains('local_media_files'),
          ),
        ),
      );
      expect(readVersion(), version);
    });
  }
}
