import 'package:desktop_drop/desktop_drop.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../player/presentation/player_controller.dart';

class LibraryPage extends StatefulWidget {
  const LibraryPage({super.key});

  @override
  State<LibraryPage> createState() => _LibraryPageState();
}

class _LibraryPageState extends State<LibraryPage> {
  bool _isDragging = false;

  void _handleDrop(DropDetails details) {
    setState(() => _isDragging = false);
    final fileItem = details.items.whereType<DropFileItem>().firstOrNull;
    final filePath = fileItem?.localPath;
    if (filePath == null || filePath.isEmpty) return;

    if (!PlayerController.isSupportedVideoFile(filePath)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('暂不支持该文件格式，请拖入 MKV / MP4 / MOV / WebM 等视频文件'),
        ),
      );
      return;
    }

    context.go('/player', extra: filePath);
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Bangumi Player'),
        actions: [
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
        acceptedKinds: const {DropItemKind.file},
        onEnter: (_) => setState(() => _isDragging = true),
        onLeave: () => setState(() => _isDragging = false),
        onDrop: _handleDrop,
        child: Center(
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            width: 560,
            padding: const EdgeInsets.symmetric(horizontal: 36, vertical: 48),
            decoration: BoxDecoration(
              color: _isDragging
                  ? colorScheme.primaryContainer.withValues(alpha: 0.35)
                  : colorScheme.surfaceContainerHighest.withValues(alpha: 0.35),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: _isDragging
                    ? colorScheme.primary
                    : colorScheme.outlineVariant,
                width: _isDragging ? 2 : 1,
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  _isDragging
                      ? Icons.file_download_done_rounded
                      : Icons.video_library_outlined,
                  size: 64,
                  color: _isDragging
                      ? colorScheme.primary
                      : colorScheme.onSurfaceVariant,
                ),
                const SizedBox(height: 20),
                Text(
                  _isDragging ? '松开鼠标立即硬解播放' : '将本地番剧视频拖到这里即刻播放',
                  style: Theme.of(context).textTheme.titleLarge,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 10),
                Text(
                  '支持 10-bit HEVC MKV、MP4 及内封 / 外挂 ASS 特效字幕\n'
                  '快捷键：空格暂停 · 左右快进退 · 上下调音量 · F 全屏',
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
