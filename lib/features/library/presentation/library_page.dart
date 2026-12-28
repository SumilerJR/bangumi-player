import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../../app/bangumi_theme.dart';
import '../../../app/bangumi_toast.dart';
import '../../../core/database/app_database.dart';
import '../../../core/network/bangumi_image_cache.dart';
import '../../../core/utils/external_url_launcher.dart';
import '../../bangumi/data/bangumi_collection_service.dart';
import '../../bangumi/domain/bangumi_models.dart';
import '../../bangumi/presentation/collection_providers.dart';
import '../../bangumi/presentation/subject_detail_page.dart';
import 'file_episode_binding_dialogs.dart';
import '../data/library_repository.dart';
import '../domain/episode_match.dart';
import '../domain/local_episode_counts.dart';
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

  Future<void> _runRescan() async {
    final msg = await ref.read(libraryControllerProvider.notifier).rescanAll();
    if (mounted && msg != null && msg.isNotEmpty) {
      BangumiToast.show(context, msg, type: BangumiToastType.info);
    }
  }

  Future<void> _runAutoScrape() async {
    final msg = await ref
        .read(libraryControllerProvider.notifier)
        .autoScrapeUnmatched();
    if (mounted && msg != null && msg.isNotEmpty) {
      BangumiToast.show(context, msg, type: BangumiToastType.success);
    }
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
            decoration: InputDecoration(
              labelText: '文件夹绝对路径',
              hintText: '例如：/Users/name/Movies/Anime（也可直接拖入或点击浏览）',
              border: const OutlineInputBorder(),
              suffixIcon: IconButton(
                tooltip: '浏览文件夹',
                icon: const Icon(Icons.folder_open_rounded),
                onPressed: () async {
                  final picked = await ExternalUrlLauncher.pickLocalDirectory();
                  if (picked != null) {
                    textController.text = picked;
                  }
                },
              ),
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
      final msg = await ref
          .read(libraryControllerProvider.notifier)
          .addAndScanFolder(path);
      if (mounted && msg != null && msg.isNotEmpty) {
        BangumiToast.show(context, msg, type: BangumiToastType.info);
      }
    }
  }

  void _openAnimeDetail(LibraryAnimeGroup group, {int? effectiveStatus}) {
    final subjectId = group.subject.bgmSubjectId;
    if (subjectId != null) {
      Navigator.of(context, rootNavigator: false).push(
        MaterialPageRoute<void>(
          builder: (_) => SubjectDetailPage(
            subjectId: subjectId,
            initialCollectionType: effectiveStatus,
            initialEpisodeViewMode: SubjectEpisodeViewMode.list,
            initialItem: AnimeCollection(
              subjectId: subjectId,
              title: group.displayTitle,
              originalTitle: group.subject.title,
              coverUrl: BangumiCoverUrl.upgradeToMedium(group.subject.coverUrl),
              watched: effectiveStatus == BangumiCollectionType.collect
                  ? (group.subject.totalEpisodes ?? group.episodes.length)
                  : group.syncedCount,
              total: group.subject.totalEpisodes ?? 0,
            ),
          ),
        ),
      );
      return;
    }

    // 兜底：若本地记录尚未携带 Bangumi ID，使用宽幅桌面弹窗展示完整文件名与进度条
    showDialog<void>(
      context: context,
      builder: (dialogCtx) => Dialog(
        insetPadding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 820, maxHeight: 680),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(22, 18, 16, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            group.displayTitle,
                            style: Theme.of(dialogCtx).textTheme.titleLarge,
                          ),
                          const SizedBox(height: 3),
                          Text(
                            LocalEpisodeCounts.fromFiles(
                              group.episodes,
                            ).formatBadgeLabel(),
                            style: Theme.of(dialogCtx).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: '关闭',
                      onPressed: () => Navigator.of(dialogCtx).pop(),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: ListView.separated(
                  itemCount: group.episodes.length,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (_, index) {
                    final ep = group.episodes[index];
                    return LocalEpisodeTile(
                      file: ep,
                      showPath: true,
                      trailing: IconButton(
                        tooltip: '修改或解除剧集关联',
                        icon: const Icon(Icons.edit_outlined, size: 18),
                        onPressed: () {
                          Navigator.of(dialogCtx).pop();
                          showSingleFileBindDialog(
                            context,
                            ref,
                            file: ep,
                            initialSubjectTitle: group.displayTitle,
                          );
                        },
                      ),
                      onTap: () {
                        Navigator.of(dialogCtx).pop();
                        context.push<void>('/player', extra: ep.filePath);
                      },
                    );
                  },
                ),
              ),
            ],
          ),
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
            tooltip: '自动刮削未关联视频（后台静默匹配）',
            onPressed: libraryAsync.asData?.value.isScanning == true
                ? null
                : _runAutoScrape,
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
            tooltip: '重新扫描硬盘并清理失效记录',
            onPressed: libraryAsync.asData?.value.isScanning == true
                ? null
                : _runRescan,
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
            final regularUnmatched = snapshot.unmatchedFiles
                .where((f) => !VideoGroup.isExtraMediaPath(f.filePath))
                .toList();
            final extraUnmatched = snapshot.unmatchedFiles
                .where((f) => VideoGroup.isExtraMediaPath(f.filePath))
                .toList();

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
                if (regularUnmatched.isNotEmpty && !viewState.isScanning)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      child: FilledButton.tonalIcon(
                        icon: const Icon(Icons.auto_fix_high_rounded),
                        label: const Text('自动刮削未关联视频'),
                        onPressed: _runAutoScrape,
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
                            final usable = (constraints.maxWidth - 40).clamp(
                              220.0,
                              4000.0,
                            );
                            final gap = usable < 600 ? 12.0 : 18.0;
                            final columns =
                                ((usable + gap) / (usable < 600 ? 132 : 186))
                                    .floor()
                                    .clamp(2, 10);
                            final tileWidth =
                                (usable - gap * (columns - 1)) / columns;
                            final visibleGroups = snapshot.animeGroups.where((
                              g,
                            ) {
                              final st = _effectiveStatusOf(g, syncedStatuses);
                              if (_statusFilter == null) return true;
                              if (_statusFilter == 0) return st == null;
                              return st == _statusFilter;
                            }).toList();

                            return CustomScrollView(
                              scrollCacheExtent: const ScrollCacheExtent.pixels(
                                500,
                              ),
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
                                              for (final (
                                                    int? code,
                                                    String label,
                                                  )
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
                                        delegate: SliverChildBuilderDelegate((
                                          context,
                                          index,
                                        ) {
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
                                            onTap: () => _openAnimeDetail(
                                              group,
                                              effectiveStatus: effectiveStatus,
                                            ),
                                          );
                                        }, childCount: visibleGroups.length),
                                      ),
                                    ),
                                ],
                                if (regularUnmatched.isNotEmpty) ...[
                                  SliverPadding(
                                    padding: const EdgeInsets.fromLTRB(
                                      20,
                                      24,
                                      20,
                                      10,
                                    ),
                                    sliver: SliverToBoxAdapter(
                                      child: Text(
                                        '本地视频（未关联 Bangumi 条目 · ${regularUnmatched.length}）',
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
                                      16,
                                    ),
                                    sliver: SliverToBoxAdapter(
                                      child: _DirectoryGroupedFilesList(
                                        files: regularUnmatched,
                                        rootFolders: snapshot.folders,
                                        initiallyExpandFolders: true,
                                        onPlay: (file) => context.push<void>(
                                          '/player',
                                          extra: file.filePath,
                                        ),
                                        onBind: (file) =>
                                            showSingleFileBindDialog(
                                              context,
                                              ref,
                                              file: file,
                                            ),
                                      ),
                                    ),
                                  ),
                                ],
                                if (extraUnmatched.isNotEmpty)
                                  SliverPadding(
                                    padding: const EdgeInsets.fromLTRB(
                                      20,
                                      16,
                                      20,
                                      24,
                                    ),
                                    sliver: SliverToBoxAdapter(
                                      child: Card(
                                        clipBehavior: Clip.antiAlias,
                                        child: ExpansionTile(
                                          initiallyExpanded: false,
                                          shape: const Border(),
                                          collapsedShape: const Border(),
                                          leading: const Icon(
                                            Icons.movie_filter_outlined,
                                            color: BangumiTheme.primaryPink,
                                          ),
                                          title: Text(
                                            '特典 / OP / ED（${extraUnmatched.length}）',
                                            style: const TextStyle(
                                              fontSize: 14.5,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                          subtitle: Text(
                                            '自动刮削默认跳过 BDRip 特典与无字幕 OP/ED，按目录分组展示，展开可直接播放或手动绑定',
                                            style: Theme.of(
                                              context,
                                            ).textTheme.bodySmall,
                                          ),
                                          children: [
                                            const Divider(height: 1),
                                            Padding(
                                              padding:
                                                  const EdgeInsets.fromLTRB(
                                                    12,
                                                    10,
                                                    12,
                                                    12,
                                                  ),
                                              child: _DirectoryGroupedFilesList(
                                                files: extraUnmatched,
                                                rootFolders: snapshot.folders,
                                                initiallyExpandFolders: true,
                                                nestedInCard: true,
                                                onPlay: (file) =>
                                                    context.push<void>(
                                                      '/player',
                                                      extra: file.filePath,
                                                    ),
                                                onBind: (file) =>
                                                    showSingleFileBindDialog(
                                                      context,
                                                      ref,
                                                      file: file,
                                                    ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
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

class _DirectoryGroupedFilesList extends StatelessWidget {
  const _DirectoryGroupedFilesList({
    required this.files,
    required this.rootFolders,
    required this.onPlay,
    required this.onBind,
    this.initiallyExpandFolders = true,
    this.nestedInCard = false,
  });

  final List<LocalMediaFile> files;
  final List<LibraryFolder> rootFolders;
  final ValueChanged<LocalMediaFile> onPlay;
  final ValueChanged<LocalMediaFile> onBind;
  final bool initiallyExpandFolders;
  final bool nestedInCard;

  String _formatBreadcrumb(String dirPath) {
    final normalized = p.normalize(dirPath);
    LibraryFolder? bestRoot;
    for (final root in rootFolders) {
      final rootNorm = p.normalize(root.path);
      if (p.equals(rootNorm, normalized) || p.isWithin(rootNorm, normalized)) {
        if (bestRoot == null || rootNorm.length > bestRoot.path.length) {
          bestRoot = root;
        }
      }
    }
    if (bestRoot != null) {
      final rel = p.relative(normalized, from: p.normalize(bestRoot.path));
      if (rel == '.' || rel.isEmpty) return bestRoot.name;
      final segments = p.split(rel);
      return [bestRoot.name, ...segments].join(' / ');
    }
    final parent = p.basename(p.dirname(normalized));
    final current = p.basename(normalized);
    if (parent.isEmpty || parent == '/' || parent == current) {
      return current.isEmpty ? normalized : current;
    }
    return '$parent / $current';
  }

  @override
  Widget build(BuildContext context) {
    final grouped = <String, List<LocalMediaFile>>{};
    for (final file in files) {
      final dir = p.normalize(p.dirname(file.filePath));
      grouped.putIfAbsent(dir, () => <LocalMediaFile>[]).add(file);
    }
    final entries = grouped.entries.toList()
      ..sort((a, b) => a.key.compareTo(b.key));
    for (final entry in entries) {
      entry.value.sort((a, b) => a.fileName.compareTo(b.fileName));
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var gIdx = 0; gIdx < entries.length; gIdx++) ...[
          if (gIdx > 0) const SizedBox(height: 10),
          _DirectoryGroupNode(
            dirPath: entries[gIdx].key,
            breadcrumb: _formatBreadcrumb(entries[gIdx].key),
            files: entries[gIdx].value,
            initiallyExpanded:
                initiallyExpandFolders &&
                (entries.length == 1 || !nestedInCard),
            nestedInCard: nestedInCard,
            onPlay: onPlay,
            onBind: onBind,
          ),
        ],
      ],
    );
  }
}

class _DirectoryGroupNode extends StatelessWidget {
  const _DirectoryGroupNode({
    required this.dirPath,
    required this.breadcrumb,
    required this.files,
    required this.initiallyExpanded,
    required this.nestedInCard,
    required this.onPlay,
    required this.onBind,
  });

  final String dirPath;
  final String breadcrumb;
  final List<LocalMediaFile> files;
  final bool initiallyExpanded;
  final bool nestedInCard;
  final ValueChanged<LocalMediaFile> onPlay;
  final ValueChanged<LocalMediaFile> onBind;

  @override
  Widget build(BuildContext context) {
    final content = ExpansionTile(
      initiallyExpanded: initiallyExpanded,
      shape: const Border(),
      collapsedShape: const Border(),
      tilePadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
      leading: const Icon(
        Icons.folder_outlined,
        size: 20,
        color: BangumiTheme.primaryPink,
      ),
      title: Row(
        children: [
          Expanded(
            child: Tooltip(
              message: dirPath,
              child: Text(
                breadcrumb,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(
              color: BangumiTheme.sakuraSoft,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: BangumiTheme.sakuraBorder),
            ),
            child: Text(
              '${files.length} 个文件',
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: BangumiTheme.onSakuraDark,
              ),
            ),
          ),
          const SizedBox(width: 4),
          IconButton(
            tooltip: '在文件管理器中打开目录',
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.folder_open_rounded, size: 17),
            onPressed: () => ExternalUrlLauncher.openLocalDirectory(dirPath),
          ),
        ],
      ),
      subtitle: Tooltip(
        message: dirPath,
        child: Text(
          dirPath,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(
            context,
          ).textTheme.bodySmall?.copyWith(fontSize: 11.5),
        ),
      ),
      children: [
        const Divider(height: 1),
        Padding(
          padding: const EdgeInsets.only(left: 20),
          child: DecoratedBox(
            decoration: const BoxDecoration(
              border: Border(
                left: BorderSide(color: BangumiTheme.sakuraBorder, width: 1.8),
              ),
            ),
            child: Column(
              children: [
                for (var i = 0; i < files.length; i++) ...[
                  if (i > 0) const Divider(height: 1, indent: 12),
                  LocalEpisodeTile(
                    file: files[i],
                    trailing: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                      ),
                      onPressed: () => onBind(files[i]),
                      icon: const Icon(Icons.link_rounded, size: 16),
                      label: const Text('绑定剧集'),
                    ),
                    onTap: () => onPlay(files[i]),
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );

    if (nestedInCard) {
      return Material(
        color: const Color(0xFFFDFAFA),
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: const BorderSide(color: BangumiTheme.divider),
        ),
        child: content,
      );
    }

    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: content,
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

  LocalMediaFile? _activeResumeEpisode() {
    LocalMediaFile? best;
    for (final ep in group.episodes) {
      final prog = LocalMediaProgress.of(ep);
      if (!prog.isInProgress) continue;
      if (best == null) {
        best = ep;
        continue;
      }
      final a = ep.lastPlayedAt;
      final b = best.lastPlayedAt;
      if (a != null && (b == null || a.isAfter(b))) {
        best = ep;
      }
    }
    return best;
  }

  @override
  Widget build(BuildContext context) {
    final cover = BangumiCoverUrl.upgradeToMedium(group.subject.coverUrl);
    final badge = BangumiTheme.collectionBadgeOf(effectiveCollectionType);
    final statusLabel = badge?.$3 ?? '已关联';
    final badgeColor = badge?.$1 ?? const Color(0xCC24181B);
    final badgeIcon = badge?.$2 ?? Icons.link_rounded;
    final resumeEp = _activeResumeEpisode();
    final resumeProg = resumeEp == null
        ? null
        : LocalMediaProgress.of(resumeEp);
    final resumeRatio = resumeProg?.ratio;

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
          color: badge != null
              ? BangumiTheme.sakuraBorder
              : BangumiTheme.divider,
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
                    child: BangumiCachedImage(url: cover, fallback: fallback),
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
                  if (resumeEp != null && resumeProg != null)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          DecoratedBox(
                            decoration: const BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [Color(0x001B1114), Color(0xB81B1114)],
                              ),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(8, 12, 8, 5),
                              child: Row(
                                children: [
                                  const Icon(
                                    Icons.play_arrow_rounded,
                                    size: 13,
                                    color: Colors.white,
                                  ),
                                  const SizedBox(width: 2),
                                  Expanded(
                                    child: Text(
                                      () {
                                        final epTag = LocalEpisodeCounts
                                            .formatShortEpisodeLabel(resumeEp);
                                        final pct = resumeProg.percent != null
                                            ? ' · ${resumeProg.percent}%'
                                            : '';
                                        return '${epTag ?? '观看中'}$pct';
                                      }(),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          if (resumeRatio != null && resumeRatio > 0)
                            SizedBox(
                              height: 3.5,
                              child: ColoredBox(
                                color: Colors.white.withValues(alpha: 0.28),
                                child: Align(
                                  alignment: Alignment.centerLeft,
                                  child: FractionallySizedBox(
                                    widthFactor: resumeRatio,
                                    heightFactor: 1.0,
                                    child: const ColoredBox(
                                      color: BangumiTheme.brandPink,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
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
                      '${LocalEpisodeCounts.fromFiles(group.episodes).formatBadgeLabel()} · 已点亮 ${group.syncedCount}',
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
