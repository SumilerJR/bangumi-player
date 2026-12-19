import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart';

/// 首页只读取已绑定的 Bangumi 条目，避免通过媒体库控制器触发离线同步。
final localAnimeIndexProvider =
    StreamProvider.autoDispose<Map<int, List<LocalMediaFile>>>((ref) {
      final db = ref.watch(appDatabaseProvider);
      final query = db.select(db.localMediaFiles)
        ..where((file) => file.bgmSubjectId.isBiggerThanValue(0));

      return query.watch().map((files) {
        final groups = <int, List<LocalMediaFile>>{};
        for (final file in files) {
          (groups[file.bgmSubjectId!] ??= []).add(file);
        }
        return Map.unmodifiable({
          for (final entry in groups.entries)
            entry.key: List<LocalMediaFile>.unmodifiable(
              entry.value..sort(_compareEpisodes),
            ),
        });
      });
    });

int _compareEpisodes(LocalMediaFile a, LocalMediaFile b) {
  // 第 0 话和小数话数有效，未知或异常话数排在已知话数之后。
  double order(double? value) =>
      value != null && value.isFinite && value >= 0 ? value : double.infinity;

  final byEpisode = order(a.episodeSort).compareTo(order(b.episodeSort));
  if (byEpisode != 0) return byEpisode;
  final byName = a.fileName.compareTo(b.fileName);
  return byName != 0 ? byName : a.filePath.compareTo(b.filePath);
}
