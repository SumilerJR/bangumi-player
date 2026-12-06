import 'package:drift/drift.dart';

class SyncQueue extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get mediaFileId => integer()();
  IntColumn get bgmSubjectId => integer()();
  IntColumn get bgmEpisodeId => integer()();

  /// Bangumi episode collection type (2 = watched).
  IntColumn get targetType => integer().withDefault(const Constant(2))();
  IntColumn get retryCount => integer().withDefault(const Constant(0))();

  /// 'pending' | 'failed' | 'done'
  TextColumn get status => text().withDefault(const Constant('pending'))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
}
