import 'package:drift/drift.dart';

class DanmakuCache extends Table {
  IntColumn get dandanEpisodeId => integer()();
  TextColumn get commentsJson => text()();
  IntColumn get commentCount => integer()();
  DateTimeColumn get fetchedAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {dandanEpisodeId};
}
