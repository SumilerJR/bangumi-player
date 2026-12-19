import 'dart:async';

import 'package:drift/drift.dart';

import '../../../core/database/app_database.dart';
import '../domain/bangumi_models.dart';
import 'bangumi_collection_service.dart';

/// 本地全状态收藏持久化存储（基于 Drift `anime_subjects` 表）：
///
/// 将用户 Bangumi 账号下的全部五类收藏状态：
/// - `1` = 想看 (`wish`)
/// - `2` = 看过 (`collect`)
/// - `3` = 在看 (`doing`)
/// - `4` = 搁置 (`onHold`)
/// - `5` = 抛弃 (`dropped`)
/// 统一持久化至本地 SQLite，使冷启动、离线浏览、新番季度索引与本地媒体库均能即时读取完整状态，
/// 同时保留已有本地视频条目的 `dandanAnimeId` 映射不受覆盖。
class BangumiLocalStatusStore {
  BangumiLocalStatusStore(this._dbGetter);

  final AppDatabase? Function() _dbGetter;

  AppDatabase? get _resolvedDb {
    try {
      return _dbGetter();
    } catch (_) {
      return null;
    }
  }

  /// 响应式订阅本地 SQLite 中已缓存的全部番剧收藏状态（`bgmSubjectId -> collectionType`）。
  Stream<Map<int, int>> watchLocalStatuses() {
    final db = _resolvedDb;
    if (db == null) return Stream.value(const <int, int>{});

    try {
      final query = db.select(db.animeSubjects)
        ..where(
          (t) =>
              t.bgmSubjectId.isBiggerThanValue(0) &
              t.collectionType.isNotNull(),
        );
      return query
          .watch()
          .map((rows) {
            final map = <int, int>{};
            for (final row in rows) {
              final id = row.bgmSubjectId;
              final type = row.collectionType;
              if (id != null &&
                  id > 0 &&
                  type != null &&
                  type >= BangumiCollectionType.wish &&
                  type <= BangumiCollectionType.dropped) {
                map[id] = type;
              }
            }
            return Map<int, int>.unmodifiable(map);
          })
          .transform(
            StreamTransformer<Map<int, int>, Map<int, int>>.fromHandlers(
              handleData: (data, sink) => sink.add(data),
              handleError: (_, _, sink) => sink.add(const <int, int>{}),
            ),
          );
    } catch (_) {
      return Stream.value(const <int, int>{});
    }
  }

  /// 将五类收藏列表全量批量同步至本地 `anime_subjects`，并清理已不在账号收藏中的过期状态标记。
  Future<void> persistAllAccountCollections(
    Map<int, List<AnimeCollection>> collectionsByType,
  ) async {
    final db = _resolvedDb;
    if (db == null) return;

    try {
      final now = DateTime.now();
      final activeIds = <int>{};

      await db.transaction(() async {
        for (final entry in collectionsByType.entries) {
          final type = entry.key;
          if (type < BangumiCollectionType.wish ||
              type > BangumiCollectionType.dropped) {
            continue;
          }
          for (final item in entry.value) {
            if (item.subjectId <= 0) continue;
            activeIds.add(item.subjectId);
            final hdCover = BangumiCoverUrl.upgradeCachedToHd(item.coverUrl);
            final rawTitle =
                item.originalTitle.isNotEmpty ? item.originalTitle : item.title;
            final companion = AnimeSubjectsCompanion.insert(
              bgmSubjectId: Value(item.subjectId),
              title: rawTitle,
              titleCn: Value(item.title),
              coverUrl:
                  hdCover != null ? Value(hdCover) : const Value.absent(),
              totalEpisodes: item.total > 0
                  ? Value(item.total)
                  : const Value.absent(),
              collectionType: Value(type),
              updatedAt: Value(now),
            );
            await db.into(db.animeSubjects).insert(
                  companion,
                  onConflict: DoUpdate(
                    (_) => AnimeSubjectsCompanion(
                      title: Value(rawTitle),
                      titleCn: Value(item.title),
                      coverUrl: hdCover != null
                          ? Value(hdCover)
                          : const Value.absent(),
                      totalEpisodes: item.total > 0
                          ? Value(item.total)
                          : const Value.absent(),
                      collectionType: Value(type),
                      updatedAt: Value(now),
                    ),
                    target: [db.animeSubjects.bgmSubjectId],
                  ),
                );
          }
        }

        // 清理之前缓存过收藏状态、但如今已从账号五类收藏中移除的条目状态
        final existingMarked = await (db.select(db.animeSubjects)
              ..where(
                (t) =>
                    t.bgmSubjectId.isNotNull() & t.collectionType.isNotNull(),
              ))
            .get();
        final staleRowIds = <int>[
          for (final row in existingMarked)
            if (row.bgmSubjectId != null &&
                !activeIds.contains(row.bgmSubjectId))
              row.id,
        ];
        if (staleRowIds.isNotEmpty) {
          await (db.update(db.animeSubjects)
                ..where((t) => t.id.isIn(staleRowIds)))
              .write(
            AnimeSubjectsCompanion(
              collectionType: const Value(null),
              updatedAt: Value(now),
            ),
          );
        }
      });
    } catch (_) {
      // 无平台存储环境（如纯组件内存测试）下静默降级，不阻断内存态展示。
    }
  }

  /// 更新或写入单部番剧的本地收藏状态与高清封面（详情页读取或修改状态时调用）。
  Future<void> upsertSingleSubjectStatus({
    required int subjectId,
    required int? collectionType,
    String? title,
    String? titleCn,
    String? coverUrl,
    int? totalEpisodes,
  }) async {
    if (subjectId <= 0) return;
    final db = _resolvedDb;
    if (db == null) return;

    try {
      final now = DateTime.now();
      final hdCover = BangumiCoverUrl.upgradeCachedToHd(coverUrl);
      final existing = await (db.select(db.animeSubjects)
            ..where((t) => t.bgmSubjectId.equals(subjectId)))
          .getSingleOrNull();

      if (existing != null) {
        await (db.update(db.animeSubjects)
              ..where((t) => t.id.equals(existing.id)))
            .write(
          AnimeSubjectsCompanion(
            title: (title != null && title.trim().isNotEmpty)
                ? Value(title.trim())
                : const Value.absent(),
            titleCn: (titleCn != null && titleCn.trim().isNotEmpty)
                ? Value(titleCn.trim())
                : const Value.absent(),
            coverUrl: hdCover != null ? Value(hdCover) : const Value.absent(),
            totalEpisodes: (totalEpisodes != null && totalEpisodes > 0)
                ? Value(totalEpisodes)
                : const Value.absent(),
            collectionType: Value(collectionType),
            updatedAt: Value(now),
          ),
        );
      } else if (collectionType != null) {
        final safeTitle = (title != null && title.trim().isNotEmpty)
            ? title.trim()
            : ((titleCn != null && titleCn.trim().isNotEmpty)
                ? titleCn.trim()
                : 'Bangumi #$subjectId');
        await db.into(db.animeSubjects).insert(
              AnimeSubjectsCompanion.insert(
                bgmSubjectId: Value(subjectId),
                title: safeTitle,
                titleCn: (titleCn != null && titleCn.trim().isNotEmpty)
                    ? Value(titleCn.trim())
                    : const Value.absent(),
                coverUrl:
                    hdCover != null ? Value(hdCover) : const Value.absent(),
                totalEpisodes: (totalEpisodes != null && totalEpisodes > 0)
                    ? Value(totalEpisodes)
                    : const Value.absent(),
                collectionType: Value(collectionType),
                updatedAt: Value(now),
              ),
            );
      }
    } catch (_) {}
  }

  /// 切换或退出 Bangumi 账号时清空本地缓存的账号收藏状态标记，保留媒体库文件关联本身。
  Future<void> clearAllCollectionStatuses() async {
    final db = _resolvedDb;
    if (db == null) return;
    try {
      await (db.update(db.animeSubjects)
            ..where((t) => t.collectionType.isNotNull()))
          .write(
        AnimeSubjectsCompanion(
          collectionType: const Value(null),
          updatedAt: Value(DateTime.now()),
        ),
      );
    } catch (_) {}
  }
}
