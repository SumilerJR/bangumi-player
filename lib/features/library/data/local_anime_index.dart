import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart';
import '../domain/local_episode_counts.dart';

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
              entry.value..sort(LocalEpisodeCounts.compareEpisodes),
            ),
        });
      });
    });
