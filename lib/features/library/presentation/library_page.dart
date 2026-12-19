import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/bangumi_theme.dart';
import '../../../app/bangumi_toast.dart';
import '../../bangumi/data/bangumi_collection_service.dart';
import '../../bangumi/domain/bangumi_models.dart';
import '../../bangumi/presentation/collection_providers.dart';
import '../../bangumi/presentation/subject_detail_page.dart';
import 'binding_dialog.dart';
import '../data/library_repository.dart';
import 'library_controller.dart';
import 'library_drop_target.dart';
import 'local_episode_tile.dart';

class LibraryPage extends ConsumerStatefulWidget {
  const LibraryPage({super.key});

  @override
  ConsumerState<LibraryPage> createState() => _LibraryPageState();
}

class _LibraryPageState extends ConsumerState<LibraryPage> {
  /// `null` = 全部；`1..5` = 对应 Bangumi 五类收藏状态；`0` = 仅已关联未标记收藏状态。
  int? _statusFilter;

  int? _effectiveStatusOf(
    LibraryAnimeGroup group,
    Map<int, int> syncedStatusMap,
  ) {
    final bgmId = group.subject.bgmSubjectId;
    if (bgmId != null && syncedStatusMap.containsKey(bgmId)) {
      return syncedStatusMap[bgmId];
    }
    return group.subject.collectionType;
  }
  Future<void> _showAddFolderDialog() async {
    final textController = TextEditingController();
    final path = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('添加本地番剧文件夹'),
        content: SizedBox(
          width: 480,
          child: TextField(
            controller: textController,
            autofocus: true,
            decoration: const InputDecoration(
              labelText: '文件夹绝对路径',
              hintText: '例如：/Users/name/Movies/Anime（也可直接把文件夹拖进窗口）',
              border: OutlineInputBorder(),
            ),
            onSubmitted: (v) => Navigator.of(context).pop(v.trim()),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.of(context).pop(textController.text.trim()),
            child: const Text('添加并扫描'),
          ),
        ],
      ),
    );
    textController.dispose();

    if (path != null && path.isNotEmpty) {
      if (!Directory(path).existsSync()) {
        if (mounted) {
          BangumiToast.show(
            context,
            '路径不存在，请检查文件夹路径是否正确',
            type: BangumiToastType.warning,
          );
        }
        return;
      }
      await ref.read(libraryControllerProvider.notifier).addAndScanFolder(path);
    }
  }

  void _showEpisodesModal(LibraryAnimeGroup group, {int? effectiveStatus}) {
    final statusText = effectiveStatus != null
        ? BangumiCollectionType.labelOf(effectiveStatus)
        : group.statusLabel;
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.6,
        maxChildSize: 0.85,
        builder: (context, scrollController) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 4, 24, 12),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          group.displayTitle,
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Bangumi · $statusText · 本地 ${group.episodes.length} 集',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  if (group.subject.bgmSubjectId != null)
                    FilledButton.tonalIcon(
                      onPressed: () {
                        final subjectId = group.subject.bgmSubjectId!;
                        final outerNav = Navigator.of(
                          this.context,
                          rootNavigator: false,
                        );
                        Navigator.of(context).pop();
                        outerNav.push(
                          MaterialPageRoute<void>(
                            builder: (_) => SubjectDetailPage(
                              subjectId: subjectId,
                              initialCollectionType: effectiveStatus,
                              initialItem: AnimeCollection(
                                subjectId: subjectId,
                                title: group.displayTitle,
                                originalTitle: group.subject.title,
                                coverUrl: BangumiCoverUrl.upgradeCachedToHd(
                                  group.subject.coverUrl,
                                ),
                                watched: effectiveStatus ==
                                        BangumiCollectionType.collect
                                    ? (group.subject.totalEpisodes ??
                                        group.episodes.length)
                                    : group.syncedCount,
                                total: group.subject.totalEpisodes ?? 0,
                              ),
                            ),
                          ),
                        );
                      },
                      icon: const Icon(Icons.info_outline_rounded, size: 17),
                      label: const Text('番剧详情与点格子'),
                    ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: ListView.separated(
                controller: scrollController,
                itemCount: group.episodes.length,
                separatorBuilder: (_, _) => const Divider(height: 1),
                itemBuilder: (context, index) {
                  final ep = group.episodes[index];
                  return LocalEpisodeTile(
                    file: ep,
                    onTap: () {
                      Navigator.of(context).pop();
                      this.context.push<void>('/player', extra: ep.filePath);
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final libraryAsync = ref.watch(libraryControllerProvider);
    final syncedStatuses =
        ref.watch(accountAllCollectionsSyncProvider).asData?.value ??
        const <int, int>{};
    final colorScheme = Theme.of(context).colorScheme;
    // 仅在用户发起的扫描结束时弹出一次预览，进入页面不触发在线检索。
    ref.listen(libraryControllerProvider, (previous, next) {
      final result = next.asData?.value;
      if (previous?.asData?.value.isScanning != true ||
          result == null ||
          result.isScanning ||
          result.scanStatus != null) {
        return;
      }
      final groups = result.snapshot.pending;
      if (groups.isEmpty) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && ModalRoute.of(context)?.isCurrent == true) {
          showBindingDialog(context, ref, groups: groups);
        }
      });
    });

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          '本地媒体库',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.auto_fix_high_rounded),
            tooltip: '自动刮削',
            onPressed: libraryAsync.asData?.value.isScanning == true
                ? null
                : () => showBindingDialog(
                    context,
                    ref,
                    groups: libraryAsync.asData?.value.snapshot.pending,
                  ),
          ),
          IconButton(
            icon: const Icon(Icons.create_new_folder_outlined),
            tooltip: '添加本地番剧文件夹',
            onPressed: libraryAsync.asData?.value.isScanning == true
                ? null
                : _showAddFolderDialog,
          ),
          IconButton(
            icon: const Icon(Icons.refresh_rounded),
            tooltip: '重新扫描媒体库',
            onPressed: libraryAsync.asData?.value.isScanning == true
                ? null
                : () =>
                      ref.read(libraryControllerProvider.notifier).rescanAll(),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: LibraryDropTarget(
        child: libraryAsync.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (err, _) => Center(child: Text('加载媒体库失败：$err')),
          data: (viewState) {
            final snapshot = viewState.snapshot;
            final isEmpty =
                snapshot.animeGroups.isEmpty && snapshot.unmatchedFiles.isEmpty;

            return Column(
              children: [
                if (viewState.isScanning || viewState.scanStatus != null)
                  Material(
                    color: colorScheme.surfaceContainerHighest,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 8,
                      ),
                      child: Row(
                        children: [
                          if (viewState.isScanning) ...[
                            const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                            const SizedBox(width: 12),
                          ],
                          Expanded(
                            child: Text(
                              viewState.scanStatus ?? '',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                if (snapshot.unmatchedFiles.isNotEmpty && !viewState.isScanning)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      child: FilledButton.tonalIcon(
                        icon: const Icon(Icons.auto_fix_high_rounded),
                        label: const Text('自动刮削未关联视频'),
                        onPressed: () => showBindingDialog(
                          context,
                          ref,
                          groups: snapshot.pending,
                        ),
                      ),
                    ),
                  ),
                if (snapshot.folders.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
                    child: SizedBox(
                      width: double.infinity,
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: snapshot.folders
                            .map(
                              (f) => InputChip(
                                avatar: const Icon(
                                  Icons.folder_outlined,
                                  size: 16,
                                ),
                                label: Text(f.name),
                                tooltip: f.path,
                                onDeleted: () => ref
                                    .read(libraryControllerProvider.notifier)
                                    .removeFolder(f.id),
                              ),
                            )
                            .toList(),
                      ),
                    ),
                  ),
                Expanded(
                  child: isEmpty
                      ? _EmptyDropZone(onAddFolder: _showAddFolderDialog)
                      : LayoutBuilder(
                          builder: (context, constraints) {
                            final usable =
                                (constraints.maxWidth - 40).clamp(220.0, 4000.0);
                            final gap = usable < 600 ? 12.0 : 18.0;
                            final columns = ((usable + gap) /
                                    (usable < 600 ? 132 : 186))
                                .floor()
                                .clamp(2, 10);
                            final tileWidth =
                                (usable - gap * (columns - 1)) / columns;
                            final visibleGroups = snapshot.animeGroups
                                .where((g) {
                                  final st = _effectiveStatusOf(
                                    g,
                                    syncedStatuses,
                                  );
                                  if (_statusFilter == null) return true;
                                  if (_statusFilter == 0) return st == null;
                                  return st == _statusFilter;
                                })
                                .toList();

                            return CustomScrollView(
                              slivers: [
                                if (snapshot.animeGroups.isNotEmpty) ...[
                                  SliverPadding(
                                    padding: const EdgeInsets.fromLTRB(
                                      20,
                                      16,
                                      20,
                                      10,
                                    ),
                                    sliver: SliverToBoxAdapter(
                                      child: Wrap(
                                        spacing: 8,
                                        runSpacing: 8,
                                        alignment: WrapAlignment.spaceBetween,
                                        crossAxisAlignment:
                                            WrapCrossAlignment.center,
                                        children: [
                                          Text(
                                            '番剧海报墙（${visibleGroups.length} / ${snapshot.animeGroups.length}）',
                                            style: Theme.of(
                                              context,
                                            ).textTheme.titleMedium,
                                          ),
                                          Wrap(
                                            spacing: 6,
                                            runSpacing: 6,
                                            children: [
                                              for (final (int? code, String label)
                                                  in const [
                                                    (null, '全部'),
                                                    (
                                                      BangumiCollectionType
                                                          .doing,
                                                      '在看',
                                                    ),
                                                    (
                                                      BangumiCollectionType
                                                          .wish,
                                                      '想看',
                                                    ),
                                                    (
                                                      BangumiCollectionType
                                                          .collect,
                                                      '看过',
                                                    ),
                                                    (
                                                      BangumiCollectionType
                                                          .onHold,
                                                      '搁置',
                                                    ),
                                                    (
                                                      BangumiCollectionType
                                                          .dropped,
                                                      '抛弃',
                                                    ),
                                                    (0, '未标记'),
                                                  ])
                                                ChoiceChip(
                                                  label: Text(label),
                                                  selected:
                                                      _statusFilter == code,
                                                  showCheckmark: false,
                                                  visualDensity:
                                                      VisualDensity.compact,
                                                  onSelected: (_) => setState(
                                                    () => _statusFilter = code,
                                                  ),
                                                ),
                                            ],
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                  if (visibleGroups.isEmpty)
                                    SliverPadding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 20,
                                        vertical: 28,
                                      ),
                                      sliver: SliverToBoxAdapter(
                                        child: Center(
                                          child: TextButton(
                                            onPressed: () => setState(
                                              () => _statusFilter = null,
                                            ),
                                            child: const Text(
                                              '当前状态下暂无本地番剧，点击显示全部',
                                            ),
                                          ),
                                        ),
                                      ),
                                    )
                                  else
                                    SliverPadding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 20,
                                      ),
                                      sliver: SliverGrid(
                                        gridDelegate:
                                            SliverGridDelegateWithFixedCrossAxisCount(
                                              crossAxisCount: columns,
                                              crossAxisSpacing: gap,
                                              mainAxisSpacing: gap,
                                              mainAxisExtent:
                                                  tileWidth * 1.42 + 74,
                                            ),
                                        delegate: SliverChildBuilderDelegate(
                                          (context, index) {
                                            final group = visibleGroups[index];
                                            final effectiveStatus =
                                                _effectiveStatusOf(
                                                  group,
                                                  syncedStatuses,
                                                );
                                            return _AnimePosterCard(
                                              group: group,
                                              effectiveCollectionType:
                                                  effectiveStatus,
                                              onTap: () => _showEpisodesModal(
                                                group,
                                                effectiveStatus:
                                                    effectiveStatus,
                                              ),
                                            );
                                          },
                                          childCount: visibleGroups.length,
                                        ),
                                      ),
                                    ),
                                ],
                            if (snapshot.unmatchedFiles.isNotEmpty) ...[
                              SliverPadding(
                                padding: const EdgeInsets.fromLTRB(
                                  20,
                                  24,
                                  20,
                                  8,
                                ),
                                sliver: SliverToBoxAdapter(
                                  child: Text(
                                    '本地视频（未关联 Bangumi 条目 · ${snapshot.unmatchedFiles.length}）',
                                    style: Theme.of(
                                      context,
                                    ).textTheme.titleMedium,
                                  ),
                                ),
                              ),
                              SliverPadding(
                                padding: const EdgeInsets.fromLTRB(
                                  20,
                                  0,
                                  20,
                                  24,
                                ),
                                sliver: SliverList.separated(
                                  itemCount: snapshot.unmatchedFiles.length,
                                  separatorBuilder: (_, _) =>
                                      const Divider(height: 1),
                                  itemBuilder: (context, index) {
                                    final file = snapshot.unmatchedFiles[index];
                                    return LocalEpisodeTile(
                                      file: file,
                                      onTap: () => context.push<void>(
                                        '/player',
                                        extra: file.filePath,
                                      ),
                                    );
                                  },
                                ),
                              ),
                            ],
                            ],
                          );
                        },
                      ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _EmptyDropZone extends StatelessWidget {
  const _EmptyDropZone({required this.onAddFolder});

  final VoidCallback onAddFolder;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Container(
          width: 580,
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
          decoration: BoxDecoration(
            color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.35),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: colorScheme.outlineVariant),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.video_library_outlined,
                size: 64,
                color: colorScheme.onSurfaceVariant,
              ),
              const SizedBox(height: 20),
              Text(
                '拖入单个视频即播，或拖入番剧文件夹生成海报墙',
                style: Theme.of(context).textTheme.titleLarge,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 10),
              Text(
                '支持 10-bit HEVC MKV、MP4 及内封 / 外挂 ASS 特效字幕\n'
                '仅对 Bangumi「在看」的番剧自动点亮已看单集',
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 24),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: FilledButton.icon(
                  onPressed: onAddFolder,
                  icon: const Icon(Icons.create_new_folder_outlined),
                  label: const Text('添加本地番剧文件夹'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AnimePosterCard extends StatelessWidget {
  const _AnimePosterCard({
    required this.group,
    required this.effectiveCollectionType,
    required this.onTap,
  });

  final LibraryAnimeGroup group;
  final int? effectiveCollectionType;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cover = BangumiCoverUrl.upgradeCachedToHd(group.subject.coverUrl);
    final badge = BangumiTheme.collectionBadgeOf(effectiveCollectionType);
    final statusLabel = badge?.$3 ?? '已关联';
    final badgeColor = badge?.$1 ?? const Color(0xCC24181B);
    final badgeIcon = badge?.$2 ?? Icons.link_rounded;

    const fallback = ColoredBox(
      color: BangumiTheme.posterFallbackBg,
      child: Center(
        child: Icon(
          Icons.movie_outlined,
          size: 40,
          color: BangumiTheme.posterFallbackIcon,
        ),
      ),
    );

    return Material(
      color: BangumiTheme.cardBg,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: badge != null ? BangumiTheme.sakuraBorder : BangumiTheme.divider,
        ),
      ),
      child: InkWell(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ClipRRect(
                    borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(15),
                    ),
                    child: (cover != null && cover.isNotEmpty)
                        ? Image.network(
                            cover,
                            fit: BoxFit.cover,
                            excludeFromSemantics: true,
                            frameBuilder: (_, child, frame, _) =>
                                frame == null ? fallback : child,
                            errorBuilder: (_, _, _) => fallback,
                          )
                        : fallback,
                  ),
                  Positioned(
                    top: 8,
                    left: 8,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: badgeColor,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(badgeIcon, size: 12.5, color: Colors.white),
                            const SizedBox(width: 3.5),
                            Text(
                              statusLabel,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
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
              height: 74,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(10, 9, 10, 9),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Text(
                        group.displayTitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 14,
                          height: 1.3,
                        ),
                      ),
                    ),
                    Text(
                      '本地 ${group.episodes.length} 集 · 已点亮 ${group.syncedCount}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
