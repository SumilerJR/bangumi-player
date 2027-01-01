import 'package:material_ui/material_ui.dart';

import '../../../app/bangumi_theme.dart';
import '../../../core/database/app_database.dart';
import '../../../core/network/bangumi_image_cache.dart';
import '../../bangumi/data/bangumi_collection_service.dart';
import '../../bangumi/domain/bangumi_models.dart';
import '../../bangumi/presentation/subject_detail_page.dart';
import '../../library/domain/local_episode_counts.dart';
import '../domain/anime_season.dart';

/// 新番放送与季度索引通用海报卡片：
/// 展示高清封面、左上角站内排名（不设名次上限）、右上角大众评分、封面底部个人状态
/// （本地已关联集数与五态收藏徽标），以及紧凑双行信息区（单行标题 + 完整首播年份/话数 + 右下角在看人数）。
/// 点击进入完整番剧详情页。
class SeasonalAnimeCard extends StatelessWidget {
  const SeasonalAnimeCard({
    super.key,
    required this.item,
    this.localFiles,
    this.collectionType,
  });

  /// 卡片底部文字区固定高度（单行标题 + 单行元信息与在看人数）。
  static const double footerHeight = 62;

  final SeasonalAnimeItem item;
  final List<LocalMediaFile>? localFiles;

  /// 用户对该番剧的收藏状态：`1`=想看, `2`=看过, `3`=在看, `4`=搁置, `5`=抛弃。
  final int? collectionType;

  /// 格式化右下角紧凑在看人数（控制宽度，支持 k / w 缩写）。
  static String formatCompactWatchers(int count) {
    if (count >= 100000) {
      return '${(count / 10000).toStringAsFixed(0)}w';
    }
    if (count >= 10000) {
      return '${(count / 10000).toStringAsFixed(1)}w';
    }
    if (count >= 1000) {
      return '${(count / 1000).toStringAsFixed(1)}k';
    }
    return '$count';
  }

  String _buildSubtitle() {
    final parts = <String>[];
    if (item.airDate != null && item.airDate!.isNotEmpty) {
      parts.add(item.airDate!);
    }
    if (item.totalEpisodes > 0) {
      parts.add('${item.totalEpisodes}话');
    }
    if (parts.length < 2 && item.tags.isNotEmpty) {
      parts.add(item.tags.take(2 - parts.length).join('·'));
    }
    if (parts.isEmpty) {
      return item.originalTitle.isNotEmpty ? item.originalTitle : 'Bangumi 番组';
    }
    return parts.join(' · ');
  }

  AnimeCollection _toPreviewCollection() {
    final watched =
        collectionType == BangumiCollectionType.collect ? item.totalEpisodes : 0;
    return AnimeCollection(
      subjectId: item.subjectId,
      title: item.title,
      originalTitle: item.originalTitle,
      coverUrl: BangumiCoverUrl.upgradeToMedium(item.coverUrl),
      summary: item.summary,
      watched: watched,
      total: item.totalEpisodes,
      score: item.score,
      date: item.airDate,
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final localCounts = localFiles != null && localFiles!.isNotEmpty
        ? LocalEpisodeCounts.fromFiles(localFiles!)
        : null;
    final hasLocal = localCounts != null;
    final statusBadge = BangumiTheme.collectionBadgeOf(collectionType);
    final hdCoverUrl = BangumiCoverUrl.upgradeToMedium(item.coverUrl);

    final rankBadge =
        item.rank != null && item.rank! > 0 ? '#${item.rank}' : null;

    return Material(
      color: BangumiTheme.cardBg,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: hasLocal || statusBadge != null
              ? BangumiTheme.sakuraBorder
              : BangumiTheme.divider,
        ),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    _SeasonCover(coverUrl: hdCoverUrl),
                    if (rankBadge != null)
                      Positioned(
                        left: 8,
                        top: 8,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: const Color(0xC824181B),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 3,
                            ),
                            child: Text(
                              rankBadge,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                fontFeatures: [FontFeature.tabularFigures()],
                              ),
                            ),
                          ),
                        ),
                      ),
                    if (item.score != null && item.score! > 0)
                      Positioned(
                        right: 8,
                        top: 8,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: const Color(0xCC24181B),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 3,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.star_rounded,
                                  size: 13,
                                  color: Color(0xFFFFC857),
                                ),
                                const SizedBox(width: 2),
                                Text(
                                  item.score!.toStringAsFixed(1),
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                    fontFeatures: [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    if (hasLocal || statusBadge != null)
                      Positioned(
                        left: 8,
                        right: 8,
                        bottom: 8,
                        child: _BottomStatusRow(
                          localLabel: localCounts?.formatBadgeLabel(),
                          statusBadge: statusBadge,
                        ),
                      ),
                  ],
                ),
              ),
              SizedBox(
                height: footerHeight,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(10, 9, 10, 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        item.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          height: 1.3,
                        ),
                      ),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              _buildSubtitle(),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: colors.onSurfaceVariant,
                                fontSize: 11.5,
                                height: 1.25,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ),
                          if (item.doingCount > 0) ...[
                            const SizedBox(width: 6),
                            _CompactWatchersLabel(
                              text: formatCompactWatchers(item.doingCount),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          Material(
            type: MaterialType.transparency,
            child: InkWell(
              onTap: () => Navigator.of(context, rootNavigator: false).push(
                MaterialPageRoute<void>(
                  builder: (_) => SubjectDetailPage(
                    subjectId: item.subjectId,
                    initialItem: _toPreviewCollection(),
                    initialCollectionType: collectionType,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CompactWatchersLabel extends StatelessWidget {
  const _CompactWatchersLabel({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Icon(
          Icons.local_fire_department_rounded,
          size: 12.5,
          color: BangumiTheme.primaryPink,
        ),
        const SizedBox(width: 2),
        Text(
          text,
          maxLines: 1,
          softWrap: false,
          style: const TextStyle(
            color: Color(0xFFB45B67),
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            height: 1.25,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}

class _BottomStatusRow extends StatelessWidget {
  const _BottomStatusRow({
    required this.localLabel,
    required this.statusBadge,
  });

  final String? localLabel;
  final (Color, IconData, String)? statusBadge;

  @override
  Widget build(BuildContext context) {
    final hasLocal = localLabel != null;
    return Wrap(
      spacing: 5,
      runSpacing: 4,
      children: [
        if (hasLocal)
          _StatusCapsule(
            bg: BangumiTheme.primaryPink,
            icon: Icons.play_circle_fill_rounded,
            text: localLabel!,
          ),
        if (statusBadge != null)
          _StatusCapsule(
            bg: statusBadge!.$1,
            icon: statusBadge!.$2,
            text: statusBadge!.$3,
          ),
      ],
    );
  }
}

class _StatusCapsule extends StatelessWidget {
  const _StatusCapsule({
    required this.bg,
    required this.icon,
    required this.text,
  });

  final Color bg;
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 12.5, color: Colors.white),
            const SizedBox(width: 3.5),
            Text(
              text,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SeasonCover extends StatelessWidget {
  const _SeasonCover({required this.coverUrl});

  final String? coverUrl;

  @override
  Widget build(BuildContext context) {
    const fallback = ColoredBox(
      color: BangumiTheme.posterFallbackBg,
      child: Center(
        child: Icon(
          Icons.movie_outlined,
          color: BangumiTheme.posterFallbackIcon,
          size: 40,
        ),
      ),
    );
    return ClipRRect(
      borderRadius: const BorderRadius.vertical(top: Radius.circular(15)),
      child: BangumiCachedImage(
        url: coverUrl,
        fallback: fallback,
      ),
    );
  }
}
