import 'dart:io';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../../app/bangumi_toast.dart';
import '../../player/presentation/player_controller.dart';
import 'library_controller.dart';

/// 首页和本地媒体库共用拖放规则，每页仅注册一个原生拖放区域。
class LibraryDropTarget extends ConsumerStatefulWidget {
  const LibraryDropTarget({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<LibraryDropTarget> createState() => _LibraryDropTargetState();
}

class _LibraryDropTargetState extends ConsumerState<LibraryDropTarget> {
  bool _isDragging = false;

  Future<void> _handleDrop(DropDetails details) async {
    setState(() => _isDragging = false);

    // 保留混合拖放时文件夹优先的行为，只消费系统提供的本地路径。
    final directory = details.items.whereType<DropDirectoryItem>().firstOrNull;
    final file = details.items.whereType<DropFileItem>().firstOrNull;
    final path = directory?.localPath ?? file?.localPath;
    if (path == null || !p.isAbsolute(path) || path.contains('\u0000')) {
      _showMessage('请拖入本地视频或文件夹');
      return;
    }

    // 部分平台将文件夹作为普通文件上报，按实际路径再判断一次。
    if (Directory(path).existsSync()) {
      final controller = ref.read(libraryControllerProvider.notifier);
      if (GoRouterState.of(context).uri.path != '/library') {
        context.go('/library');
      }
      await controller.addAndScanFolder(path);
      return;
    }
    if (directory?.localPath != null) {
      _showMessage('文件夹不存在或无法访问');
      return;
    }
    if (!PlayerController.isSupportedVideoFile(path)) {
      _showMessage('请拖入本地番剧视频（MKV / MP4 等）或番剧文件夹');
      return;
    }

    // 播放器关闭后应回到拖入视频的页面，并保留原有滚动位置。
    context.push<void>('/player', extra: path);
  }

  void _showMessage(String message) {
    BangumiToast.show(
      context,
      message,
      type: BangumiToastType.warning,
    );
  }

  @override
  Widget build(BuildContext context) {
    return DropTarget(
      acceptedKinds: const {DropItemKind.file, DropItemKind.directory},
      onEnter: (_) => setState(() => _isDragging = true),
      onLeave: () => setState(() => _isDragging = false),
      onDrop: _handleDrop,
      child: Stack(
        fit: StackFit.expand,
        children: [
          widget.child,
          if (_isDragging)
            IgnorePointer(
              child: ColoredBox(
                color: Theme.of(
                  context,
                ).colorScheme.primary.withValues(alpha: 0.16),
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
                        '松开鼠标，视频将直接播放，文件夹将扫描入库',
                        textAlign: TextAlign.center,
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
    );
  }
}
