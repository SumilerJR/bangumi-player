import 'package:bangumi_player/core/database/app_database.dart';
import 'package:bangumi_player/features/bangumi/data/bangumi_collection_service.dart';
import 'package:bangumi_player/features/bangumi/presentation/collection_poster.dart';
import 'package:bangumi_player/features/library/domain/local_episode_counts.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

LocalMediaFile _media({
  required int id,
  required String fileName,
  double? episodeSort,
  int? episodeType,
  String dir = '/Movies/Tatami',
}) {
  return LocalMediaFile(
    id: id,
    folderId: 1,
    filePath: '$dir/$fileName',
    fileName: fileName,
    fileSize: 100,
    fileHash16mb: 'hash$id',
    durationMs: 0,
    lastPositionMs: 0,
    dandanAnimeId: null,
    dandanEpisodeId: null,
    bgmSubjectId: 4019,
    bgmEpisodeId: 1000 + id,
    episodeSort: episodeSort,
    episodeType: episodeType,
    matchSource: 'auto',
    bgmSynced: false,
    lastPlayedAt: null,
  );
}

void main() {
  test('按章节类型精准分类计数并格式化（纯正片 / 正片+SP / 仅SP / 含其它特典）', () {
    final mainOnly = [
      _media(id: 1, fileName: 'ep01.mkv', episodeSort: 1, episodeType: 0),
      _media(id: 2, fileName: 'ep02.mkv', episodeSort: 2, episodeType: 0),
    ];
    expect(
      LocalEpisodeCounts.fromFiles(mainOnly).formatBadgeLabel(),
      '本地 2 集',
    );

    final mainAndSp = [
      for (var i = 1; i <= 11; i++)
        _media(
          id: i,
          fileName: '[VCB-Studio] The Tatami Galaxy [${i.toString().padLeft(2, '0')}].mkv',
          episodeSort: i.toDouble(),
          episodeType: 0,
        ),
      for (var i = 1; i <= 3; i++)
        _media(
          id: 100 + i,
          fileName: '[VCB-Studio] The Tatami Galaxy [SP0$i].mkv',
          episodeSort: i.toDouble(),
          episodeType: 1,
        ),
    ];
    final counts = LocalEpisodeCounts.fromFiles(mainAndSp);
    expect(counts.mainCount, 11);
    expect(counts.spCount, 3);
    expect(counts.otherCount, 0);
    expect(counts.formatBreakdown(), '11 集 + 3 SP');
    expect(counts.formatBadgeLabel(), '本地 11 集 + 3 SP');

    final spOnly = [
      _media(id: 1, fileName: 'SP01.mkv', episodeSort: 1, episodeType: 1),
      _media(id: 2, fileName: 'SP02.mkv', episodeSort: 2, episodeType: 1),
    ];
    expect(LocalEpisodeCounts.fromFiles(spOnly).formatBadgeLabel(), '本地 2 SP');

    final withOther = [
      _media(id: 1, fileName: 'ep01.mkv', episodeSort: 1, episodeType: 0),
      _media(id: 2, fileName: 'sp01.mkv', episodeSort: 1, episodeType: 1),
      _media(id: 3, fileName: 'ncop.mkv', episodeSort: 1, episodeType: 2),
    ];
    expect(
      LocalEpisodeCounts.fromFiles(withOther).formatBadgeLabel(),
      '本地 1 集 + 1 SP + 1 特典',
    );
  });

  test('旧库未回填 episodeType（null）时自动按文件名 SP 特征回退识别，且显式值优先级最高', () {
    final legacyMain = _media(
      id: 1,
      fileName: '[VCB-Studio] The Tatami Galaxy [01].mkv',
      episodeSort: 1,
      episodeType: null,
    );
    final legacySp = _media(
      id: 2,
      fileName: '[VCB-Studio] The Tatami Galaxy [SP01].mkv',
      episodeSort: 1,
      episodeType: null,
    );
    // 手动将 OVA.mp4 显式绑为正片（type == 0）时必须尊重显式值
    final explicitMainOva = _media(
      id: 3,
      fileName: 'OVA.mp4',
      episodeSort: 1,
      episodeType: 0,
    );

    expect(LocalEpisodeCounts.effectiveEpisodeType(legacyMain), 0);
    expect(LocalEpisodeCounts.effectiveEpisodeType(legacySp), 1);
    expect(LocalEpisodeCounts.effectiveEpisodeType(explicitMainOva), 0);
    expect(
      LocalEpisodeCounts.fromFiles([legacyMain, legacySp]).formatBadgeLabel(),
      '本地 1 集 + 1 SP',
    );
  });

  test('compareEpisodes 保证所有正片排在 SP 之前，避免第 1 话与 SP 1 交错', () {
    final files = [
      _media(id: 1, fileName: 'SP01.mkv', episodeSort: 1, episodeType: 1),
      _media(id: 2, fileName: '02.mkv', episodeSort: 2, episodeType: 0),
      _media(id: 3, fileName: '01.mkv', episodeSort: 1, episodeType: 0),
      _media(id: 4, fileName: 'SP02.mkv', episodeSort: 2, episodeType: 1),
    ]..sort(LocalEpisodeCounts.compareEpisodes);

    expect(
      files.map((f) => f.fileName).toList(),
      equals(['01.mkv', '02.mkv', 'SP01.mkv', 'SP02.mkv']),
    );
  });

  test('数据库从 v2 升级至 v3 时平滑添加 episode_type 列并保留存量记录', () async {
    final db = AppDatabase(
      NativeDatabase.memory(
        setup: (raw) {
          raw.execute('''
            CREATE TABLE library_folders (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              path TEXT NOT NULL UNIQUE,
              name TEXT NOT NULL,
              last_scanned_at INTEGER
            )
          ''');
          raw.execute('''
            CREATE TABLE folder_bindings (
              folder_id INTEGER NOT NULL,
              directory TEXT NOT NULL,
              series_key TEXT NOT NULL,
              subject_id INTEGER NOT NULL,
              episode_offset INTEGER NOT NULL DEFAULT 0,
              PRIMARY KEY (directory, series_key)
            )
          ''');
          raw.execute('''
            CREATE TABLE local_media_files (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              folder_id INTEGER,
              file_path TEXT NOT NULL UNIQUE,
              file_name TEXT NOT NULL,
              file_size INTEGER NOT NULL,
              file_hash16mb TEXT NOT NULL,
              duration_ms INTEGER NOT NULL DEFAULT 0,
              last_position_ms INTEGER NOT NULL DEFAULT 0,
              dandan_anime_id INTEGER,
              dandan_episode_id INTEGER,
              bgm_subject_id INTEGER,
              bgm_episode_id INTEGER,
              episode_sort REAL,
              match_source TEXT NOT NULL DEFAULT 'auto',
              bgm_synced INTEGER NOT NULL DEFAULT 0,
              last_played_at INTEGER
            )
          ''');
          raw.execute(
            "INSERT INTO local_media_files (file_path, file_name, file_size, file_hash16mb, bgm_subject_id, bgm_episode_id, episode_sort) VALUES ('/a/SP01.mkv', 'SP01.mkv', 10, 'h', 4019, 99, 1.0)",
          );
          raw.execute('PRAGMA user_version = 2');
        },
      ),
    );
    addTearDown(db.close);

    final row = await db.select(db.localMediaFiles).getSingle();
    expect(row.fileName, 'SP01.mkv');
    expect(row.episodeType, isNull);
    expect(LocalEpisodeCounts.effectiveEpisodeType(row), 1);
  });

  testWidgets('CollectionPoster 混合正片与 SP 时展示「本地 11 集 + 3 SP」而非「本地 14 集」', (
    tester,
  ) async {
    final files = [
      for (var i = 1; i <= 11; i++)
        _media(
          id: i,
          fileName: 'The Tatami Galaxy [$i].mkv',
          episodeSort: i.toDouble(),
          episodeType: 0,
        ),
      for (var i = 1; i <= 3; i++)
        _media(
          id: 100 + i,
          fileName: 'The Tatami Galaxy [SP0$i].mkv',
          episodeSort: i.toDouble(),
          episodeType: 1,
        ),
    ];

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 220,
            height: 360,
            child: CollectionPoster(
              item: const AnimeCollection(
                subjectId: 4019,
                title: '四叠半神话大系',
                watched: 0,
                total: 11,
                score: 8.6,
              ),
              files: files,
              localError: false,
            ),
          ),
        ),
      ),
    );

    expect(find.text('本地 11 集 + 3 SP'), findsOneWidget);
    expect(find.text('已看 0 / 11 话'), findsOneWidget);
    expect(find.text('本地 14 集'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
