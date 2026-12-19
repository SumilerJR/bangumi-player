import 'package:material_ui/material_ui.dart';

import '../../../app/bangumi_theme.dart';
import '../../../core/database/app_database.dart';
import '../data/bangumi_collection_service.dart';
import '../domain/bangumi_models.dart';
import 'subject_detail_page.dart';

String _progress(AnimeCollection item) => item.total > 0
    ? '已看 ${item.watched} / ${item.total} 话'
    : '已看 ${item.watched} 话';

class CollectionPoster extends StatelessWidget {
  const CollectionPoster({
    super.key,
    required this.item,
    required this.files,
    required this.localError,
    this.collectionType,
  });
  final AnimeCollection item;
  final List<LocalMediaFile>? files;
  final bool localError;
  final int? collectionType;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final linked = files?.isNotEmpty == true;
    final label = localError
        ? '读取失败'
        : files == null
        ? '查询中'
        : linked
        ? '本地 ${files!.length} 集'
        : '未关联';
    return Material(
      color: BangumiTheme.cardBg,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: linked ? BangumiTheme.sakuraBorder : BangumiTheme.divider,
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
                    _Cover(item: item),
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
                    Positioned(
                      left: 9,
                      bottom: 9,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: linked
                              ? BangumiTheme.primaryPink
                              : const Color(0xBF251B1E),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 4,
                          ),
                          child: Row(
                            children: [
                              Icon(
                                linked
                                    ? Icons.play_circle_fill_rounded
                                    : Icons.link_off_rounded,
                                size: 14,
                                color: Colors.white,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                label,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(
                height: 84,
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
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            height: 1.35,
                          ),
                        ),
                      ),
                      Text(
                        _progress(item),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: colors.onSurfaceVariant,
                          fontSize: 12,
                        ),
                      ),
                      const SizedBox(height: 5),
                      if (item.total > 0)
                        LinearProgressIndicator(
                          value: (item.watched / item.total).clamp(0, 1),
                          minHeight: 3,
                          borderRadius: BorderRadius.circular(3),
                          backgroundColor: BangumiTheme.sakuraSoft,
                          color: BangumiTheme.brandPink,
                        )
                      else
                        const SizedBox(height: 3),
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
                    initialItem: item,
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

class _Cover extends StatelessWidget {
  const _Cover({required this.item});
  final AnimeCollection item;

  @override
  Widget build(BuildContext context) {
    const fallback = ColoredBox(
      color: BangumiTheme.posterFallbackBg,
      child: Center(
        child: Icon(
          Icons.movie_outlined,
          color: BangumiTheme.posterFallbackIcon,
          size: 42,
        ),
      ),
    );
    final url = BangumiCoverUrl.upgradeCachedToHd(item.coverUrl);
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
