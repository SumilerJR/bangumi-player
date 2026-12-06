import 'dart:async';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:path/path.dart' as p;

import '../../danmaku/presentation/danmaku_overlay.dart';
import '../../danmaku/presentation/danmaku_search_dialog.dart';
import '../../danmaku/presentation/danmaku_settings_sheet.dart';
import 'player_controller.dart';
import 'player_controls_overlay.dart';

class PlayerPage extends ConsumerStatefulWidget {
  const PlayerPage({super.key, this.initialFilePath});

  final String? initialFilePath;

  @override
  ConsumerState<PlayerPage> createState() => _PlayerPageState();
}

class _PlayerPageState extends ConsumerState<PlayerPage> {
  final FocusNode _focusNode = FocusNode();
  Timer? _hideTimer;
  bool _controlsVisible = true;
  bool _isDragging = false;

  @override
  void initState() {
    super.initState();
    final path = widget.initialFilePath;
    if (path != null && path.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        ref.read(playerControllerProvider.notifier).openFile(path);
      });
    }
    _scheduleHideControls();
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    _focusNode.dispose();
    super.dispose();
  }

  void _showControlsTemporarily() {
    if (!_controlsVisible) {
      setState(() => _controlsVisible = true);
    }
    _scheduleHideControls();
  }

  void _scheduleHideControls() {
    _hideTimer?.cancel();
    _hideTimer = Timer(const Duration(seconds: 3), () {
      if (!mounted) return;
      final engine = ref.read(playerEngineProvider);
      if (engine.isPlaying) {
        setState(() => _controlsVisible = false);
      }
    });
  }

  Future<void> _handleDrop(DropDetails details) async {
    setState(() => _isDragging = false);
    final fileItem = details.items.whereType<DropFileItem>().firstOrNull;
    final path = fileItem?.localPath;
    if (path == null || path.isEmpty) return;

    if (!PlayerController.isSupportedVideoFile(path)) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('不支持的文件格式，请拖入 MKV / MP4 等视频文件')),
        );
      }
      return;
    }
    _showControlsTemporarily();
    await ref.read(playerControllerProvider.notifier).openFile(path);
  }

  void _openDanmakuSearch() {
    final fileName = ref.read(playerControllerProvider).fileName ?? '';
    final initialKeyword = p.basenameWithoutExtension(fileName);
    showDialog<void>(
      context: context,
      builder: (_) => DanmakuSearchDialog(initialKeyword: initialKeyword),
    );
  }

  void _openDanmakuSettings() {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (_) => const DanmakuSettingsSheet(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final engine = ref.watch(playerEngineProvider);
    final viewState = ref.watch(playerControllerProvider);
    final controller = ref.read(playerControllerProvider.notifier);

    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.space): () {
          _showControlsTemporarily();
          controller.togglePlayOrPause();
        },
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () {
          _showControlsTemporarily();
          controller.seekRelative(const Duration(seconds: -5));
        },
        const SingleActivator(LogicalKeyboardKey.arrowRight): () {
          _showControlsTemporarily();
          controller.seekRelative(const Duration(seconds: 5));
        },
        const SingleActivator(LogicalKeyboardKey.arrowUp): () {
          _showControlsTemporarily();
          controller.adjustVolume(5);
        },
        const SingleActivator(LogicalKeyboardKey.arrowDown): () {
          _showControlsTemporarily();
          controller.adjustVolume(-5);
        },
        const SingleActivator(LogicalKeyboardKey.escape): () {
          _showControlsTemporarily();
          controller.exitFullscreen();
        },
        const SingleActivator(LogicalKeyboardKey.keyF): () {
          _showControlsTemporarily();
          controller.toggleFullscreen();
        },
      },
      child: Focus(
        focusNode: _focusNode,
        autofocus: true,
        child: Scaffold(
          backgroundColor: Colors.black,
          body: DropTarget(
            acceptedKinds: const {DropItemKind.file},
            onEnter: (_) => setState(() => _isDragging = true),
            onLeave: () => setState(() => _isDragging = false),
            onDrop: _handleDrop,
            child: MouseRegion(
              onHover: (_) => _showControlsTemporarily(),
              cursor: _controlsVisible
                  ? SystemMouseCursors.basic
                  : SystemMouseCursors.none,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  _focusNode.requestFocus();
                  setState(() => _controlsVisible = !_controlsVisible);
                  if (_controlsVisible) {
                    _scheduleHideControls();
                  }
                },
                onDoubleTap: () {
                  _showControlsTemporarily();
                  controller.toggleFullscreen();
                },
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (viewState.filePath != null)
                      Video(
                        controller: engine.videoController,
                        controls: NoVideoControls,
                      )
                    else
                      const Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.movie_creation_outlined,
                              size: 56,
                              color: Colors.white38,
                            ),
                            SizedBox(height: 12),
                            Text(
                              '将本地番剧视频拖放到窗口即可开始播放',
                              style: TextStyle(color: Colors.white70),
                            ),
                          ],
                        ),
                      ),

                    // Canvas danmaku overlay synchronized with player state
                    if (viewState.filePath != null) const DanmakuOverlay(),

                    if (viewState.errorMessage != null)
                      Center(
                        child: Container(
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: Colors.black87,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            viewState.errorMessage!,
                            style: const TextStyle(color: Colors.redAccent),
                          ),
                        ),
                      ),

                    if (_isDragging)
                      Container(
                        color: Colors.blueAccent.withValues(alpha: 0.2),
                        child: const Center(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: Colors.black87,
                              borderRadius: BorderRadius.all(
                                Radius.circular(12),
                              ),
                            ),
                            child: Padding(
                              padding: EdgeInsets.symmetric(
                                horizontal: 24,
                                vertical: 16,
                              ),
                              child: Text(
                                '松开鼠标立即播放该视频',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 16,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),

                    PlayerControlsOverlay(
                      visible: _controlsVisible,
                      onUserInteraction: _showControlsTemporarily,
                      onOpenDanmakuSearch: _openDanmakuSearch,
                      onOpenDanmakuSettings: _openDanmakuSettings,
                      onBack: () async {
                        await controller.saveCurrentPlaybackPosition();
                        await controller.exitFullscreen();
                        if (context.mounted) {
                          context.go('/library');
                        }
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
