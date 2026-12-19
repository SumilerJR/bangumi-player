import 'package:drift/drift.dart';

import 'library_folders.dart';

/// 同一目录可能混放多部番或多个季度，只对用户确认过的文件组复用规则。
class FolderBindings extends Table {
  IntColumn get folderId =>
      integer().references(LibraryFolders, #id, onDelete: KeyAction.cascade)();
  TextColumn get directory => text()();
  TextColumn get seriesKey => text()();
  IntColumn get subjectId => integer()();
  IntColumn get episodeOffset => integer()();

  @override
  Set<Column> get primaryKey => {directory, seriesKey};
}
