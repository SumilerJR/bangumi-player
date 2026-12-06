import 'package:drift/drift.dart';

class LibraryFolders extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get path => text().unique()();
  TextColumn get name => text()();
  DateTimeColumn get lastScannedAt => dateTime().nullable()();
}
