import 'package:material_ui/material_ui.dart';

import '../../../app/bangumi_theme.dart';
import '../../../core/database/app_database.dart';
import '../../bangumi/data/bangumi_collection_service.dart';
import '../../bangumi/domain/bangumi_models.dart';
import '../../bangumi/presentation/subject_detail_page.dart';
import '../domain/anime_season.dart';

/// 新番放送与季度索引通用海报卡片：
/// 展示高清封面、评分、排名/载体类型、本地已关联集数与完整五态收藏徽标（在看/想看/看过/搁置/抛弃），
/// 点击进入完整番剧详情页。
class SeasonalAnimeCard extends StatelessWidget {
  const SeasonalAnimeCard({
    super.key,
    required this.item,
    this.localFiles,
    this.collectionType,
  });

  final SeasonalAnimeItem item;
  final List<LocalMediaFile>? localFiles;

  /// 用户对该番剧的收藏状态：`1`=想看, `2`=看过, `3`=在看, `4`=搁置, `5`=抛弃。
  final int? collectionType;

  static String _formatWatchers(int count) {
    if (count >= 10000) {
      return '${(count / 10000).toStringAsFixed(1)}w 在看';
    }
    if (count >= 1000) {
      return '${(count / 1000).toStringAsFixed(1)}k 在看';
    }
    return '$count 在看';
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
      coverUrl: BangumiCoverUrl.upgradeCachedToHd(item.coverUrl),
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
    final linkedCount = localFiles?.length ?? 0;
    final hasLocal = linkedCount > 0;
    final statusBadge = BangumiTheme.collectionBadgeOf(collectionType);
    final hdCoverUrl = BangumiCoverUrl.upgradeCachedToHd(item.coverUrl);

    final topBadge = (item.rank != null && item.rank! <= 3000)
        ? '#${item.rank}'
        : (item.platform != null && item.platform!.isNotEmpty
            ? item.platform!
            : null);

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
                    if (topBadge != null)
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
                              topBadge,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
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
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    if (hasLocal ||
                        statusBadge != null ||
                        item.doingCount > 0)
                      Positioned(
                        left: 8,
                        right: 8,
                        bottom: 8,
                        child: _BottomStatusRow(
                          hasLocal: hasLocal,
                          localCount: linkedCount,
                          statusBadge: statusBadge,
                          watchersText: item.doingCount > 0
                              ? _formatWatchers(item.doingCount)
                              : null,
                        ),
                      ),
                  ],
                ),
              ),
              SizedBox(
                height: 82,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(10, 9, 10, 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text(
                          item.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w600,
                            height: 1.34,
                          ),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _buildSubtitle(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: colors.onSurfaceVariant,
                          fontSize: 11.5,
                        ),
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

class _BottomStatusRow extends StatelessWidget {
  const _BottomStatusRow({
    required this.hasLocal,
    required this.localCount,
    required this.statusBadge,
    required this.watchersText,
  });

  final bool hasLocal;
  final int localCount;
  final (Color, IconData, String)? statusBadge;
  final String? watchersText;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 5,
      runSpacing: 4,
      children: [
        if (hasLocal)
          _StatusCapsule(
            bg: BangumiTheme.primaryPink,
            icon: Icons.play_circle_fill_rounded,
            text: '本地 $localCount 集',
          ),
        if (statusBadge != null)
          _StatusCapsule(
            bg: statusBadge!.$1,
            icon: statusBadge!.$2,
            text: statusBadge!.$3,
          ),
        if (!hasLocal && statusBadge == null && watchersText != null)
          _StatusCapsule(
            bg: const Color(0xBF251B1E),
            icon: Icons.local_fire_department_rounded,
            text: watchersText!,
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
    final url = coverUrl;
    return ClipRRect(
      borderRadius: const BorderRadius.vertical(top: Radius.circular(15)),
      child: url == null
          ? fallback
          : Image.network(
              url,
              fit: BoxFit.cover,
              excludeFromSemantics: true,
              frameBuilder: (_, child, frame, _) =>
                  frame == null ? fallback : child,
              errorBuilder: (_, _, _) => fallback,
            ),
    );
  }
}
