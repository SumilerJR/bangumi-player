import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/bangumi_theme.dart';
import '../../../app/bangumi_toast.dart';
import '../../../core/database/app_database.dart';
import '../../../core/network/bangumi_image_cache.dart';
import '../../../core/utils/external_url_launcher.dart';
import '../../library/data/library_repository.dart';
import '../../library/data/local_anime_index.dart';
import '../../library/domain/local_episode_counts.dart';
import '../../library/presentation/binding_dialog.dart';
import '../../library/presentation/file_episode_binding_dialogs.dart';
import '../../library/presentation/library_controller.dart';
import '../../library/presentation/local_episode_tile.dart';
import '../../player/presentation/player_controller.dart';
import '../data/bangumi_collection_service.dart';
import '../data/bangumi_comments_repository.dart';
import '../data/bangumi_subject_detail_service.dart';
import '../domain/bangumi_comment_models.dart';
import '../domain/bangumi_models.dart';
import '../domain/bangumi_subject_detail.dart';
import 'bangumi_comment_widgets.dart';
import 'subject_episode_list_view.dart';

export 'subject_episode_list_view.dart' show SubjectEpisodeViewMode;

/// 番剧完整详情视图：
/// 统一承载 Bangumi (`bgm.tv/subject/{id}`) 资讯、章节「点格子」与本地视频播放管理，
/// 章节区支持在「格子视图」与「本地文件详单视图（整行背景进度条）」之间无缝切换。
class SubjectDetailPage extends ConsumerStatefulWidget {
  const SubjectDetailPage({
    super.key,
    required this.subjectId,
    this.initialItem,
    this.initialCollectionType,
    this.initialEpisodeViewMode = SubjectEpisodeViewMode.grid,
  });

  final int subjectId;
  final AnimeCollection? initialItem;
  final int? initialCollectionType;
  final SubjectEpisodeViewMode initialEpisodeViewMode;

  @override
  ConsumerState<SubjectDetailPage> createState() => _SubjectDetailPageState();
}

enum _CommunityTab {
  comments('吐槽箱', Icons.chat_bubble_outline_rounded),
  reviews('长评日志', Icons.rate_review_outlined),
  topics('讨论版', Icons.forum_outlined);

  const _CommunityTab(this.label, this.icon);
  final String label;
  final IconData icon;
}

class _SubjectDetailPageState extends ConsumerState<SubjectDetailPage> {
  bool _showAllCharacters = false;
  bool _showAllInfobox = false;
  bool _expandSummary = false;
  bool _isMutatingProgress = false;
  _CommunityTab _communityTab = _CommunityTab.comments;
  late SubjectEpisodeViewMode _episodeViewMode = widget.initialEpisodeViewMode;

  static const List<int> _collectionTypes = [
    BangumiCollectionType.wish,
    BangumiCollectionType.doing,
    BangumiCollectionType.collect,
    BangumiCollectionType.onHold,
    BangumiCollectionType.dropped,
  ];

  /// 为某个 Bangumi 章节匹配本地已关联的视频文件（优先精准匹配 `bgmEpisodeId`，其次本篇集号 `episodeSort`）。
  LocalMediaFile? _matchLocalFileForEpisode(
    BangumiDetailedEpisode ep,
    List<LocalMediaFile> localFiles,
  ) {
    if (localFiles.isEmpty) return null;
    for (final f in localFiles) {
      if (ep.id > 0 && f.bgmEpisodeId == ep.id) return f;
    }
    if (ep.type == 0) {
      for (final f in localFiles) {
        if (LocalEpisodeCounts.effectiveEpisodeType(f) == 0 &&
            f.episodeSort != null &&
            (f.episodeSort! - ep.sort).abs() < 1e-4) {
          return f;
        }
      }
    }
    return null;
  }

  Future<void> _playLocalFile(LocalMediaFile file) async {
    final available =
        PlayerController.isSupportedVideoFile(file.filePath) &&
        await File(file.filePath).exists();
    if (!mounted) return;
    if (!available) {
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('本地文件不可用'),
          content: Text('${file.fileName}\n请检查文件位置或外接存储设备。'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('知道了'),
            ),
          ],
        ),
      );
      return;
    }
    await GoRouter.of(context).push('/player', extra: file.filePath);
  }

  Future<void> _restartLocalFile(LocalMediaFile file) async {
    await ref.read(libraryRepositoryProvider).resetFileProgress(file.filePath);
    if (ref.read(libraryControllerProvider.exists)) {
      await ref.read(libraryControllerProvider.notifier).reload();
    }
    if (!mounted) return;
    await _playLocalFile(file);
  }

  Future<void> _unbindLocalFile(LocalMediaFile file) async {
    await ref.read(libraryRepositoryProvider).unbindSingleFile(file.filePath);
    if (ref.read(libraryControllerProvider.exists)) {
      await ref.read(libraryControllerProvider.notifier).reload();
    }
    if (mounted) {
      BangumiToast.show(context, '已解除本集本地视频绑定', type: BangumiToastType.info);
    }
  }

  Future<void> _toggleEpisodeWatched(BangumiDetailedEpisode episode) async {
    if (episode.id <= 0) return;
    final nextStatus = episode.userStatus == BangumiEpisodeStatus.watched
        ? BangumiEpisodeStatus.none
        : BangumiEpisodeStatus.watched;
    await _runMutation(
      (ctrl) => ctrl.updateSingleEpisode(episode.id, nextStatus),
      successToast: nextStatus == BangumiEpisodeStatus.watched
          ? '已点亮 ${episode.formattedCode} 为「看过」'
          : '已撤销 ${episode.formattedCode} 的观看记录',
    );
  }

  void _promptConfigureToken() {
    final router = GoRouter.maybeOf(context);
    BangumiToast.show(
      context,
      '修改进度或收藏状态需先在「设置」中填写 Bangumi Personal Access Token',
      type: BangumiToastType.warning,
      duration: const Duration(seconds: 3),
      actionLabel: '去设置',
      onAction: () => router?.go('/settings'),
    );
  }

  Future<void> _runMutation(
    Future<void> Function(SubjectDetailController ctrl) action, {
    String? successToast,
  }) async {
    if (_isMutatingProgress) return;
    setState(() => _isMutatingProgress = true);
    try {
      final ctrl = ref.read(subjectDetailProvider(widget.subjectId).notifier);
      await action(ctrl);
      if (mounted && successToast != null) {
        BangumiToast.show(
          context,
          successToast,
          type: BangumiToastType.success,
          duration: const Duration(milliseconds: 2000),
        );
      }
    } on BangumiTokenRequiredException {
      if (mounted) _promptConfigureToken();
    } catch (e) {
      if (mounted) {
        BangumiToast.show(
          context,
          '同步 Bangumi 失败：$e',
          type: BangumiToastType.error,
          duration: const Duration(seconds: 3),
        );
      }
    } finally {
      if (mounted) setState(() => _isMutatingProgress = false);
    }
  }

  Future<void> _openManualProgressDialog(
    BangumiSubjectDetailBundle bundle,
  ) async {
    if (!bundle.hasWriteToken) {
      _promptConfigureToken();
      return;
    }
    final total = bundle.mainEpisodes.length;
    if (total <= 0) return;

    final currentWatched = bundle.watchedMainEpisodeCount;
    final target = await showDialog<int>(
      context: context,
      builder: (_) =>
          _ManualProgressDialog(currentWatched: currentWatched, total: total),
    );

    if (target == null) return;
    final clamped = target.clamp(0, total);
    await _runMutation(
      (ctrl) => ctrl.setWatchedCount(clamped),
      successToast: '已将观看进度更新为 $clamped / $total 话',
    );
  }

  Future<void> _openCollectionReviewDialog(
    BangumiSubjectDetailBundle bundle,
  ) async {
    if (!bundle.hasWriteToken) {
      _promptConfigureToken();
      return;
    }
    final prevStatus = bundle.userStatus;
    final initialType =
        prevStatus?.collectionType ??
        widget.initialCollectionType ??
        BangumiCollectionType.doing;
    final initialRate = prevStatus?.rate ?? 0;
    final initialComment = prevStatus?.comment ?? '';

    final result = await showDialog<_CollectionReviewDraft>(
      context: context,
      builder: (_) => _CollectionReviewDialog(
        initialCollectionType: initialType,
        initialRate: initialRate,
        initialComment: initialComment,
      ),
    );
    if (result == null) return;

    final typeChanged = result.collectionType != prevStatus?.collectionType;
    final rateChanged = result.rate != initialRate;
    final commentChanged = result.comment != initialComment;
    if (!typeChanged && !rateChanged && !commentChanged) return;

    await _runMutation(
      (ctrl) async {
        await ctrl.changeCollectionStatus(
          collectionType: typeChanged ? result.collectionType : null,
          rate: rateChanged ? result.rate : null,
          comment: commentChanged ? result.comment : null,
        );
        if (rateChanged || commentChanged || typeChanged) {
          ref.invalidate(subjectCommentsProvider(widget.subjectId));
        }
      },
      successToast: _buildReviewSavedToast(
        result: result,
        typeChanged: typeChanged,
        rateChanged: rateChanged,
        commentChanged: commentChanged,
      ),
    );
  }

  String _buildReviewSavedToast({
    required _CollectionReviewDraft result,
    required bool typeChanged,
    required bool rateChanged,
    required bool commentChanged,
  }) {
    final parts = <String>[
      if (typeChanged) BangumiCollectionType.labelOf(result.collectionType),
      if (rateChanged)
        result.rate > 0
            ? '${result.rate} ★ ${_ratingWord(result.rate)}'
            : '已清除评分',
      if (commentChanged) result.comment.isEmpty ? '已清空吐槽' : '已同步吐槽',
    ];
    return '已保存收藏评价（${parts.join(' · ')}）';
  }

  Future<void> _openEpisodeActionDialog({
    required BangumiDetailedEpisode episode,
    required BangumiSubjectDetailBundle? bundle,
    required LocalMediaFile? localFile,
  }) async {
    await showDialog<void>(
      context: context,
      builder: (ctx) {
        final hasOriginal =
            episode.name.isNotEmpty && episode.name != episode.displayTitle;
        final metaParts = <String>[
          if (episode.airdate.isNotEmpty) '首播 ${episode.airdate}',
          if (episode.duration.isNotEmpty) '时长 ${episode.duration}',
          if (episode.commentCount > 0) '讨论 +${episode.commentCount}',
        ];

        final screenSize = MediaQuery.sizeOf(ctx);
        final hasComments = episode.id > 0;
        final useSplitLayout = hasComments && screenSize.width >= 820;

        final headerSection = Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: episode.userStatus == BangumiEpisodeStatus.watched
                        ? BangumiTheme.primaryPink
                        : BangumiTheme.sakuraSoft,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    child: Text(
                      episode.formattedCode,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color:
                            episode.userStatus == BangumiEpisodeStatus.watched
                            ? Colors.white
                            : BangumiTheme.onSakuraDark,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        episode.displayTitle,
                        style: const TextStyle(
                          fontSize: 16.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (hasOriginal)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text(
                            episode.name,
                            style: Theme.of(ctx).textTheme.bodySmall,
                          ),
                        ),
                      if (metaParts.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text(
                            metaParts.join('  ·  '),
                            style: TextStyle(
                              fontSize: 12,
                              color: Theme.of(
                                ctx,
                              ).colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: '关闭',
                  onPressed: () => Navigator.pop(ctx),
                  icon: const Icon(Icons.close_rounded, size: 20),
                ),
              ],
            ),
          ],
        );

        Widget buildLocalFileSection() {
          final subjectTitle =
              bundle?.subject.displayTitle ??
              widget.initialItem?.title ??
              '番剧 #${widget.subjectId}';
          final bindSubject = BangumiSubject(
            id: widget.subjectId,
            name:
                bundle?.subject.name ??
                widget.initialItem?.originalTitle ??
                subjectTitle,
            nameCn: bundle?.subject.nameCn ?? widget.initialItem?.title,
            coverUrl: bundle?.subject.coverUrl ?? widget.initialItem?.coverUrl,
            date: bundle?.subject.date,
            totalEpisodes:
                bundle?.subject.totalEpisodes ?? widget.initialItem?.total,
          );
          final bindEpisode = BangumiEpisode(
            id: episode.id,
            subjectId: widget.subjectId,
            type: episode.type,
            sort: episode.sort,
            name: episode.name,
            nameCn: episode.nameCn,
          );

          if (localFile != null) {
            final progress = LocalMediaProgress.of(localFile);
            final hasProgress = progress.ratio != null && progress.ratio! > 0;
            return Tooltip(
              message: localFile.filePath,
              waitDuration: const Duration(milliseconds: 500),
              child: Material(
                color: hasProgress
                    ? BangumiTheme.cardBg
                    : BangumiTheme.sakuraSoft,
                clipBehavior: Clip.antiAlias,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: BorderSide(
                    color: progress.isCompleted
                        ? const Color(0x66369E68)
                        : BangumiTheme.sakuraBorder,
                  ),
                ),
                child: RowProgressFillBackdrop(
                  ratio: progress.ratio,
                  isCompleted: progress.isCompleted,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Padding(
                              padding: const EdgeInsets.only(top: 1),
                              child: Icon(
                                progress.isCompleted
                                    ? Icons.check_circle_rounded
                                    : Icons.video_file_rounded,
                                size: 20,
                                color: progress.isCompleted
                                    ? const Color(0xFF2B8A57)
                                    : BangumiTheme.primaryPink,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    progress.summaryLabel,
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w700,
                                      color: progress.isCompleted
                                          ? const Color(0xFF2B8A57)
                                          : BangumiTheme.onSakuraDark,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    localFile.fileName,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      color: Theme.of(
                                        ctx,
                                      ).colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            if (progress.hasStarted)
                              IconButton(
                                tooltip: '从头播放（重置进度）',
                                visualDensity: VisualDensity.compact,
                                onPressed: () {
                                  Navigator.pop(ctx);
                                  _restartLocalFile(localFile);
                                },
                                icon: const Icon(
                                  Icons.replay_rounded,
                                  size: 18,
                                ),
                              ),
                            if (episode.id > 0) ...[
                              IconButton(
                                tooltip: '更换本集绑定的本地文件',
                                visualDensity: VisualDensity.compact,
                                onPressed: () {
                                  Navigator.pop(ctx);
                                  showBindFileToEpisodeDialog(
                                    context,
                                    ref,
                                    subject: bindSubject,
                                    episode: bindEpisode,
                                    currentFile: localFile,
                                  );
                                },
                                icon: const Icon(
                                  Icons.swap_horiz_rounded,
                                  size: 18,
                                ),
                              ),
                              IconButton(
                                tooltip: '解除本集本地文件绑定',
                                visualDensity: VisualDensity.compact,
                                onPressed: () async {
                                  Navigator.pop(ctx);
                                  await _unbindLocalFile(localFile);
                                },
                                icon: const Icon(
                                  Icons.link_off_rounded,
                                  size: 18,
                                ),
                              ),
                            ],
                            const Spacer(),
                            FilledButton.icon(
                              onPressed: () {
                                Navigator.pop(ctx);
                                _playLocalFile(localFile);
                              },
                              icon: const Icon(
                                Icons.play_arrow_rounded,
                                size: 18,
                              ),
                              label: const Text('播放本集'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          }

          return DecoratedBox(
            decoration: BoxDecoration(
              color: const Color(0xFFFAF5F6),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: BangumiTheme.divider),
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 10, 8),
              child: Row(
                children: [
                  Icon(
                    Icons.video_file_outlined,
                    size: 19,
                    color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      '本集暂未关联本地视频',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  FilledButton.tonalIcon(
                    style: FilledButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                    ),
                    onPressed: () {
                      Navigator.pop(ctx);
                      showBindFileToEpisodeDialog(
                        context,
                        ref,
                        subject: bindSubject,
                        episode: bindEpisode,
                      );
                    },
                    icon: const Icon(Icons.link_rounded, size: 16),
                    label: const Text('绑定本地文件'),
                  ),
                ],
              ),
            ),
          );
        }

        Widget buildInfoAndActionsColumn({required bool clampDescHeight}) {
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (episode.desc.isNotEmpty) ...[
                if (clampDescHeight)
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 130),
                    child: SingleChildScrollView(
                      child: SelectionArea(
                        child: Text(
                          episode.desc,
                          style: const TextStyle(fontSize: 13, height: 1.6),
                        ),
                      ),
                    ),
                  )
                else
                  SelectionArea(
                    child: Text(
                      episode.desc,
                      style: const TextStyle(fontSize: 13, height: 1.65),
                    ),
                  ),
                const SizedBox(height: 16),
              ],

              // 1. 主交互：网页端同款 Bangumi 章节进度「点格子」操作栏
              if (bundle != null && episode.id > 0) ...[
                Text(
                  'Bangumi 章节状态（当前：${BangumiEpisodeStatus.labelOf(episode.userStatus)}）',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: BangumiTheme.onSakuraDark,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton.icon(
                      onPressed: () {
                        Navigator.pop(ctx);
                        _runMutation(
                          (ctrl) => ctrl.updateSingleEpisode(
                            episode.id,
                            BangumiEpisodeStatus.watched,
                          ),
                          successToast: '已点亮 ${episode.formattedCode} 为「看过」',
                        );
                      },
                      icon: const Icon(Icons.check_rounded, size: 17),
                      label: const Text('看过'),
                    ),
                    if (episode.type == 0)
                      FilledButton.tonalIcon(
                        onPressed: () {
                          Navigator.pop(ctx);
                          _runMutation(
                            (ctrl) => ctrl.markWatchedUpToSort(episode.sort),
                            successToast:
                                '已批量标记至第 ${episode.formattedSort} 话「看过」',
                          );
                        },
                        icon: const Icon(Icons.done_all_rounded, size: 17),
                        label: const Text('看到本集'),
                      ),
                    OutlinedButton(
                      onPressed: () {
                        Navigator.pop(ctx);
                        _runMutation(
                          (ctrl) => ctrl.updateSingleEpisode(
                            episode.id,
                            BangumiEpisodeStatus.wish,
                          ),
                          successToast: '已标记 ${episode.formattedCode} 为「想看」',
                        );
                      },
                      child: const Text('想看'),
                    ),
                    OutlinedButton(
                      onPressed: () {
                        Navigator.pop(ctx);
                        _runMutation(
                          (ctrl) => ctrl.updateSingleEpisode(
                            episode.id,
                            BangumiEpisodeStatus.dropped,
                          ),
                          successToast: '已标记 ${episode.formattedCode} 为「抛弃」',
                        );
                      },
                      child: const Text('抛弃'),
                    ),
                    if (episode.userStatus != BangumiEpisodeStatus.none)
                      TextButton(
                        onPressed: () {
                          Navigator.pop(ctx);
                          _runMutation(
                            (ctrl) => ctrl.updateSingleEpisode(
                              episode.id,
                              BangumiEpisodeStatus.none,
                            ),
                            successToast: '已撤销 ${episode.formattedCode} 的观看记录',
                          );
                        },
                        child: const Text('撤销'),
                      ),
                  ],
                ),
              ],

              // 2. 本地视频绑定与快捷播放（支持直接为当前集绑定/更换/解绑单个本地文件）
              if (episode.id > 0 || localFile != null) ...[
                const SizedBox(height: 16),
                buildLocalFileSection(),
              ],
            ],
          );
        }

        if (useSplitLayout) {
          final dialogWidth = (screenSize.width - 64).clamp(760.0, 980.0);
          final dialogHeight = (screenSize.height - 64).clamp(440.0, 660.0);
          final leftWidth = (dialogWidth * 0.43).clamp(320.0, 410.0);

          return Dialog(
            insetPadding: const EdgeInsets.all(20),
            child: SizedBox(
              key: const ValueKey('episode_action_dialog_split'),
              width: dialogWidth,
              height: dialogHeight,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(22, 18, 22, 18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    headerSection,
                    const SizedBox(height: 12),
                    const Divider(height: 1),
                    const SizedBox(height: 14),
                    Expanded(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          SizedBox(
                            key: const ValueKey('episode_dialog_left_pane'),
                            width: leftWidth,
                            child: SingleChildScrollView(
                              padding: const EdgeInsets.only(right: 4),
                              child: buildInfoAndActionsColumn(
                                clampDescHeight: false,
                              ),
                            ),
                          ),
                          const VerticalDivider(width: 28, thickness: 1),
                          Expanded(
                            key: const ValueKey('episode_dialog_right_pane'),
                            child: BangumiEpisodeCommentsPanel(
                              episodeId: episode.id,
                              headerTitle: '${episode.formattedCode} 吐槽与讨论',
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        }

        return Dialog(
          insetPadding: const EdgeInsets.all(20),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560, maxHeight: 680),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(22, 20, 22, 18),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  headerSection,
                  const SizedBox(height: 12),
                  buildInfoAndActionsColumn(clampDescHeight: true),

                  // 3. 窄屏回退：下方展示单集讨论与楼中楼吐槽
                  if (hasComments) ...[
                    const SizedBox(height: 14),
                    const Divider(height: 1),
                    const SizedBox(height: 10),
                    Flexible(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(
                          minHeight: 160,
                          maxHeight: 300,
                        ),
                        child: BangumiEpisodeCommentsPanel(
                          episodeId: episode.id,
                          headerTitle: '${episode.formattedCode} 吐槽与讨论',
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  /// 离线或接口尚未返回时，基于追番快照与本地已关联剧集构建兜底章节格子。
  List<BangumiDetailedEpisode> _buildFallbackEpisodes(
    List<LocalMediaFile> localFiles,
  ) {
    final init = widget.initialItem;
    final total = init?.total ?? 0;
    final watched = init?.watched ?? 0;
    final maxLocalEp = localFiles
        .map((f) => f.episodeSort?.round() ?? 0)
        .fold<int>(0, (prev, e) => e > prev ? e : prev);
    final count = total > 0 ? total : maxLocalEp;
    if (count <= 0) return const [];

    return [
      for (var i = 1; i <= count; i++)
        BangumiDetailedEpisode(
          id: 0,
          subjectId: widget.subjectId,
          type: 0,
          sort: i.toDouble(),
          name: '第 $i 话',
          userStatus: i <= watched
              ? BangumiEpisodeStatus.watched
              : BangumiEpisodeStatus.none,
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final detailAsync = ref.watch(subjectDetailProvider(widget.subjectId));
    final localIndex = ref.watch(localAnimeIndexProvider);
    final localFiles =
        localIndex.asData?.value[widget.subjectId] ?? const <LocalMediaFile>[];
    final bundle = detailAsync.asData?.value;
    final init = widget.initialItem;

    final title = bundle?.subject.displayTitle ?? init?.title ?? '番剧详情';
    final originalTitle = bundle?.subject.name ?? init?.originalTitle ?? '';
    final coverUrl = BangumiCoverUrl.upgradeToMedium(
      bundle?.subject.coverUrl ?? init?.coverUrl,
    );
    final summary = (bundle != null && bundle.subject.summary.isNotEmpty)
        ? bundle.subject.summary
        : (init?.summary ?? '');
    final airDate = bundle?.subject.date ?? init?.date;
    final platform = bundle?.subject.platform ?? '';

    final episodes = (bundle != null && bundle.episodes.isNotEmpty)
        ? bundle.episodes
        : _buildFallbackEpisodes(localFiles);
    final mainEpisodes = episodes.where((e) => e.type == 0).toList();
    final extraEpisodes = episodes.where((e) => e.type != 0).toList();

    final watchedCount = bundle != null
        ? bundle.watchedMainEpisodeCount
        : (init?.watched ?? 0);
    final totalCount = bundle != null
        ? bundle.totalMainEpisodeCount
        : (init?.total ?? mainEpisodes.length);

    final bindingSubject =
        bundle?.subject.toBasicSubject() ??
        BangumiSubject(
          id: widget.subjectId,
          name: originalTitle.isNotEmpty ? originalTitle : title,
          nameCn: title,
          coverUrl: coverUrl,
          totalEpisodes: totalCount > 0 ? totalCount : null,
          date: airDate,
        );

    final isWide = MediaQuery.sizeOf(context).width >= 900;

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: '返回',
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          if (_isMutatingProgress || detailAsync.isLoading)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 12),
              child: Center(
                child: SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            ),
          TextButton.icon(
            onPressed: () =>
                showBindingDialog(context, ref, subject: bindingSubject),
            icon: Icon(
              localFiles.isNotEmpty
                  ? Icons.folder_special_outlined
                  : Icons.create_new_folder_outlined,
              size: 18,
            ),
            label: Text(
              localFiles.isNotEmpty
                  ? '本地已就绪 ${LocalEpisodeCounts.fromFiles(localFiles).formatBreakdown()}'
                  : '关联本地目录',
            ),
          ),
          IconButton(
            tooltip: '在 Bangumi 网页中打开',
            onPressed: () => ExternalUrlLauncher.openUrl(
              'https://bgm.tv/subject/${widget.subjectId}',
            ),
            icon: const Icon(Icons.open_in_new_rounded),
          ),
          IconButton(
            tooltip: '刷新番剧详情',
            onPressed: detailAsync.isLoading
                ? null
                : () {
                    ref.invalidate(subjectDetailProvider(widget.subjectId));
                    switch (_communityTab) {
                      case _CommunityTab.comments:
                        ref.invalidate(
                          subjectCommentsProvider(widget.subjectId),
                        );
                      case _CommunityTab.reviews:
                        ref.invalidate(
                          subjectReviewsProvider(widget.subjectId),
                        );
                      case _CommunityTab.topics:
                        ref.invalidate(subjectTopicsProvider(widget.subjectId));
                    }
                  },
            icon: const Icon(Icons.refresh_rounded),
          ),
          const SizedBox(width: 10),
        ],
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(isWide ? 28 : 16, 8, isWide ? 28 : 16, 36),
        children: [
          if (detailAsync.hasError && !detailAsync.isLoading) ...[
            _DetailErrorBanner(
              key: const ValueKey('subject_detail_error_banner'),
              message: 'Bangumi 番剧详情加载失败（网络波动或接口超时），当前仅展示本地或缓存信息。',
              onRetry: () =>
                  ref.invalidate(subjectDetailProvider(widget.subjectId)),
            ),
            const SizedBox(height: 14),
          ],

          // ==================== 1. 顶部主视觉资讯、简介与进度/评分头卡 ====================
          _buildHeroCard(
            context: context,
            isWide: isWide,
            title: title,
            originalTitle: originalTitle,
            summary: summary,
            coverUrl: coverUrl,
            airDate: airDate,
            platform: platform,
            watchedCount: watchedCount,
            totalCount: totalCount,
            bundle: bundle,
            initScore: init?.score,
          ),

          const SizedBox(height: 20),

          // ==================== 2. 章节进度「点格子」主交互区（附带单集本地就绪微标） ====================
          _buildEpisodesSection(
            context: context,
            bundle: bundle,
            mainEpisodes: mainEpisodes,
            extraEpisodes: extraEpisodes,
            localFiles: localFiles,
            bindingSubject: bindingSubject,
            isLoading: detailAsync.isLoading,
          ),

          // ==================== 3. 登场角色与声优阵容 ====================
          if (bundle != null && bundle.characters.isNotEmpty) ...[
            const SizedBox(height: 20),
            _buildCharactersSection(context, bundle.characters),
          ],

          // ==================== 5. 制作阵容与放送档案 (Infobox) ====================
          if (bundle != null && bundle.subject.infobox.isNotEmpty) ...[
            const SizedBox(height: 20),
            _buildInfoboxSection(context, bundle.subject.infobox, isWide),
          ],

          // ==================== 6. 关联作品（前传 / 续集 / 剧场版 / 原作） ====================
          if (bundle != null && bundle.relatedSubjects.isNotEmpty) ...[
            const SizedBox(height: 20),
            _buildRelatedSubjectsSection(context, bundle.relatedSubjects),
          ],

          // ==================== 7. Bangumi 社区吐槽箱 / 长评日志 / 讨论版 ====================
          const SizedBox(height: 20),
          _buildCommunitySection(context, isWide, bundle),
        ],
      ),
    );
  }

  static bool _shouldOfferSummaryToggle(String summary) {
    final trimmed = summary.trim();
    if (trimmed.length > 130) return true;
    return '\n'.allMatches(trimmed).length >= 3;
  }

  Widget _buildHeroCard({
    required BuildContext context,
    required bool isWide,
    required String title,
    required String originalTitle,
    required String summary,
    required String? coverUrl,
    required String? airDate,
    required String platform,
    required int watchedCount,
    required int totalCount,
    required BangumiSubjectDetailBundle? bundle,
    required double? initScore,
  }) {
    final userColType =
        bundle?.userStatus?.collectionType ?? widget.initialCollectionType;
    final userRate = bundle?.userStatus?.rate ?? 0;
    final tags = bundle?.subject.tags ?? const <BangumiTagItem>[];
    final studioEntry = bundle?.subject.infobox
        .where((e) => e.key == '动画制作' || e.key == '制作')
        .firstOrNull;
    final directorEntry = bundle?.subject.infobox
        .where((e) => e.key == '导演' || e.key == '总导演')
        .firstOrNull;

    final metaItems = <String>[
      if (platform.isNotEmpty) platform,
      if (airDate != null && airDate.isNotEmpty) '$airDate 首播',
      if (totalCount > 0) '共 $totalCount 话',
      if (directorEntry != null) '导演：${directorEntry.value}',
      if (studioEntry != null) '制作：${studioEntry.value}',
    ];

    final posterWidget = SizedBox(
      width: isWide ? 168 : 124,
      height: isWide ? 238 : 176,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          boxShadow: const [
            BoxShadow(
              color: Color(0x1F3A1820),
              blurRadius: 16,
              offset: Offset(0, 6),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: BangumiCachedImage(
            url: coverUrl,
            fallback: const ColoredBox(
              color: BangumiTheme.posterFallbackBg,
              child: Center(
                child: Icon(
                  Icons.movie_outlined,
                  size: 42,
                  color: BangumiTheme.posterFallbackIcon,
                ),
              ),
            ),
          ),
        ),
      ),
    );

    final centerInfo = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: TextStyle(
            fontSize: isWide ? 24 : 20,
            fontWeight: FontWeight.w800,
            height: 1.25,
          ),
        ),
        if (originalTitle.isNotEmpty && originalTitle != title) ...[
          const SizedBox(height: 4),
          Text(
            originalTitle,
            style: TextStyle(
              fontSize: 13.5,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ],
        if (metaItems.isNotEmpty) ...[
          const SizedBox(height: 10),
          Text(
            metaItems.join('  ·  '),
            style: const TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: BangumiTheme.primaryPink,
            ),
          ),
        ],
        const SizedBox(height: 16),

        // 收藏状态胶囊栏 + 个人打分选择器
        Wrap(
          spacing: 6,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            for (final colType in _collectionTypes)
              ChoiceChip(
                label: Text(BangumiCollectionType.labelOf(colType)),
                selected: userColType == colType,
                showCheckmark: false,
                visualDensity: VisualDensity.compact,
                labelStyle: TextStyle(
                  fontSize: 12.5,
                  fontWeight: userColType == colType
                      ? FontWeight.w700
                      : FontWeight.w500,
                  color: userColType == colType
                      ? BangumiTheme.onSakuraDark
                      : null,
                ),
                onSelected: bundle == null
                    ? null
                    : (_) => _runMutation(
                        (ctrl) => ctrl.changeCollectionStatus(
                          collectionType: colType,
                        ),
                        successToast:
                            '已切换收藏状态为「${BangumiCollectionType.labelOf(colType)}」',
                      ),
              ),
            if (bundle != null)
              FilledButton.tonalIcon(
                key: const ValueKey('open_review_dialog_button'),
                style: FilledButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  backgroundColor:
                      (userRate > 0 ||
                          (bundle.userStatus?.comment.isNotEmpty ?? false))
                      ? BangumiTheme.sakuraContainer
                      : BangumiTheme.sakuraSoft,
                  foregroundColor: BangumiTheme.onSakuraDark,
                  side: const BorderSide(color: BangumiTheme.sakuraBorder),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 11,
                    vertical: 6,
                  ),
                ),
                onPressed: () => _openCollectionReviewDialog(bundle),
                icon: Icon(
                  userRate > 0
                      ? Icons.star_rounded
                      : Icons.rate_review_outlined,
                  size: 16,
                  color: userRate > 0
                      ? const Color(0xFFE69917)
                      : BangumiTheme.primaryPink,
                ),
                label: Text(
                  userRate > 0
                      ? '我的评分 $userRate ★ · ${(bundle.userStatus?.comment.isNotEmpty ?? false) ? '编辑吐槽' : '写吐槽'}'
                      : ((bundle.userStatus?.comment.isNotEmpty ?? false)
                            ? '编辑评分与吐槽'
                            : '评分与吐槽'),
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
          ],
        ),

        if (bundle != null &&
            (bundle.userStatus?.comment.trim().isNotEmpty ?? false)) ...[
          const SizedBox(height: 10),
          Material(
            color: BangumiTheme.sakuraSoft,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
              side: const BorderSide(color: BangumiTheme.sakuraBorder),
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => _openCollectionReviewDialog(bundle),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(
                      Icons.format_quote_rounded,
                      size: 17,
                      color: BangumiTheme.primaryPink,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        '我的吐槽：${bundle.userStatus!.comment}',
                        style: const TextStyle(
                          fontSize: 12.5,
                          height: 1.45,
                          color: BangumiTheme.onSakuraDark,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    const Icon(
                      Icons.edit_outlined,
                      size: 14,
                      color: BangumiTheme.primaryPink,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],

        // 故事简介（参考 Bangumi 网页端排版，置于社区标签上方）
        if (summary.trim().isNotEmpty) ...[
          const SizedBox(height: 14),
          SelectionArea(
            child: Text(
              summary.trim(),
              maxLines: _expandSummary ? null : 4,
              overflow: _expandSummary ? null : TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 13.5,
                height: 1.68,
                color: Color(0xFF3A2C30),
              ),
            ),
          ),
          if (_shouldOfferSummaryToggle(summary))
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: InkWell(
                key: const ValueKey('toggle_summary_expand_button'),
                borderRadius: BorderRadius.circular(6),
                onTap: () => setState(() => _expandSummary = !_expandSummary),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 2,
                    vertical: 2,
                  ),
                  child: Text(
                    _expandSummary ? '收起简介' : '展开全文',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: BangumiTheme.primaryPink,
                    ),
                  ),
                ),
              ),
            ),
        ],

        // 社区高频 Tag 标签流（位于故事简介下方）
        if (tags.isNotEmpty) ...[
          const SizedBox(height: 14),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final tag in tags.take(12))
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: BangumiTheme.cardBg,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: BangumiTheme.divider),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3.5,
                    ),
                    child: RichText(
                      text: TextSpan(
                        style: TextStyle(
                          fontSize: 11.5,
                          color: Theme.of(context).colorScheme.onSurface,
                        ),
                        children: [
                          TextSpan(
                            text: tag.name,
                            style: const TextStyle(fontWeight: FontWeight.w500),
                          ),
                          if (tag.count > 0)
                            TextSpan(
                              text: ' ${tag.count}',
                              style: const TextStyle(
                                fontSize: 10.5,
                                color: BangumiTheme.primaryPink,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ],
    );

    // 紧凑观看进度控制卡（移至右侧评分栏上方，宽度收紧更精致）
    final progressRatio =
        totalCount > 0 ? (watchedCount / totalCount).clamp(0.0, 1.0) : 0.0;
    final progressPanel = DecoratedBox(
      key: const ValueKey('hero_progress_panel'),
      decoration: BoxDecoration(
        color: const Color(0xFFFAF4F5),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: BangumiTheme.divider),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 11, 12, 11),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Text(
                  totalCount > 0
                      ? '已看 $watchedCount / $totalCount 话'
                      : '已看 $watchedCount 话',
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: BangumiTheme.onSakuraDark,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
                const Spacer(),
                if (totalCount > 0)
                  Text(
                    '${(progressRatio * 100).round()}%',
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF7B676B),
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
              ],
            ),
            if (totalCount > 0) ...[
              const SizedBox(height: 8),
              LinearProgressIndicator(
                value: progressRatio,
                minHeight: 5.5,
                borderRadius: BorderRadius.circular(4),
                backgroundColor: BangumiTheme.sakuraSoft,
                color: BangumiTheme.brandPink,
              ),
            ],
            if (bundle != null && bundle.mainEpisodes.isNotEmpty) ...[
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 5,
                        ),
                      ),
                      onPressed: () => _openManualProgressDialog(bundle),
                      icon: const Icon(Icons.edit_note_rounded, size: 15),
                      label: const Text(
                        '修改进度',
                        style: TextStyle(fontSize: 11.5),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton.tonalIcon(
                      style: FilledButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 5,
                        ),
                      ),
                      onPressed:
                          (totalCount > 0 && watchedCount >= totalCount)
                          ? null
                          : () => _runMutation((ctrl) async {
                              final ep = await ctrl.incrementNextEpisode();
                              if (ep != null && context.mounted) {
                                BangumiToast.show(
                                  context,
                                  '已点亮第 ${ep.formattedSort} 话「${ep.displayTitle}」为看过',
                                  type: BangumiToastType.success,
                                  duration: const Duration(milliseconds: 2000),
                                );
                              }
                            }),
                      icon: const Icon(
                        Icons.exposure_plus_1_rounded,
                        size: 15,
                      ),
                      label: const Text(
                        '看下一集',
                        style: TextStyle(fontSize: 11.5),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );

    final ratingPanel = _RatingBreakdownPanel(
      rating: bundle?.subject.rating,
      fallbackScore: initScore,
      stats: bundle?.subject.collectionStats,
    );

    return Card(
      child: Padding(
        padding: EdgeInsets.all(isWide ? 22 : 16),
        child: isWide
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  posterWidget,
                  const SizedBox(width: 22),
                  Expanded(child: centerInfo),
                  const SizedBox(width: 22),
                  SizedBox(
                    width: 268,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        progressPanel,
                        const SizedBox(height: 10),
                        ratingPanel,
                      ],
                    ),
                  ),
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      posterWidget,
                      const SizedBox(width: 14),
                      Expanded(child: ratingPanel),
                    ],
                  ),
                  const SizedBox(height: 14),
                  progressPanel,
                  const SizedBox(height: 14),
                  centerInfo,
                ],
              ),
      ),
    );
  }

  Widget _buildEpisodesSection({
    required BuildContext context,
    required BangumiSubjectDetailBundle? bundle,
    required List<BangumiDetailedEpisode> mainEpisodes,
    required List<BangumiDetailedEpisode> extraEpisodes,
    required List<LocalMediaFile> localFiles,
    required BangumiSubject bindingSubject,
    required bool isLoading,
  }) {
    final titleForBind =
        bundle?.subject.displayTitle ??
        widget.initialItem?.title ??
        '番剧 #${widget.subjectId}';

    return _SectionCard(
      title: '章节进度与本地剧集',
      icon: _episodeViewMode == SubjectEpisodeViewMode.grid
          ? Icons.grid_view_rounded
          : Icons.view_agenda_outlined,
      trailing: Wrap(
        spacing: 12,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (_episodeViewMode == SubjectEpisodeViewMode.grid) ...[
            const _LegendDot(
              color: BangumiTheme.primaryPink,
              label: '看过',
              filled: true,
            ),
            const _LegendDot(
              color: BangumiTheme.sakuraContainer,
              label: '想看',
              filled: true,
            ),
            if (localFiles.isNotEmpty)
              const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.play_arrow_rounded,
                    size: 14,
                    color: BangumiTheme.primaryPink,
                  ),
                  SizedBox(width: 2),
                  Text(
                    '本地有片源',
                    style: TextStyle(fontSize: 11.5, color: Color(0xFF6E5B5F)),
                  ),
                ],
              ),
          ],
          SegmentedButton<SubjectEpisodeViewMode>(
            key: const ValueKey('episode_view_mode_toggle'),
            showSelectedIcon: false,
            style: const ButtonStyle(
              visualDensity: VisualDensity.compact,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            segments: const [
              ButtonSegment<SubjectEpisodeViewMode>(
                value: SubjectEpisodeViewMode.grid,
                icon: Icon(Icons.grid_view_rounded, size: 15),
                label: Text('格子', style: TextStyle(fontSize: 12)),
              ),
              ButtonSegment<SubjectEpisodeViewMode>(
                value: SubjectEpisodeViewMode.list,
                icon: Icon(Icons.format_list_bulleted_rounded, size: 15),
                label: Text('详单', style: TextStyle(fontSize: 12)),
              ),
            ],
            selected: {_episodeViewMode},
            onSelectionChanged: (sel) =>
                setState(() => _episodeViewMode = sel.first),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 顶部智能续播与本地目录摘要条
          SubjectLocalResumeBar(
            mainEpisodes: mainEpisodes,
            extraEpisodes: extraEpisodes,
            localFiles: localFiles,
            matchFile: (ep) => _matchLocalFileForEpisode(ep, localFiles),
            onPlayFile: _playLocalFile,
            onGoLibrary: () => GoRouter.of(context).go('/library'),
            onBindFolder: () =>
                showBindingDialog(context, ref, subject: bindingSubject),
          ),
          if (bundle != null &&
              bundle.episodesLoadFailed &&
              bundle.episodes.isEmpty) ...[
            const SizedBox(height: 10),
            _DetailErrorBanner(
              key: const ValueKey('subject_episodes_error_banner'),
              message: 'Bangumi 章节列表加载超时，当前仅显示本地/缓存进度。',
              compact: true,
              onRetry: () =>
                  ref.invalidate(subjectDetailProvider(widget.subjectId)),
            ),
          ],
          const SizedBox(height: 14),

          if (mainEpisodes.isEmpty &&
              extraEpisodes.isEmpty &&
              localFiles.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: isLoading
                  ? const Center(child: LinearProgressIndicator())
                  : const Text('暂未获取到章节列表。'),
            )
          else if (_episodeViewMode == SubjectEpisodeViewMode.list)
            SubjectEpisodeListView(
              mainEpisodes: mainEpisodes,
              extraEpisodes: extraEpisodes,
              localFiles: localFiles,
              canSyncBangumi: bundle != null,
              matchFile: (ep) => _matchLocalFileForEpisode(ep, localFiles),
              onPlayFile: _playLocalFile,
              onRestartFile: _restartLocalFile,
              onToggleWatched: _toggleEpisodeWatched,
              onOpenEpisodeDialog: (ep, file) => _openEpisodeActionDialog(
                episode: ep,
                bundle: bundle,
                localFile: file,
              ),
              onBindFileToEpisode: (ep, currentFile) =>
                  showBindFileToEpisodeDialog(
                    context,
                    ref,
                    subject: bindingSubject,
                    episode: BangumiEpisode(
                      id: ep.id,
                      subjectId: widget.subjectId,
                      type: ep.type,
                      sort: ep.sort,
                      name: ep.name,
                      nameCn: ep.nameCn,
                    ),
                    currentFile: currentFile,
                  ),
              onRebindSingleFile: (file) => showSingleFileBindDialog(
                context,
                ref,
                file: file,
                initialSubjectTitle: titleForBind,
              ),
              onUnbindLocalFile: _unbindLocalFile,
            )
          else ...[
            if (mainEpisodes.isNotEmpty)
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final ep in mainEpisodes)
                    _EpisodeGridCell(
                      episode: ep,
                      localFile: _matchLocalFileForEpisode(ep, localFiles),
                      onTap: () => _openEpisodeActionDialog(
                        episode: ep,
                        bundle: bundle,
                        localFile: _matchLocalFileForEpisode(ep, localFiles),
                      ),
                    ),
                ],
              ),
            for (final group
                in BangumiDetailedEpisode.groupExtraByType(extraEpisodes)) ...[
              const SizedBox(height: 16),
              Text(
                group.label,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final ep in group.episodes)
                    _EpisodeGridCell(
                      episode: ep,
                      localFile: _matchLocalFileForEpisode(ep, localFiles),
                      onTap: () => _openEpisodeActionDialog(
                        episode: ep,
                        bundle: bundle,
                        localFile: _matchLocalFileForEpisode(ep, localFiles),
                      ),
                    ),
                ],
              ),
            ],
          ],
        ],
      ),
    );
  }

  Widget _buildCharactersSection(
    BuildContext context,
    List<BangumiCharacterItem> characters,
  ) {
    final visible = _showAllCharacters
        ? characters
        : characters.take(12).toList();
    return _SectionCard(
      title: '登场角色（${characters.length}）',
      icon: Icons.people_outline_rounded,
      trailing: characters.length > 12
          ? TextButton(
              onPressed: () =>
                  setState(() => _showAllCharacters = !_showAllCharacters),
              child: Text(_showAllCharacters ? '收起' : '展开全部'),
            )
          : null,
      child: Wrap(
        spacing: 12,
        runSpacing: 12,
        children: [
          for (final c in visible)
            SizedBox(
              width: 224,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: const Color(0xFFFDFAFA),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: BangumiTheme.divider),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: Row(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: SizedBox(
                          width: 48,
                          height: 48,
                          child: BangumiCachedImage(
                            url: c.avatarUrl,
                            alignment: Alignment.topCenter,
                            fallback: const ColoredBox(
                              color: BangumiTheme.posterFallbackBg,
                              child: Icon(
                                Icons.person_outline_rounded,
                                color: BangumiTheme.posterFallbackIcon,
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    c.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                if (c.relation.isNotEmpty)
                                  DecoratedBox(
                                    decoration: BoxDecoration(
                                      color: c.relation == '主角'
                                          ? BangumiTheme.sakuraContainer
                                          : BangumiTheme.mutedCardBg,
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 5,
                                        vertical: 1,
                                      ),
                                      child: Text(
                                        c.relation,
                                        style: const TextStyle(
                                          fontSize: 10.5,
                                          fontWeight: FontWeight.w600,
                                          color: BangumiTheme.onSakuraDark,
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text(
                              c.cvNames.isNotEmpty
                                  ? 'CV: ${c.cvNames.take(2).join(' / ')}'
                                  : 'CV: 暂无记录',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11.5,
                                color: Theme.of(
                                  context,
                                ).colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildInfoboxSection(
    BuildContext context,
    List<BangumiInfoboxEntry> infobox,
    bool isWide,
  ) {
    final visible = _showAllInfobox
        ? infobox
        : infobox.take(14).toList(growable: false);
    return _SectionCard(
      title: '制作阵容与作品档案',
      icon: Icons.info_outline_rounded,
      trailing: infobox.length > 14
          ? TextButton(
              onPressed: () =>
                  setState(() => _showAllInfobox = !_showAllInfobox),
              child: Text(_showAllInfobox ? '收起' : '展开全部（${infobox.length} 项）'),
            )
          : null,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final twoCols = isWide && constraints.maxWidth >= 640;
          final colWidth = twoCols
              ? (constraints.maxWidth - 16) / 2
              : constraints.maxWidth;
          return SelectionArea(
            child: Wrap(
              spacing: 16,
              runSpacing: 10,
              children: [
                for (final entry in visible)
                  SizedBox(
                    width: colWidth,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: 96,
                          child: Text(
                            entry.key,
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: BangumiTheme.primaryPink,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            entry.value,
                            style: const TextStyle(
                              fontSize: 12.5,
                              height: 1.45,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildRelatedSubjectsSection(
    BuildContext context,
    List<BangumiRelatedSubject> related,
  ) {
    return _SectionCard(
      title: '关联条目（${related.length}）',
      icon: Icons.hub_outlined,
      child: SizedBox(
        height: 196,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: related.length,
          separatorBuilder: (_, _) => const SizedBox(width: 12),
          itemBuilder: (context, index) {
            final item = related[index];
            return SizedBox(
              width: 118,
              child: Material(
                color: const Color(0xFFFDFAFA),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: const BorderSide(color: BangumiTheme.divider),
                ),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: item.isAnime
                      ? () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => SubjectDetailPage(
                              subjectId: item.id,
                              initialItem: AnimeCollection(
                                subjectId: item.id,
                                title: item.displayTitle,
                                originalTitle: item.name,
                                coverUrl: item.coverUrl,
                              ),
                            ),
                          ),
                        )
                      : null,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            BangumiCachedImage(
                              url: BangumiCoverUrl.upgradeToMedium(
                                item.coverUrl,
                              ),
                              fallback: const ColoredBox(
                                color: BangumiTheme.posterFallbackBg,
                                child: Icon(
                                  Icons.movie_outlined,
                                  color: BangumiTheme.posterFallbackIcon,
                                ),
                              ),
                            ),
                            Positioned(
                              left: 6,
                              top: 6,
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: item.isAnime
                                      ? BangumiTheme.primaryPink
                                      : const Color(0xCC24181B),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 2,
                                  ),
                                  child: Text(
                                    item.relation.isNotEmpty
                                        ? item.relation
                                        : item.typeLabel,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(8, 6, 8, 8),
                        child: Text(
                          item.displayTitle,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            height: 1.3,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  static String _ratingWord(int score) => switch (score) {
    10 => '超神作',
    9 => '神作',
    8 => '力荐',
    7 => '推荐',
    6 => '还行',
    5 => '不过不失',
    4 => '较差',
    3 => '差',
    2 => '很差',
    _ => '不忍直视',
  };

  Widget _buildCommunitySection(
    BuildContext context,
    bool isWide,
    BangumiSubjectDetailBundle? bundle,
  ) {
    final commentsAsync = ref.watch(subjectCommentsProvider(widget.subjectId));
    final reviewsAsync = ref.watch(subjectReviewsProvider(widget.subjectId));
    final topicsAsync = ref.watch(subjectTopicsProvider(widget.subjectId));

    final commentsTotal = commentsAsync.asData?.value.total;
    final reviewsTotal = reviewsAsync.asData?.value.total;
    final topicsTotal = topicsAsync.asData?.value.total;

    String countSuffix(int? n) => (n != null && n > 0) ? ' ($n)' : '';

    return _SectionCard(
      title: '社区评价与讨论',
      icon: Icons.chat_bubble_outline_rounded,
      trailing: Wrap(
        spacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (bundle != null)
            TextButton.icon(
              style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
              onPressed: () => _openCollectionReviewDialog(bundle),
              icon: const Icon(Icons.rate_review_outlined, size: 15.5),
              label: Text(
                ((bundle.userStatus?.rate ?? 0) > 0 ||
                        (bundle.userStatus?.comment.isNotEmpty ?? false))
                    ? '修改评分与吐槽'
                    : '评分与吐槽',
              ),
            ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: SegmentedButton<_CommunityTab>(
              showSelectedIcon: false,
              segments: [
                ButtonSegment(
                  value: _CommunityTab.comments,
                  icon: Icon(_CommunityTab.comments.icon, size: 16),
                  label: Text(
                    '${_CommunityTab.comments.label}${countSuffix(commentsTotal)}',
                  ),
                ),
                ButtonSegment(
                  value: _CommunityTab.reviews,
                  icon: Icon(_CommunityTab.reviews.icon, size: 16),
                  label: Text(
                    '${_CommunityTab.reviews.label}${countSuffix(reviewsTotal)}',
                  ),
                ),
                ButtonSegment(
                  value: _CommunityTab.topics,
                  icon: Icon(_CommunityTab.topics.icon, size: 16),
                  label: Text(
                    '${_CommunityTab.topics.label}${countSuffix(topicsTotal)}',
                  ),
                ),
              ],
              selected: {_communityTab},
              onSelectionChanged: (sel) =>
                  setState(() => _communityTab = sel.first),
            ),
          ),
          const SizedBox(height: 16),
          switch (_communityTab) {
            _CommunityTab.comments => _buildSubjectCommentsTab(
              context,
              commentsAsync,
              isWide,
            ),
            _CommunityTab.reviews => _buildSubjectReviewsTab(
              context,
              reviewsAsync,
            ),
            _CommunityTab.topics => _buildSubjectTopicsTab(
              context,
              topicsAsync,
            ),
          },
        ],
      ),
    );
  }

  Widget _buildSubjectCommentsTab(
    BuildContext context,
    AsyncValue<BangumiPagedList<BangumiSubjectComment>> commentsAsync,
    bool isWide,
  ) {
    return commentsAsync.when(
      loading: () => const Padding(
        padding: EdgeInsets.symmetric(vertical: 28),
        child: Center(child: CircularProgressIndicator()),
      ),
      error: (_, _) => _buildCommunityRetryBox(
        message: '暂时无法读取 Bangumi 吐槽箱',
        onRetry: () =>
            ref.invalidate(subjectCommentsProvider(widget.subjectId)),
      ),
      data: (paged) {
        if (paged.items.isEmpty) {
          return const Padding(
            padding: EdgeInsets.symmetric(vertical: 24),
            child: Center(
              child: Text(
                '暂无用户吐槽短评',
                style: TextStyle(color: Color(0xFF7B676B)),
              ),
            ),
          );
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            LayoutBuilder(
              builder: (context, constraints) {
                final twoCols = isWide && constraints.maxWidth >= 680;
                final cardWidth = twoCols
                    ? (constraints.maxWidth - 14) / 2
                    : constraints.maxWidth;

                return Wrap(
                  spacing: 14,
                  runSpacing: 12,
                  children: [
                    for (final item in paged.items)
                      SizedBox(
                        width: cardWidth,
                        child: _SubjectCommentCard(comment: item),
                      ),
                  ],
                );
              },
            ),
            if (paged.hasMore) ...[
              const SizedBox(height: 16),
              Center(
                child: OutlinedButton.icon(
                  onPressed: paged.isLoadingMore
                      ? null
                      : () => ref
                            .read(
                              subjectCommentsProvider(
                                widget.subjectId,
                              ).notifier,
                            )
                            .loadMore(),
                  icon: paged.isLoadingMore
                      ? const SizedBox.square(
                          dimension: 15,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.expand_more_rounded, size: 18),
                  label: Text(
                    paged.isLoadingMore
                        ? '加载中…'
                        : '加载更多吐槽（已显示 ${paged.items.length}${paged.total > 0 ? ' / ${paged.total}' : ''}）',
                  ),
                ),
              ),
            ],
          ],
        );
      },
    );
  }

  Widget _buildSubjectReviewsTab(
    BuildContext context,
    AsyncValue<BangumiPagedList<BangumiSubjectReview>> reviewsAsync,
  ) {
    return reviewsAsync.when(
      loading: () => const Padding(
        padding: EdgeInsets.symmetric(vertical: 28),
        child: Center(child: CircularProgressIndicator()),
      ),
      error: (_, _) => _buildCommunityRetryBox(
        message: '暂时无法读取 Bangumi 长评日志',
        onRetry: () => ref.invalidate(subjectReviewsProvider(widget.subjectId)),
      ),
      data: (paged) {
        if (paged.items.isEmpty) {
          return const Padding(
            padding: EdgeInsets.symmetric(vertical: 24),
            child: Center(
              child: Text('暂无长评日志', style: TextStyle(color: Color(0xFF7B676B))),
            ),
          );
        }

        return Column(
          children: [
            for (var i = 0; i < paged.items.length; i++) ...[
              if (i > 0) const SizedBox(height: 10),
              _SubjectReviewCard(review: paged.items[i]),
            ],
          ],
        );
      },
    );
  }

  Widget _buildSubjectTopicsTab(
    BuildContext context,
    AsyncValue<BangumiPagedList<BangumiSubjectTopic>> topicsAsync,
  ) {
    return topicsAsync.when(
      loading: () => const Padding(
        padding: EdgeInsets.symmetric(vertical: 28),
        child: Center(child: CircularProgressIndicator()),
      ),
      error: (_, _) => _buildCommunityRetryBox(
        message: '暂时无法读取 Bangumi 讨论版',
        onRetry: () => ref.invalidate(subjectTopicsProvider(widget.subjectId)),
      ),
      data: (paged) {
        if (paged.items.isEmpty) {
          return const Padding(
            padding: EdgeInsets.symmetric(vertical: 24),
            child: Center(
              child: Text(
                '暂无讨论版帖子',
                style: TextStyle(color: Color(0xFF7B676B)),
              ),
            ),
          );
        }

        return Column(
          children: [
            for (var i = 0; i < paged.items.length; i++) ...[
              if (i > 0) const SizedBox(height: 8),
              _SubjectTopicRow(topic: paged.items[i]),
            ],
          ],
        );
      },
    );
  }

  Widget _buildCommunityRetryBox({
    required String message,
    required VoidCallback onRetry,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 20),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(message, style: const TextStyle(color: Color(0xFF6E5B5F))),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh_rounded, size: 16),
              label: const Text('重新加载'),
            ),
          ],
        ),
      ),
    );
  }
}

class _CollectionReviewDraft {
  const _CollectionReviewDraft({
    required this.collectionType,
    required this.rate,
    required this.comment,
  });

  final int collectionType;
  final int rate;
  final String comment;
}

/// 对齐 Bangumi 网页端「收藏盒」的合一评价弹窗：
/// 在同一次请求（`POST /v0/users/-/collections/{subject_id}`）中一并完成收藏状态、1~10 星打分与吐槽简评保存。
class _CollectionReviewDialog extends StatefulWidget {
  const _CollectionReviewDialog({
    required this.initialCollectionType,
    required this.initialRate,
    required this.initialComment,
  });

  final int initialCollectionType;
  final int initialRate;
  final String initialComment;

  @override
  State<_CollectionReviewDialog> createState() =>
      _CollectionReviewDialogState();
}

class _CollectionReviewDialogState extends State<_CollectionReviewDialog> {
  static const List<int> _types = [
    BangumiCollectionType.wish,
    BangumiCollectionType.doing,
    BangumiCollectionType.collect,
    BangumiCollectionType.onHold,
    BangumiCollectionType.dropped,
  ];

  late int _collectionType = widget.initialCollectionType;
  late int _rate = widget.initialRate.clamp(0, 10);
  int? _hoverRate;
  late final TextEditingController _ctrl = TextEditingController(
    text: widget.initialComment,
  );

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  static String _wordOf(int score) => switch (score) {
    10 => '超神作 (10)',
    9 => '神作 (9)',
    8 => '力荐 (8)',
    7 => '推荐 (7)',
    6 => '还行 (6)',
    5 => '不过不失 (5)',
    4 => '较差 (4)',
    3 => '差 (3)',
    2 => '很差 (2)',
    1 => '不忍直视 (1)',
    _ => '未评分',
  };

  @override
  Widget build(BuildContext context) {
    final previewRate = _hoverRate ?? _rate;

    return AlertDialog(
      title: const Text('我的评分与吐槽'),
      content: SizedBox(
        width: 456,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              '收藏状态',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: BangumiTheme.onSakuraDark,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final t in _types)
                  ChoiceChip(
                    label: Text(BangumiCollectionType.labelOf(t)),
                    selected: _collectionType == t,
                    showCheckmark: false,
                    visualDensity: VisualDensity.compact,
                    labelStyle: TextStyle(
                      fontSize: 12.5,
                      fontWeight: _collectionType == t
                          ? FontWeight.w700
                          : FontWeight.w500,
                      color: _collectionType == t
                          ? BangumiTheme.onSakuraDark
                          : null,
                    ),
                    onSelected: (_) => setState(() => _collectionType = t),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                const Text(
                  '我的评分',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: BangumiTheme.onSakuraDark,
                  ),
                ),
                const SizedBox(width: 10),
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: previewRate > 0
                        ? const Color(0xFFFFF4DC)
                        : BangumiTheme.mutedCardBg,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2.5,
                    ),
                    child: Text(
                      _wordOf(previewRate),
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: previewRate > 0
                            ? const Color(0xFF8A5400)
                            : const Color(0xFF756165),
                      ),
                    ),
                  ),
                ),
                const Spacer(),
                if (_rate > 0)
                  TextButton(
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                    onPressed: () => setState(() {
                      _rate = 0;
                      _hoverRate = null;
                    }),
                    child: const Text('清除评分', style: TextStyle(fontSize: 12)),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            DecoratedBox(
              decoration: BoxDecoration(
                color: const Color(0xFFFDFAFA),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: BangumiTheme.divider),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                child: MouseRegion(
                  onExit: (_) {
                    if (_hoverRate != null) {
                      setState(() => _hoverRate = null);
                    }
                  },
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      for (var s = 1; s <= 10; s++)
                        MouseRegion(
                          cursor: SystemMouseCursors.click,
                          onEnter: (_) => setState(() => _hoverRate = s),
                          onHover: (_) {
                            if (_hoverRate != s) {
                              setState(() => _hoverRate = s);
                            }
                          },
                          child: GestureDetector(
                            key: ValueKey('review_star_$s'),
                            behavior: HitTestBehavior.opaque,
                            onTap: () =>
                                setState(() => _rate = (_rate == s) ? 0 : s),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 3,
                                vertical: 4,
                              ),
                              child: Icon(
                                s <= previewRate
                                    ? Icons.star_rounded
                                    : Icons.star_outline_rounded,
                                size: 26,
                                color: s <= previewRate
                                    ? const Color(0xFFF5A623)
                                    : const Color(0xFFCBB6BA),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 16),
            const Text(
              '吐槽简评（可选）',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: BangumiTheme.onSakuraDark,
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _ctrl,
              maxLines: 5,
              maxLength: 380,
              decoration: const InputDecoration(
                hintText: '写下你的追番感想与吐槽（最多 380 字）…',
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(
            context,
            _CollectionReviewDraft(
              collectionType: _collectionType,
              rate: _rate,
              comment: _ctrl.text.trim(),
            ),
          ),
          child: const Text('保存评价'),
        ),
      ],
    );
  }
}

class _SubjectCommentCard extends StatelessWidget {
  const _SubjectCommentCard({required this.comment});

  final BangumiSubjectComment comment;

  @override
  Widget build(BuildContext context) {
    final statusBadge = BangumiTheme.collectionBadgeOf(comment.collectionType);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: const Color(0xFFFDFAFA),
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: BangumiTheme.divider),
      ),
      child: Padding(
        padding: const EdgeInsets.all(13),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                BangumiCommentAvatar(user: comment.user, size: 32),
                const SizedBox(width: 9),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        comment.user.displayName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (comment.updatedAt > 0)
                        Text(
                          formatBangumiUnixSeconds(comment.updatedAt),
                          style: const TextStyle(
                            fontSize: 11,
                            color: Color(0xFF8C787C),
                          ),
                        ),
                    ],
                  ),
                ),
                if (statusBadge != null) ...[
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: BangumiTheme.sakuraSoft,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      child: Text(
                        statusBadge.$3,
                        style: const TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: BangumiTheme.onSakuraDark,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                ],
                if (comment.rate > 0)
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFF4DC),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: const Color(0xFFF5D48F)),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.star_rounded,
                            size: 13,
                            color: Color(0xFFE69917),
                          ),
                          const SizedBox(width: 2),
                          Text(
                            '${comment.rate}',
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF8A5400),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 9),
            SelectionArea(
              child: BangumiBbcodeView(rawText: comment.comment, fontSize: 13),
            ),
          ],
        ),
      ),
    );
  }
}

class _SubjectReviewCard extends StatelessWidget {
  const _SubjectReviewCard({required this.review});

  final BangumiSubjectReview review;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xFFFDFAFA),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(13),
        side: const BorderSide(color: BangumiTheme.divider),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => ExternalUrlLauncher.openUrl(review.webUrl),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  BangumiCommentAvatar(user: review.user, size: 28),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      review.user.displayName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF5D4A4E),
                      ),
                    ),
                  ),
                  if (review.replyCount > 0) ...[
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: BangumiTheme.sakuraSoft,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        child: Text(
                          '+${review.replyCount} 回复',
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: BangumiTheme.primaryPink,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                  ],
                  if (review.updatedAt > 0)
                    Text(
                      formatBangumiUnixSeconds(review.updatedAt),
                      style: const TextStyle(
                        fontSize: 11,
                        color: Color(0xFF8C787C),
                      ),
                    ),
                  const SizedBox(width: 4),
                  const Icon(
                    Icons.open_in_new_rounded,
                    size: 14,
                    color: Color(0xFF9C878B),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                review.title,
                style: const TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w700,
                  color: BangumiTheme.onSakuraDark,
                ),
              ),
              if (review.summary.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  review.summary,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13,
                    height: 1.55,
                    color: Color(0xFF4A383C),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _SubjectTopicRow extends StatelessWidget {
  const _SubjectTopicRow({required this.topic});

  final BangumiSubjectTopic topic;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xFFFDFAFA),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(11),
        side: const BorderSide(color: BangumiTheme.divider),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => ExternalUrlLauncher.openUrl(topic.webUrl),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
          child: Row(
            children: [
              BangumiCommentAvatar(user: topic.creator, size: 28),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      topic.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${topic.creator.displayName}${topic.updatedAt > 0 ? '  ·  ${formatBangumiUnixSeconds(topic.updatedAt)}' : ''}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: Color(0xFF8C787C),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              DecoratedBox(
                decoration: BoxDecoration(
                  color: topic.replyCount > 0
                      ? BangumiTheme.sakuraSoft
                      : BangumiTheme.mutedCardBg,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  child: Text(
                    '+${topic.replyCount}',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: topic.replyCount > 0
                          ? BangumiTheme.primaryPink
                          : const Color(0xFF8C787C),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              const Icon(
                Icons.open_in_new_rounded,
                size: 14,
                color: Color(0xFF9C878B),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ManualProgressDialog extends StatefulWidget {
  const _ManualProgressDialog({
    required this.currentWatched,
    required this.total,
  });

  final int currentWatched;
  final int total;

  @override
  State<_ManualProgressDialog> createState() => _ManualProgressDialogState();
}

class _ManualProgressDialogState extends State<_ManualProgressDialog> {
  late final TextEditingController _textCtrl = TextEditingController(
    text: '${widget.currentWatched}',
  );

  @override
  void dispose() {
    _textCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('手动修改观看进度'),
      content: SizedBox(
        width: 340,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '输入已看集数（0 ~ ${widget.total} 话），将像 Bangumi 网页端一样自动批量点亮前 N 话为「看过」，并撤销超出集数。',
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(height: 1.5),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _textCtrl,
              autofocus: true,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: InputDecoration(
                labelText: '看到第几话',
                suffixText: '/ ${widget.total} 话',
              ),
              onSubmitted: (v) =>
                  Navigator.pop(context, int.tryParse(v.trim())),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () =>
              Navigator.pop(context, int.tryParse(_textCtrl.text.trim())),
          child: const Text('更新进度'),
        ),
      ],
    );
  }
}

class _DetailErrorBanner extends StatelessWidget {
  const _DetailErrorBanner({
    super.key,
    required this.message,
    required this.onRetry,
    this.compact = false,
  });

  final String message;
  final VoidCallback onRetry;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: BangumiTheme.sakuraSoft,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: BangumiTheme.sakuraBorder),
      ),
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 12 : 16,
          vertical: compact ? 8 : 10,
        ),
        child: Row(
          children: [
            Icon(
              Icons.cloud_off_rounded,
              size: compact ? 16 : 18,
              color: BangumiTheme.primaryPink,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                message,
                style: TextStyle(
                  fontSize: compact ? 12.5 : 13,
                  color: BangumiTheme.onSakuraDark,
                ),
              ),
            ),
            const SizedBox(width: 10),
            TextButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh_rounded, size: 15),
              label: const Text('重试'),
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({
    required this.title,
    required this.icon,
    required this.child,
    this.trailing,
  });

  final String title;
  final IconData icon;
  final Widget child;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 19, color: BangumiTheme.primaryPink),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    title,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                ?trailing,
              ],
            ),
            const SizedBox(height: 14),
            child,
          ],
        ),
      ),
    );
  }
}

class _LegendDot extends StatelessWidget {
  const _LegendDot({
    required this.color,
    required this.label,
    required this.filled,
  });

  final Color color;
  final String label;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 11,
          height: 11,
          decoration: BoxDecoration(
            color: filled ? color : Colors.transparent,
            borderRadius: BorderRadius.circular(3),
            border: Border.all(color: color),
          ),
        ),
        const SizedBox(width: 4),
        Text(
          label,
          style: const TextStyle(fontSize: 11.5, color: Color(0xFF6E5B5F)),
        ),
      ],
    );
  }
}

/// 单个 Bangumi 章节「点格子」按钮：右下角以精致小播放三角标识该集在本地已存在片源，
/// 底部附带本地播放进度微条。
class _EpisodeGridCell extends StatelessWidget {
  const _EpisodeGridCell({
    required this.episode,
    required this.localFile,
    required this.onTap,
  });

  final BangumiDetailedEpisode episode;
  final LocalMediaFile? localFile;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final status = episode.userStatus;
    final hasLocal = localFile != null;
    final progress = hasLocal ? LocalMediaProgress.of(localFile!) : null;
    final progressRatio = progress?.ratio;

    final (Color bg, Color fg, Color border) = switch (status) {
      BangumiEpisodeStatus.watched => (
        BangumiTheme.primaryPink,
        Colors.white,
        BangumiTheme.primaryPink,
      ),
      BangumiEpisodeStatus.wish => (
        BangumiTheme.sakuraContainer,
        BangumiTheme.onSakuraDark,
        BangumiTheme.brandPink,
      ),
      BangumiEpisodeStatus.dropped => (
        BangumiTheme.mutedCardBg,
        const Color(0xFF8C7B7E),
        BangumiTheme.divider,
      ),
      _ => (
        BangumiTheme.cardBg,
        const Color(0xFF2B2023),
        hasLocal ? BangumiTheme.sakuraBorder : BangumiTheme.divider,
      ),
    };

    final tooltipLines = <String>[
      '${episode.formattedCode} · ${episode.displayTitle}',
      if (episode.airdate.isNotEmpty) '首播：${episode.airdate}',
      '状态：${BangumiEpisodeStatus.labelOf(status)}',
      if (hasLocal) '本地已就绪：${localFile!.fileName}',
      if (progress != null && progress.hasStarted)
        '播放进度：${progress.summaryLabel}',
    ];

    return Tooltip(
      message: tooltipLines.join('\n'),
      child: Material(
        color: bg,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: BorderSide(color: border, width: hasLocal ? 1.3 : 1.0),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            width: 52,
            height: 42,
            child: Stack(
              children: [
                Center(
                  child: Text(
                    episode.formattedSort,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: fg,
                      decoration: status == BangumiEpisodeStatus.dropped
                          ? TextDecoration.lineThrough
                          : null,
                    ),
                  ),
                ),
                if (hasLocal)
                  Positioned(
                    right: 3,
                    bottom: progressRatio != null && progressRatio > 0
                        ? 4.5
                        : 2.5,
                    child: Icon(
                      Icons.play_arrow_rounded,
                      size: 12,
                      color: status == BangumiEpisodeStatus.watched
                          ? Colors.white
                          : BangumiTheme.primaryPink,
                    ),
                  ),
                if (progressRatio != null && progressRatio > 0)
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    height: 3.5,
                    child: ColoredBox(
                      color: status == BangumiEpisodeStatus.watched
                          ? Colors.white.withValues(alpha: 0.25)
                          : BangumiTheme.sakuraSoft,
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: FractionallySizedBox(
                          widthFactor: progressRatio,
                          heightFactor: 1.0,
                          child: ColoredBox(
                            color: progress!.isCompleted
                                ? (status == BangumiEpisodeStatus.watched
                                      ? Colors.white
                                      : const Color(0xFF369E68))
                                : (status == BangumiEpisodeStatus.watched
                                      ? Colors.white
                                      : BangumiTheme.primaryPink),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Bangumi 评分分布与收藏统计面板。
class _RatingBreakdownPanel extends StatelessWidget {
  const _RatingBreakdownPanel({
    required this.rating,
    required this.fallbackScore,
    required this.stats,
  });

  final BangumiRatingInfo? rating;
  final double? fallbackScore;
  final BangumiCollectionStats? stats;

  @override
  Widget build(BuildContext context) {
    final score = (rating != null && rating!.score > 0)
        ? rating!.score
        : (fallbackScore ?? 0.0);
    final totalVotes = rating?.total ?? 0;
    final rank = rating?.rank;
    final counts = rating?.counts ?? const <int, int>{};
    final maxBucket = counts.values.fold<int>(
      1,
      (prev, e) => e > prev ? e : prev,
    );

    return DecoratedBox(
      decoration: BoxDecoration(
        color: const Color(0xFFFAF4F5),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: BangumiTheme.divider),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  score > 0 ? score.toStringAsFixed(1) : '--',
                  style: const TextStyle(
                    fontSize: 30,
                    fontWeight: FontWeight.w800,
                    color: BangumiTheme.primaryPink,
                    height: 1.0,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (rank != null)
                        DecoratedBox(
                          decoration: BoxDecoration(
                            color: BangumiTheme.primaryPink,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 1.5,
                            ),
                            child: Text(
                              'Rank #$rank',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                      const SizedBox(height: 3),
                      Text(
                        totalVotes > 0 ? '$totalVotes 人评分' : 'Bangumi 评分',
                        style: TextStyle(
                          fontSize: 11,
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),

            if (counts.isNotEmpty && totalVotes > 0) ...[
              const SizedBox(height: 12),
              // 固定高度展示 10 → 1 评分分布柱状图，避免长简介展开时把右侧柱图拉长失真
              SizedBox(
                key: const ValueKey('rating_histogram_bars'),
                height: 84,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    for (var s = 10; s >= 1; s--)
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 1.5,
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              Expanded(
                                child: Align(
                                  alignment: Alignment.bottomCenter,
                                  child: FractionallySizedBox(
                                    heightFactor:
                                        ((counts[s] ?? 0) / maxBucket).clamp(
                                          0.06,
                                          1.0,
                                        ),
                                    child: DecoratedBox(
                                      decoration: BoxDecoration(
                                        color: BangumiTheme.brandPink,
                                        borderRadius: BorderRadius.circular(3),
                                      ),
                                      child: const SizedBox.expand(),
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                '$s',
                                style: const TextStyle(
                                  fontSize: 9.5,
                                  color: Color(0xFF7B676B),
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

            if (stats != null && stats!.totalCount > 0) ...[
              const SizedBox(height: 10),
              const Divider(height: 1),
              const SizedBox(height: 8),
              _CollectionStatsBars(stats: stats!),
            ],
          ],
        ),
      ),
    );
  }
}

/// 固定顺序的五态收藏横向占比图（想看 → 在看 → 看过 → 搁置 → 抛弃），
/// 按真实 0%~100% 占比绘制条长，不随人数或百分比重排。
class _CollectionStatsBars extends StatelessWidget {
  const _CollectionStatsBars({required this.stats});

  final BangumiCollectionStats stats;

  static String _formatCount(int count) {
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

  static String _formatPercent(int count, int total) {
    if (count <= 0 || total <= 0) return '0%';
    final pct = (count / total) * 100;
    if (pct < 1) return '<1%';
    return '${pct.round()}%';
  }

  @override
  Widget build(BuildContext context) {
    final total = stats.totalCount;
    final rows = <(String, int, Color)>[
      ('想看', stats.wish, const Color(0xFFC66A38)),
      ('在看', stats.doing, BangumiTheme.primaryPink),
      ('看过', stats.collect, const Color(0xFF287356)),
      ('搁置', stats.onHold, const Color(0xFF7A6B8C)),
      ('抛弃', stats.dropped, const Color(0xFF7D7175)),
    ];

    return Column(
      key: const ValueKey('collection_stats_bars'),
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < rows.length; i++) ...[
          if (i > 0) const SizedBox(height: 5),
          Builder(
            builder: (context) {
              final (label, count, color) = rows[i];
              final ratio = total > 0 ? (count / total).clamp(0.0, 1.0) : 0.0;
              final widthFactor = count > 0 ? ratio.clamp(0.025, 1.0) : 0.0;
              final pctText = _formatPercent(count, total);
              final exactPct = (ratio * 100).toStringAsFixed(1);

              return Tooltip(
                message: '$label：$count 人（$exactPct%）',
                waitDuration: const Duration(milliseconds: 250),
                child: Row(
                  children: [
                    SizedBox(
                      width: 26,
                      child: Text(
                        label,
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w500,
                          color: Color(0xFF5B4A4E),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: SizedBox(
                          height: 7,
                          child: DecoratedBox(
                            decoration: const BoxDecoration(
                              color: Color(0xFFEFE3E6),
                            ),
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: FractionallySizedBox(
                                widthFactor: widthFactor,
                                heightFactor: 1.0,
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: color,
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    SizedBox(
                      width: 29,
                      child: Text(
                        pctText,
                        textAlign: TextAlign.right,
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF241B1D),
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    SizedBox(
                      width: 34,
                      child: Text(
                        _formatCount(count),
                        textAlign: TextAlign.right,
                        style: const TextStyle(
                          fontSize: 10.5,
                          color: Color(0xFF7B676B),
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ],
      ],
    );
  }
}
