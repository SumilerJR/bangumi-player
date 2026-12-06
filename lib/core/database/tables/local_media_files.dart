import 'package:drift/drift.dart';

import 'library_folders.dart';

class LocalMediaFiles extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get folderId => integer()
      .nullable()
      .references(LibraryFolders, #id, onDelete: KeyAction.setNull)();
  TextColumn get filePath => text().unique()();
  TextColumn get fileName => text()();
  IntColumn get fileSize => integer()();
  TextColumn get fileHash16mb => text()();
  IntColumn get durationMs => integer().withDefault(const Constant(0))();
  IntColumn get lastPositionMs => integer().withDefault(const Constant(0))();
  IntColumn get dandanAnimeId => integer().nullable()();
  IntColumn get dandanEpisodeId => integer().nullable()();
  IntColumn get bgmSubjectId => integer().nullable()();
  IntColumn get bgmEpisodeId => integer().nullable()();
  RealColumn get episodeSort => real().nullable()();

  /// 'auto' or 'manual'. Manual bindings must not be overwritten by rescans.
  TextColumn get matchSource => text().withDefault(const Constant('auto'))();
  BoolColumn get bgmSynced => boolean().withDefault(const Constant(false))();
  DateTimeColumn get lastPlayedAt => dateTime().nullable()();
}
