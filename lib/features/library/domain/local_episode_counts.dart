import '../../../core/database/app_database.dart';
import 'episode_match.dart';

/// 本地已关联剧集的分类计数与展示格式化工具：
/// 区分正片（`type == 0`）、SP（`type == 1`）与其它章节（OP/ED/预告等 `type > 1`），
/// 避免把 11 集正片 + 3 集 SP 笼统显示为「本地 14 集」而与「共 11 话」产生视觉冲突。
class LocalEpisodeCounts {
  const LocalEpisodeCounts({
    required this.mainCount,
    required this.spCount,
    required this.otherCount,
  });

  final int mainCount;
  final int spCount;
  final int otherCount;

  int get totalCount => mainCount + spCount + otherCount;
  int get extraCount => spCount + otherCount;
  bool get isEmpty => totalCount == 0;
  bool get isNotEmpty => totalCount > 0;

  /// 推断本地已关联文件的 Bangumi 章节类型：`0` = 本篇，`1` = SP，`2+` = OP/ED/其它。
  /// 优先采用数据库显式保存的 `episodeType`；对旧库未回填的存量记录，按文件名/目录特征兜底推断。
  static int effectiveEpisodeType(LocalMediaFile file) {
    final recorded = file.episodeType;
    if (recorded != null) return recorded;
    if (VideoGroup.spNumberOf(file.fileName) != null ||
        VideoGroup.isExtraMediaPath(file.filePath)) {
      return 1;
    }
    return 0;
  }

  /// 统一本地剧集排序：正片（`type == 0`）优先于 SP（`type == 1`）及其它章节，
  /// 同类内部按 `episodeSort` 升序排列（避免第 1 话与 SP 01 交错导致连播跳错集）。
  static int compareEpisodes(LocalMediaFile a, LocalMediaFile b) {
    final ta = effectiveEpisodeType(a);
    final tb = effectiveEpisodeType(b);
    if (ta != tb) return ta.compareTo(tb);

    double order(double? value) =>
        value != null && value.isFinite && value >= 0 ? value : double.infinity;

    final bySort = order(a.episodeSort).compareTo(order(b.episodeSort));
    if (bySort != 0) return bySort;
    final byName = a.fileName.compareTo(b.fileName);
    return byName != 0 ? byName : a.filePath.compareTo(b.filePath);
  }

  /// 格式化单个本地文件的短集号标签（如 `第 01 话` / `SP 01` / `特典 1`）。
  static String? formatShortEpisodeLabel(
    LocalMediaFile file, {
    bool padMain = false,
    bool padSp = false,
  }) {
    final sort = file.episodeSort;
    if (sort == null || !sort.isFinite || sort <= 0) return null;
    final isInt = sort == sort.truncateToDouble();
    final type = effectiveEpisodeType(file);
    if (type == 1) {
      final numStr = isInt
          ? (padSp ? sort.toInt().toString().padLeft(2, '0') : '${sort.toInt()}')
          : '$sort';
      return 'SP $numStr';
    }
    if (type > 1) {
      final numStr = isInt ? '${sort.toInt()}' : '$sort';
      return '特典 $numStr';
    }
    final numStr = isInt
        ? (padMain ? sort.toInt().toString().padLeft(2, '0') : '${sort.toInt()}')
        : '$sort';
    return '第 $numStr 话';
  }

  factory LocalEpisodeCounts.fromFiles(Iterable<LocalMediaFile> files) {
    var main = 0;
    var sp = 0;
    var other = 0;
    for (final file in files) {
      final type = effectiveEpisodeType(file);
      if (type == 0) {
        main++;
      } else if (type == 1) {
        sp++;
      } else {
        other++;
      }
    }
    return LocalEpisodeCounts(
      mainCount: main,
      spCount: sp,
      otherCount: other,
    );
  }

  /// 不带前缀的组成文案：
  /// - 仅正片：`11 集`
  /// - 正片 + SP：`11 集 + 3 SP`
  /// - 正片 + 其它特典：`11 集 + 2 特典`
  /// - 仅 SP：`3 SP`
  String formatBreakdown() {
    final parts = <String>[
      if (mainCount > 0) '$mainCount 集',
      if (spCount > 0) '$spCount SP',
      if (otherCount > 0) '$otherCount 特典',
    ];
    if (parts.isEmpty) return '0 集';
    return parts.join(' + ');
  }

  /// 海报卡片角标文案（如 `本地 11 集`、`本地 11 集 + 3 SP`、`本地 3 SP`）。
  String formatBadgeLabel() => '本地 ${formatBreakdown()}';
}
