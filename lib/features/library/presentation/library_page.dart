import 'dart:io';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/database/app_database.dart';
import '../../bangumi/domain/bangumi_models.dart';
import '../../player/presentation/player_controller.dart';
import '../data/library_repository.dart';
import 'library_controller.dart';

class LibraryPage extends ConsumerStatefulWidget {
  const LibraryPage({super.key});

  @override
  ConsumerState<LibraryPage> createState() => _LibraryPageState();
}

class _LibraryPageState extends ConsumerState<LibraryPage> {
  bool _isDragging = false;

  Future<void> _handleDrop(DropDetails details) async {
    setState(() => _isDragging = false);

    // 1. Check if a folder was dropped -> add & scan into library
    final dirItem = details.items.whereType<DropDirectoryItem>().firstOrNull;
    final dirPath = dirItem?.localPath;
    if (dirPath != null && dirPath.isNotEmpty) {
      await ref
          .read(libraryControllerProvider.notifier)
          .addAndScanFolder(dirPath);
      return;
    }

    // 2. Otherwise check if a video file was dropped -> play immediately
    final fileItem = details.items.whereType<DropFileItem>().firstOrNull;
    final filePath = fileItem?.localPath;
    if (filePath == null || filePath.isEmpty) return;

    if (Directory(filePath).existsSync()) {
      await ref
          .read(libraryControllerProvider.notifier)
          .addAndScanFolder(filePath);
      return;
    }

    if (!PlayerController.isSupportedVideoFile(filePath)) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('请拖入本地番剧视频（MKV / MP4 等）或番剧文件夹'),
          ),
        );
      }
      return;
    }

    if (mounted) {
      context.go('/player', extra: filePath);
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
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('路径不存在，请检查文件夹路径是否正确')),
          );
        }
        return;
      }
      await ref
          .read(libraryControllerProvider.notifier)
          .addAndScanFolder(path);
    }
  }

  void _showEpisodesModal(LibraryAnimeGroup group) {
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
                          'Bangumi 状态：${BangumiCollectionType.labelOf(group.subject.collectionType)} · 本地 ${group.episodes.length} 集',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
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
                  return _EpisodeListTile(
                    file: ep,
                    onTap: () {
                      Navigator.of(context).pop();
                      this.context.go('/player', extra: ep.filePath);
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
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Bangumi Player'),
        actions: [
          IconButton(
            icon: const Icon(Icons.create_new_folder_outlined),
            tooltip: '添加本地番剧文件夹',
            onPressed: _showAddFolderDialog,
          ),
          IconButton(
            icon: const Icon(Icons.refresh_rounded),
            tooltip: '重新扫描媒体库',
            onPressed: libraryAsync.asData?.value.isScanning == true
                ? null
                : () =>
                    ref.read(libraryControllerProvider.notifier).rescanAll(),
          ),
          IconButton(
            icon: const Icon(Icons.play_circle_outline_rounded),
            tooltip: '进入播放页',
            onPressed: () => context.go('/player'),
          ),
          IconButton(
            icon: const Icon(Icons.settings_outlined),
            tooltip: '设置',
            onPressed: () => context.go('/settings'),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: DropTarget(
        acceptedKinds: const {DropItemKind.file, DropItemKind.directory},
        onEnter: (_) => setState(() => _isDragging = true),
        onLeave: () => setState(() => _isDragging = false),
        onDrop: _handleDrop,
        child: Stack(
          children: [
            libraryAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (err, _) => Center(child: Text('加载媒体库失败：$err')),
              data: (viewState) {
                final snapshot = viewState.snapshot;
                final isEmpty = snapshot.animeGroups.isEmpty &&
                    snapshot.unmatchedFiles.isEmpty;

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
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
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
                                        .read(
                                          libraryControllerProvider.notifier,
                                        )
                                        .removeFolder(f.id),
                                  ),
                                )
                                .toList(),
                          ),
                        ),
                      ),
                    Expanded(
                      child: isEmpty
                          ? _EmptyDropZone(
                              isDragging: _isDragging,
                              onAddFolder: _showAddFolderDialog,
                            )
                          : CustomScrollView(
                              slivers: [
                                if (snapshot.animeGroups.isNotEmpty) ...[
                                  SliverPadding(
                                    padding: const EdgeInsets.fromLTRB(
                                      20,
                                      16,
                                      20,
                                      8,
                                    ),
                                    sliver: SliverToBoxAdapter(
                                      child: Text(
                                        '番剧海报墙（${snapshot.animeGroups.length}）',
                                        style: Theme.of(context)
                                            .textTheme
                                            .titleMedium,
                                      ),
                                    ),
                                  ),
                                  SliverPadding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 20,
                                    ),
                                    sliver: SliverGrid(
                                      gridDelegate:
                                          const SliverGridDelegateWithMaxCrossAxisExtent(
                                        maxCrossAxisExtent: 200,
                                        childAspectRatio: 0.66,
                                        crossAxisSpacing: 16,
                                        mainAxisSpacing: 16,
                                      ),
                                      delegate: SliverChildBuilderDelegate(
                                        (context, index) {
                                          final group =
                                              snapshot.animeGroups[index];
                                          return _AnimePosterCard(
                                            group: group,
                                            onTap: () =>
                                                _showEpisodesModal(group),
                                          );
                                        },
                                        childCount: snapshot.animeGroups.length,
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
                                        style: Theme.of(context)
                                            .textTheme
                                            .titleMedium,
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
                                        final file =
                                            snapshot.unmatchedFiles[index];
                                        return _EpisodeListTile(
                                          file: file,
                                          onTap: () => context.go(
                                            '/player',
                                            extra: file.filePath,
                                          ),
                                        );
                                      },
                                    ),
                                  ),
                                ],
                              ],
                            ),
                    ),
                  ],
                );
              },
            ),
            if (_isDragging)
              IgnorePointer(
                child: Container(
                  color: colorScheme.primary.withValues(alpha: 0.16),
                  child: const Center(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: Colors.black87,
                        borderRadius: BorderRadius.all(Radius.circular(14)),
                      ),
                      child: Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: 28,
                          vertical: 18,
                        ),
                        child: Text(
                          '松开鼠标：视频将直接播放 · 文件夹将扫描入库',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _EmptyDropZone extends StatelessWidget {
  const _EmptyDropZone({
    required this.isDragging,
    required this.onAddFolder,
  });

  final bool isDragging;
  final VoidCallback onAddFolder;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Center(
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        width: 580,
        padding: const EdgeInsets.symmetric(horizontal: 36, vertical: 44),
        decoration: BoxDecoration(
          color: isDragging
              ? colorScheme.primaryContainer.withValues(alpha: 0.35)
              : colorScheme.surfaceContainerHighest.withValues(alpha: 0.35),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color:
                isDragging ? colorScheme.primary : colorScheme.outlineVariant,
            width: isDragging ? 2 : 1,
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              isDragging
                  ? Icons.file_download_done_rounded
                  : Icons.video_library_outlined,
              size: 64,
              color: isDragging
                  ? colorScheme.primary
                  : colorScheme.onSurfaceVariant,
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
              'Bangumi 优先只读少写：仅对「在看」番剧自动点亮已看单集',
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: onAddFolder,
              icon: const Icon(Icons.create_new_folder_outlined),
              label: const Text('添加本地番剧文件夹'),
            ),
          ],
        ),
      ),
    );
  }
}

class _AnimePosterCard extends StatelessWidget {
  const _AnimePosterCard({
    required this.group,
    required this.onTap,
  });

  final LibraryAnimeGroup group;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cover = group.subject.coverUrl;
    final statusLabel =
        BangumiCollectionType.labelOf(group.subject.collectionType);
    final isWatching =
        group.subject.collectionType == BangumiCollectionType.doing;

    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (cover != null && cover.isNotEmpty)
                    Image.network(
                      cover,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => const Center(
                        child: Icon(Icons.movie_outlined, size: 40),
                      ),
                    )
                  else
                    const Center(
                      child: Icon(Icons.movie_outlined, size: 40),
                    ),
                  Positioned(
                    top: 8,
                    left: 8,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: isWatching
                            ? Theme.of(context).colorScheme.primary
                            : Colors.black87,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        statusLabel,
                        style: TextStyle(
                          color: isWatching ? Colors.black : Colors.white,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    group.displayTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 13,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '本地 ${group.episodes.length} 集 · 已点亮 ${group.syncedCount}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EpisodeListTile extends StatelessWidget {
  const _EpisodeListTile({
    required this.file,
    required this.onTap,
  });

  final LocalMediaFile file;
  final VoidCallback onTap;

  String _formatMs(int ms) {
    final totalSec = ms ~/ 1000;
    final m = (totalSec ~/ 60).toString().padLeft(2, '0');
    final s = (totalSec % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final epLabel = file.episodeSort != null
        ? 'EP ${file.episodeSort!.truncateToDouble() == file.episodeSort ? file.episodeSort!.toInt() : file.episodeSort}'
        : null;
    final resumeLabel =
        file.lastPositionMs > 3000 ? '上次看到 ${_formatMs(file.lastPositionMs)}' : null;

    return ListTile(
      leading: Icon(
        file.bgmSynced
            ? Icons.check_circle_rounded
            : Icons.play_circle_outline_rounded,
        color: file.bgmSynced
            ? Colors.greenAccent
            : Theme.of(context).colorScheme.onSurfaceVariant,
      ),
      title: Text(
        file.fileName,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(
        [
          ?epLabel,
          ?resumeLabel,
          if (file.bgmSynced) 'Bangumi 已点格子',
        ].join(' · '),
      ),
      onTap: onTap,
    );
  }
}
