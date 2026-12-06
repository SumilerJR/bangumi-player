import 'package:drift/drift.dart';

class AnimeSubjects extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get bgmSubjectId => integer().unique().nullable()();
  IntColumn get dandanAnimeId => integer().nullable()();
  TextColumn get title => text()();
  TextColumn get titleCn => text().nullable()();
  TextColumn get coverUrl => text().nullable()();
  IntColumn get totalEpisodes => integer().nullable()();

  /// Bangumi collection type: 1=wish, 2=collect, 3=doing, 4=on_hold, 5=dropped
  IntColumn get collectionType => integer().nullable()();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();
}
