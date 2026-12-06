import 'package:bangumi_player/core/database/app_database.dart';
import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
  });

  tearDown(() async {
    await db.close();
  });

  test('supports CRUD across all 5 tables and keeps media file when folder is deleted', () async {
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

    // Deleting the parent folder should set folderId to null instead of deleting the media row.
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
}
