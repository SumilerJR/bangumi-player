import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../../app/bangumi_theme.dart';
import '../../../core/database/app_database.dart';
import '../../../core/utils/external_url_launcher.dart';
import '../../library/domain/local_episode_counts.dart';
import '../../library/presentation/local_episode_tile.dart';
import '../domain/bangumi_subject_detail.dart';

/// 详情页「章节进度」展示形态：
/// - `grid`：经典 Bangumi 紧凑点格子视图（附带本地观看进度底条）
/// - `list`：融合本地文件详单视图（整行背景进度填充、完整文件名、就地点格子与文件管理）
enum SubjectEpisodeViewMode { grid, list }

enum _EpisodeListFilter { all, unwatched, inProgress, localOnly }

/// 从已关联的本地文件与 Bangumi 章节中挑出最合适的「一键续播 / 下一集」目标。
({LocalMediaFile file, BangumiDetailedEpisode? episode})? pickSmartResumeTarget({
  required List<BangumiDetailedEpisode> mainEpisodes,
  required List<BangumiDetailedEpisode> extraEpisodes,
  required List<LocalMediaFile> localFiles,
  required LocalMediaFile? Function(BangumiDetailedEpisode ep) matchFile,
}) {
  if (localFiles.isEmpty) return null;

  final allEpisodes = <BangumiDetailedEpisode>[
    ...mainEpisodes,
    ...extraEpisodes,
  ];
  final fileToEpisode = <int, BangumiDetailedEpisode>{};
  for (final ep in allEpisodes) {
    final f = matchFile(ep);
    if (f != null) {
      fileToEpisode.putIfAbsent(f.id, () => ep);
    }
  }

  // 1. 优先选择最近播放过且仍在进行中（>3s 且 <90%）的文件
  LocalMediaFile? bestInProgress;
  for (final f in localFiles) {
    final prog = LocalMediaProgress.of(f);
    if (!prog.isInProgress) continue;
    if (bestInProgress == null) {
      bestInProgress = f;
      continue;
    }
    final a = f.lastPlayedAt;
    final b = bestInProgress.lastPlayedAt;
    if (a != null && (b == null || a.isAfter(b))) {
      bestInProgress = f;
    }
  }
  if (bestInProgress != null) {
    return (file: bestInProgress, episode: fileToEpisode[bestInProgress.id]);
  }

  // 2. 其次选择本篇中第一个「尚未看完且未在 Bangumi 点亮」的本地文件
  for (final ep in mainEpisodes) {
    final f = matchFile(ep);
    if (f == null) continue;
    final prog = LocalMediaProgress.of(f);
    if (!prog.isCompleted && ep.userStatus != BangumiEpisodeStatus.watched) {
      return (file: f, episode: ep);
    }
  }

  // 3. 兜底：最近播放过的文件或第一集本地文件
  LocalMediaFile fallback = localFiles.first;
  for (final f in localFiles) {
    if (f.lastPlayedAt != null &&
        (fallback.lastPlayedAt == null ||
            f.lastPlayedAt!.isAfter(fallback.lastPlayedAt!))) {
      fallback = f;
    }
  }
  return (file: fallback, episode: fileToEpisode[fallback.id]);
}

/// 顶部续播与本地目录摘要条（在格子视图与详单视图中均展示）。
class SubjectLocalResumeBar extends StatelessWidget {
  const SubjectLocalResumeBar({
    super.key,
    required this.mainEpisodes,
    required this.extraEpisodes,
    required this.localFiles,
    required this.matchFile,
    required this.onPlayFile,
    required this.onGoLibrary,
    required this.onBindFolder,
  });

  final List<BangumiDetailedEpisode> mainEpisodes;
  final List<BangumiDetailedEpisode> extraEpisodes;
  final List<LocalMediaFile> localFiles;
  final LocalMediaFile? Function(BangumiDetailedEpisode ep) matchFile;
  final ValueChanged<LocalMediaFile> onPlayFile;
  final VoidCallback onGoLibrary;
  final VoidCallback onBindFolder;

  @override
  Widget build(BuildContext context) {
    if (localFiles.isEmpty) {
      return DecoratedBox(
        decoration: BoxDecoration(
          color: const Color(0xFFFAF5F6),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: BangumiTheme.divider),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Wrap(
            spacing: 10,
            runSpacing: 8,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                '本地暂未关联该番剧的视频文件',
                style: TextStyle(
                  fontSize: 12.5,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
              Wrap(
                spacing: 8,
                children: [
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                    ),
                    onPressed: onGoLibrary,
                    icon: const Icon(Icons.folder_open_rounded, size: 16),
                    label: const Text('去本地媒体库'),
                  ),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                    ),
                    onPressed: onBindFolder,
                    icon: const Icon(
                      Icons.create_new_folder_outlined,
                      size: 16,
                    ),
                    label: const Text('关联本地目录'),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    }

    final target = pickSmartResumeTarget(
      mainEpisodes: mainEpisodes,
      extraEpisodes: extraEpisodes,
      localFiles: localFiles,
      matchFile: matchFile,
    )!;
    final targetProg = LocalMediaProgress.of(target.file);
    final dirs = localFiles
        .map((f) => p.normalize(p.dirname(f.filePath)))
        .toSet()
        .toList();
    final primaryDir = dirs.first;

    String formatSortNumber(double s) =>
        s == s.truncateToDouble() ? '${s.toInt()}' : '$s';

    final String epShort;
    if (target.episode != null) {
      final numText = formatSortNumber(target.episode!.sort);
      epShort = target.episode!.type == 0 ? '第 $numText 话' : 'SP $numText';
    } else if (target.file.episodeSort != null &&
        target.file.episodeSort!.isFinite &&
        target.file.episodeSort! > 0) {
      epShort = '第 ${formatSortNumber(target.file.episodeSort!)} 话';
    } else {
      epShort = target.file.fileName;
    }

    final String ctaLabel;
    if (targetProg.isInProgress && targetProg.percent != null) {
      ctaLabel =
          '$epShort · 继续播放 ${formatPlaybackDuration(targetProg.lastPositionMs)} (${targetProg.percent}%)';
    } else if (targetProg.hasStarted) {
      ctaLabel =
          '$epShort · 继续播放 ${formatPlaybackDuration(targetProg.lastPositionMs)}';
    } else {
      ctaLabel = '播放 $epShort';
    }

    final completedCount =
        localFiles.where((f) => LocalMediaProgress.of(f).isCompleted).length;
    final inProgressCount =
        localFiles.where((f) => LocalMediaProgress.of(f).isInProgress).length;

    final statusSummary = <String>[
      '本地已关联 ${LocalEpisodeCounts.fromFiles(localFiles).formatBreakdown()}',
      if (completedCount > 0) '本地看完 $completedCount 集',
      if (inProgressCount > 0) '$inProgressCount 集观看中',
    ].join(' · ');

    return DecoratedBox(
      decoration: BoxDecoration(
        color: const Color(0xFFFAF3F5),
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: BangumiTheme.sakuraBorder),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 11, 14, 11),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final infoRow = Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: BangumiTheme.sakuraContainer,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Padding(
                    padding: EdgeInsets.all(8),
                    child: Icon(
                      Icons.video_library_rounded,
                      size: 19,
                      color: BangumiTheme.primaryPink,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        statusSummary,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: BangumiTheme.onSakuraDark,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Tooltip(
                        message: dirs.join('\n'),
                        child: InkWell(
                          onTap: () => ExternalUrlLauncher.openLocalDirectory(
                            primaryDir,
                          ),
                          borderRadius: BorderRadius.circular(4),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.folder_outlined,
                                size: 13.5,
                                color: Color(0xFF8A7579),
                              ),
                              const SizedBox(width: 4),
                              Flexible(
                                child: Text(
                                  dirs.length == 1
                                      ? primaryDir
                                      : '$primaryDir 等 ${dirs.length} 个目录',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    color: Color(0xFF7B676B),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            );

            final actions = Wrap(
              spacing: 6,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Tooltip(
                  message: '在文件管理器中打开目录',
                  child: IconButton(
                    visualDensity: VisualDensity.compact,
                    onPressed: () =>
                        ExternalUrlLauncher.openLocalDirectory(primaryDir),
                    icon: const Icon(Icons.folder_open_rounded, size: 18),
                  ),
                ),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                  ),
                  onPressed: onBindFolder,
                  icon: const Icon(Icons.create_new_folder_outlined, size: 15),
                  label: const Text('关联目录', style: TextStyle(fontSize: 12)),
                ),
                FilledButton.icon(
                  key: const ValueKey('subject_smart_resume_button'),
                  style: FilledButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 13,
                      vertical: 7,
                    ),
                  ),
                  onPressed: () => onPlayFile(target.file),
                  icon: const Icon(Icons.play_arrow_rounded, size: 18),
                  label: Text(ctaLabel, style: const TextStyle(fontSize: 12.5)),
                ),
              ],
            );

            if (constraints.maxWidth < 680) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  infoRow,
                  const SizedBox(height: 10),
                  Align(alignment: Alignment.centerRight, child: actions),
                ],
              );
            }

            return Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(child: infoRow),
                const SizedBox(width: 12),
                actions,
              ],
            );
          },
        ),
      ),
    );
  }
}

/// 融合「Bangumi 章节进度」与「本地视频文件 + 整行背景观看进度条」的宽屏详单视图。
class SubjectEpisodeListView extends StatefulWidget {
  const SubjectEpisodeListView({
    super.key,
    required this.mainEpisodes,
    required this.extraEpisodes,
    required this.localFiles,
    required this.canSyncBangumi,
    required this.matchFile,
    required this.onPlayFile,
    required this.onRestartFile,
    required this.onToggleWatched,
    required this.onOpenEpisodeDialog,
    required this.onBindFileToEpisode,
    required this.onRebindSingleFile,
    required this.onUnbindLocalFile,
  });

  final List<BangumiDetailedEpisode> mainEpisodes;
  final List<BangumiDetailedEpisode> extraEpisodes;
  final List<LocalMediaFile> localFiles;
  final bool canSyncBangumi;
  final LocalMediaFile? Function(BangumiDetailedEpisode ep) matchFile;
  final ValueChanged<LocalMediaFile> onPlayFile;
  final ValueChanged<LocalMediaFile> onRestartFile;
  final ValueChanged<BangumiDetailedEpisode> onToggleWatched;
  final void Function(BangumiDetailedEpisode ep, LocalMediaFile? file)
      onOpenEpisodeDialog;
  final void Function(BangumiDetailedEpisode ep, LocalMediaFile? currentFile)
      onBindFileToEpisode;
  final ValueChanged<LocalMediaFile> onRebindSingleFile;
  final ValueChanged<LocalMediaFile> onUnbindLocalFile;

  @override
  State<SubjectEpisodeListView> createState() => _SubjectEpisodeListViewState();
}

class _SubjectEpisodeListViewState extends State<SubjectEpisodeListView> {
  _EpisodeListFilter _filter = _EpisodeListFilter.all;

  bool _passesFilter(
    BangumiDetailedEpisode ep,
    LocalMediaFile? localFile,
  ) {
    final prog = localFile == null ? null : LocalMediaProgress.of(localFile);
    return switch (_filter) {
      _EpisodeListFilter.all => true,
      _EpisodeListFilter.unwatched =>
        ep.userStatus != BangumiEpisodeStatus.watched &&
            !(prog?.isCompleted ?? false),
      _EpisodeListFilter.inProgress => prog?.isInProgress ?? false,
      _EpisodeListFilter.localOnly => localFile != null,
    };
  }

  @override
  Widget build(BuildContext context) {
    final allEpisodes = <BangumiDetailedEpisode>[
      ...widget.mainEpisodes,
      ...widget.extraEpisodes,
    ];

    final matchedFileIds = <int>{};
    var unwatchedCount = 0;
    var inProgressCount = 0;
    var localBoundCount = 0;

    for (final ep in allEpisodes) {
      final f = widget.matchFile(ep);
      final prog = f == null ? null : LocalMediaProgress.of(f);
      if (f != null) {
        matchedFileIds.add(f.id);
        localBoundCount += 1;
        if (prog!.isInProgress) inProgressCount += 1;
      }
      if (ep.userStatus != BangumiEpisodeStatus.watched &&
          !(prog?.isCompleted ?? false)) {
        unwatchedCount += 1;
      }
    }

    final orphanLocalFiles = widget.localFiles
        .where((f) => !matchedFileIds.contains(f.id))
        .toList();

    final visibleMain = widget.mainEpisodes
        .where((ep) => _passesFilter(ep, widget.matchFile(ep)))
        .toList();
    final visibleExtra = widget.extraEpisodes
        .where((ep) => _passesFilter(ep, widget.matchFile(ep)))
        .toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 快捷筛选栏
        if (allEpisodes.isNotEmpty) ...[
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              _FilterChipItem(
                label: '全部 (${allEpisodes.length})',
                selected: _filter == _EpisodeListFilter.all,
                onTap: () => setState(() => _filter = _EpisodeListFilter.all),
              ),
              _FilterChipItem(
                label: '未看 ($unwatchedCount)',
                selected: _filter == _EpisodeListFilter.unwatched,
                onTap: () =>
                    setState(() => _filter = _EpisodeListFilter.unwatched),
              ),
              if (inProgressCount > 0)
                _FilterChipItem(
                  label: '观看中 ($inProgressCount)',
                  selected: _filter == _EpisodeListFilter.inProgress,
                  onTap: () =>
                      setState(() => _filter = _EpisodeListFilter.inProgress),
                ),
              if (localBoundCount > 0)
                _FilterChipItem(
                  label: '有本地片源 ($localBoundCount)',
                  selected: _filter == _EpisodeListFilter.localOnly,
                  onTap: () =>
                      setState(() => _filter = _EpisodeListFilter.localOnly),
                ),
            ],
          ),
          const SizedBox(height: 12),
        ],

        if (visibleMain.isEmpty &&
            visibleExtra.isEmpty &&
            orphanLocalFiles.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 20),
            child: Center(
              child: TextButton(
                onPressed: () =>
                    setState(() => _filter = _EpisodeListFilter.all),
                child: const Text('当前筛选条件下暂无剧集，点击查看全部'),
              ),
            ),
          )
        else ...[
          if (visibleMain.isNotEmpty)
            _EpisodeGroupFrame(
              children: [
                for (var i = 0; i < visibleMain.length; i++) ...[
                  if (i > 0) const Divider(height: 1),
                  _EpisodeDetailRow(
                    episode: visibleMain[i],
                    localFile: widget.matchFile(visibleMain[i]),
                    canSyncBangumi: widget.canSyncBangumi,
                    onPlayFile: widget.onPlayFile,
                    onRestartFile: widget.onRestartFile,
                    onToggleWatched: widget.onToggleWatched,
                    onOpenEpisodeDialog: widget.onOpenEpisodeDialog,
                    onBindFileToEpisode: widget.onBindFileToEpisode,
                    onRebindSingleFile: widget.onRebindSingleFile,
                    onUnbindLocalFile: widget.onUnbindLocalFile,
                  ),
                ],
              ],
            ),

          if (visibleExtra.isNotEmpty) ...[
            const SizedBox(height: 16),
            Text(
              'SP / 特典与其它章节（${visibleExtra.length}）',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 8),
            _EpisodeGroupFrame(
              children: [
                for (var i = 0; i < visibleExtra.length; i++) ...[
                  if (i > 0) const Divider(height: 1),
                  _EpisodeDetailRow(
                    episode: visibleExtra[i],
                    localFile: widget.matchFile(visibleExtra[i]),
                    canSyncBangumi: widget.canSyncBangumi,
                    onPlayFile: widget.onPlayFile,
                    onRestartFile: widget.onRestartFile,
                    onToggleWatched: widget.onToggleWatched,
                    onOpenEpisodeDialog: widget.onOpenEpisodeDialog,
                    onBindFileToEpisode: widget.onBindFileToEpisode,
                    onRebindSingleFile: widget.onRebindSingleFile,
                    onUnbindLocalFile: widget.onUnbindLocalFile,
                  ),
                ],
              ],
            ),
          ],

          if (orphanLocalFiles.isNotEmpty &&
              _filter != _EpisodeListFilter.unwatched) ...[
            const SizedBox(height: 16),
            Text(
              '其他本地关联文件（${orphanLocalFiles.length}）',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 8),
            _EpisodeGroupFrame(
              children: [
                for (var i = 0; i < orphanLocalFiles.length; i++) ...[
                  if (i > 0) const Divider(height: 1),
                  LocalEpisodeTile(
                    file: orphanLocalFiles[i],
                    onTap: () => widget.onPlayFile(orphanLocalFiles[i]),
                    trailing: IconButton(
                      tooltip: '修改或解除剧集关联',
                      icon: const Icon(Icons.edit_outlined, size: 18),
                      onPressed: () =>
                          widget.onRebindSingleFile(orphanLocalFiles[i]),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ],
      ],
    );
  }
}

class _FilterChipItem extends StatelessWidget {
  const _FilterChipItem({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      showCheckmark: false,
      visualDensity: VisualDensity.compact,
      labelStyle: TextStyle(
        fontSize: 12,
        fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
        color: selected ? BangumiTheme.onSakuraDark : null,
      ),
      onSelected: (_) => onTap(),
    );
  }
}

class _EpisodeGroupFrame extends StatelessWidget {
  const _EpisodeGroupFrame({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: BangumiTheme.cardBg,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: BangumiTheme.divider),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    );
  }
}

enum _EpisodeRowMenuAction {
  play,
  restart,
  details,
  replaceFile,
  rebindFile,
  openDir,
  unbindFile,
}

class _EpisodeDetailRow extends StatelessWidget {
  const _EpisodeDetailRow({
    required this.episode,
    required this.localFile,
    required this.canSyncBangumi,
    required this.onPlayFile,
    required this.onRestartFile,
    required this.onToggleWatched,
    required this.onOpenEpisodeDialog,
    required this.onBindFileToEpisode,
    required this.onRebindSingleFile,
    required this.onUnbindLocalFile,
  });

  final BangumiDetailedEpisode episode;
  final LocalMediaFile? localFile;
  final bool canSyncBangumi;
  final ValueChanged<LocalMediaFile> onPlayFile;
  final ValueChanged<LocalMediaFile> onRestartFile;
  final ValueChanged<BangumiDetailedEpisode> onToggleWatched;
  final void Function(BangumiDetailedEpisode ep, LocalMediaFile? file)
      onOpenEpisodeDialog;
  final void Function(BangumiDetailedEpisode ep, LocalMediaFile? currentFile)
      onBindFileToEpisode;
  final ValueChanged<LocalMediaFile> onRebindSingleFile;
  final ValueChanged<LocalMediaFile> onUnbindLocalFile;

  @override
  Widget build(BuildContext context) {
    final file = localFile;
    final progress = file == null ? null : LocalMediaProgress.of(file);
    final mediaTags =
        file == null ? const <String>[] : extractVideoMediaTags(file.fileName);
    final status = episode.userStatus;
    final isWatched = status == BangumiEpisodeStatus.watched;

    final String epPrefix =
        episode.type == 0 ? 'EP ${episode.formattedSort}' : 'SP ${episode.formattedSort}';

    final (Color badgeBg, Color badgeFg) = switch (status) {
      BangumiEpisodeStatus.watched => (BangumiTheme.primaryPink, Colors.white),
      BangumiEpisodeStatus.wish => (
        BangumiTheme.sakuraContainer,
        BangumiTheme.onSakuraDark,
      ),
      BangumiEpisodeStatus.dropped => (
        BangumiTheme.mutedCardBg,
        const Color(0xFF8C7B7E),
      ),
      _ => (BangumiTheme.sakuraSoft, BangumiTheme.onSakuraDark),
    };

    final metaParts = <String>[
      if (progress != null) progress.summaryLabel,
      if (episode.airdate.isNotEmpty) '首播 ${episode.airdate}',
      if (file == null && episode.duration.isNotEmpty) '时长 ${episode.duration}',
      if (file == null) '暂无本地片源',
    ];

    final Color leadingBg;
    final Color leadingIconColor;
    final IconData leadingIcon;
    if (file == null) {
      leadingBg = const Color(0xFFF6EFF0);
      leadingIconColor = const Color(0xFFA08D91);
      leadingIcon = Icons.movie_outlined;
    } else if (progress!.isCompleted) {
      leadingBg = const Color(0xFFE6F5EC);
      leadingIconColor = const Color(0xFF2B8A57);
      leadingIcon = Icons.check_rounded;
    } else if (progress.isInProgress) {
      leadingBg = BangumiTheme.primaryPink;
      leadingIconColor = Colors.white;
      leadingIcon = Icons.play_arrow_rounded;
    } else {
      leadingBg = BangumiTheme.sakuraSoft;
      leadingIconColor = BangumiTheme.primaryPink;
      leadingIcon = Icons.play_arrow_rounded;
    }

    final rowBody = RowProgressFillBackdrop(
      ratio: progress?.ratio,
      isCompleted: progress?.isCompleted ?? false,
      child: InkWell(
        key: ValueKey('episode_list_row_${episode.id}_${episode.formattedSort}'),
        onTap: file != null
            ? () => onPlayFile(file)
            : () => onOpenEpisodeDialog(episode, null),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              // 左侧状态 / 播放圆角徽标
              DecoratedBox(
                decoration: BoxDecoration(
                  color: leadingBg,
                  borderRadius: BorderRadius.circular(11),
                  border: file != null && !progress!.isInProgress
                      ? Border.all(
                          color: progress.isCompleted
                              ? const Color(0x662B8A57)
                              : BangumiTheme.sakuraBorder,
                        )
                      : null,
                ),
                child: SizedBox.square(
                  dimension: 36,
                  child: Icon(leadingIcon, size: 20, color: leadingIconColor),
                ),
              ),
              const SizedBox(width: 12),

              // 中部：话数 + 章节标题 + 规格标签 + 完整本地文件名 + 进度副信息
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 7,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        DecoratedBox(
                          decoration: BoxDecoration(
                            color: badgeBg,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            child: Text(
                              epPrefix,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                color: badgeFg,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ),
                        ),
                        Text(
                          episode.displayTitle,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: status == BangumiEpisodeStatus.dropped
                                ? const Color(0xFF8C7B7E)
                                : null,
                            decoration: status == BangumiEpisodeStatus.dropped
                                ? TextDecoration.lineThrough
                                : null,
                          ),
                        ),
                        for (final tag in mediaTags)
                          DecoratedBox(
                            decoration: BoxDecoration(
                              color: BangumiTheme.mutedCardBg,
                              borderRadius: BorderRadius.circular(5),
                              border: Border.all(color: BangumiTheme.divider),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 5.5,
                                vertical: 1,
                              ),
                              child: Text(
                                tag,
                                style: const TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w600,
                                  color: Color(0xFF6E5B5F),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                    if (file != null) ...[
                      const SizedBox(height: 4),
                      Text(
                        file.fileName,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12.5,
                          height: 1.38,
                          color: Color(0xFF47373B),
                        ),
                      ),
                    ],
                    const SizedBox(height: 4),
                    Text(
                      metaParts.join('  ·  '),
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: (progress?.isInProgress ?? false)
                            ? FontWeight.w700
                            : FontWeight.w500,
                        color: (progress?.isCompleted ?? false)
                            ? const Color(0xFF2B8A57)
                            : ((progress?.isInProgress ?? false)
                                ? BangumiTheme.primaryPink
                                : const Color(0xFF857074)),
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(width: 12),

              // 右侧：就地点格子按钮 + 绑定/更多操作
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (canSyncBangumi && episode.id > 0) ...[
                    _QuickCheckInButton(
                      episode: episode,
                      isWatched: isWatched,
                      onPressed: () => onToggleWatched(episode),
                    ),
                    const SizedBox(width: 6),
                  ],
                  if (file == null) ...[
                    if (episode.id > 0)
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 5,
                          ),
                        ),
                        onPressed: () => onBindFileToEpisode(episode, null),
                        icon: const Icon(Icons.link_rounded, size: 15),
                        label: const Text(
                          '绑定文件',
                          style: TextStyle(fontSize: 12),
                        ),
                      ),
                    IconButton(
                      tooltip: '章节详情与批量点格子',
                      visualDensity: VisualDensity.compact,
                      onPressed: () => onOpenEpisodeDialog(episode, null),
                      icon: const Icon(Icons.more_horiz_rounded, size: 19),
                    ),
                  ] else ...[
                    PopupMenuButton<_EpisodeRowMenuAction>(
                      tooltip: '更多播放与文件操作',
                      icon: const Icon(Icons.more_horiz_rounded, size: 19),
                      onSelected: (action) {
                        switch (action) {
                          case _EpisodeRowMenuAction.play:
                            onPlayFile(file);
                          case _EpisodeRowMenuAction.restart:
                            onRestartFile(file);
                          case _EpisodeRowMenuAction.details:
                            onOpenEpisodeDialog(episode, file);
                          case _EpisodeRowMenuAction.replaceFile:
                            onBindFileToEpisode(episode, file);
                          case _EpisodeRowMenuAction.rebindFile:
                            onRebindSingleFile(file);
                          case _EpisodeRowMenuAction.openDir:
                            ExternalUrlLauncher.openLocalDirectory(
                              p.dirname(file.filePath),
                            );
                          case _EpisodeRowMenuAction.unbindFile:
                            onUnbindLocalFile(file);
                        }
                      },
                      itemBuilder: (_) => [
                        PopupMenuItem(
                          value: _EpisodeRowMenuAction.play,
                          child: Row(
                            children: [
                              const Icon(Icons.play_arrow_rounded, size: 18),
                              const SizedBox(width: 8),
                              Text(
                                progress!.hasStarted ? '继续播放' : '播放本集',
                              ),
                            ],
                          ),
                        ),
                        if (progress.hasStarted)
                          const PopupMenuItem(
                            value: _EpisodeRowMenuAction.restart,
                            child: Row(
                              children: [
                                Icon(Icons.replay_rounded, size: 18),
                                SizedBox(width: 8),
                                Text('从头播放（重置进度）'),
                              ],
                            ),
                          ),
                        const PopupMenuItem(
                          value: _EpisodeRowMenuAction.details,
                          child: Row(
                            children: [
                              Icon(Icons.grid_view_rounded, size: 18),
                              SizedBox(width: 8),
                              Text('章节详情与更多状态'),
                            ],
                          ),
                        ),
                        const PopupMenuDivider(),
                        if (episode.id > 0)
                          const PopupMenuItem(
                            value: _EpisodeRowMenuAction.replaceFile,
                            child: Row(
                              children: [
                                Icon(Icons.swap_horiz_rounded, size: 18),
                                SizedBox(width: 8),
                                Text('更换本集绑定的本地文件'),
                              ],
                            ),
                          ),
                        const PopupMenuItem(
                          value: _EpisodeRowMenuAction.rebindFile,
                          child: Row(
                            children: [
                              Icon(Icons.edit_outlined, size: 18),
                              SizedBox(width: 8),
                              Text('修改此文件所属番剧 / 集数'),
                            ],
                          ),
                        ),
                        const PopupMenuItem(
                          value: _EpisodeRowMenuAction.openDir,
                          child: Row(
                            children: [
                              Icon(Icons.folder_open_rounded, size: 18),
                              SizedBox(width: 8),
                              Text('在文件管理器中打开目录'),
                            ],
                          ),
                        ),
                        const PopupMenuItem(
                          value: _EpisodeRowMenuAction.unbindFile,
                          child: Row(
                            children: [
                              Icon(
                                Icons.link_off_rounded,
                                size: 18,
                                color: Color(0xFFC23B4B),
                              ),
                              SizedBox(width: 8),
                              Text(
                                '解除本地文件绑定',
                                style: TextStyle(color: Color(0xFFC23B4B)),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );

    if (file == null) return rowBody;
    return Tooltip(
      message: file.filePath,
      waitDuration: const Duration(milliseconds: 600),
      child: rowBody,
    );
  }
}

class _QuickCheckInButton extends StatelessWidget {
  const _QuickCheckInButton({
    required this.episode,
    required this.isWatched,
    required this.onPressed,
  });

  final BangumiDetailedEpisode episode;
  final bool isWatched;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final label = switch (episode.userStatus) {
      BangumiEpisodeStatus.watched => '看过',
      BangumiEpisodeStatus.wish => '想看',
      BangumiEpisodeStatus.dropped => '抛弃',
      _ => '点格子',
    };
    final tooltip = isWatched
        ? '点击撤销 EP ${episode.formattedSort}「看过」状态'
        : '点击点亮 EP ${episode.formattedSort} 为「看过」';

    if (isWatched) {
      return Tooltip(
        message: tooltip,
        child: FilledButton.icon(
          key: ValueKey('episode_checkin_${episode.id}'),
          style: FilledButton.styleFrom(
            visualDensity: VisualDensity.compact,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            minimumSize: const Size(0, 30),
          ),
          onPressed: onPressed,
          icon: const Icon(Icons.check_rounded, size: 15),
          label: Text(label, style: const TextStyle(fontSize: 12)),
        ),
      );
    }

    return Tooltip(
      message: tooltip,
      child: OutlinedButton(
        key: ValueKey('episode_checkin_${episode.id}'),
        style: OutlinedButton.styleFrom(
          visualDensity: VisualDensity.compact,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          minimumSize: const Size(0, 30),
        ),
        onPressed: onPressed,
        child: Text(label, style: const TextStyle(fontSize: 12)),
      ),
    );
  }
}
