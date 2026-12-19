import 'dart:async';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:path/path.dart' as p;

import '../../../app/bangumi_theme.dart';
import '../../../app/bangumi_toast.dart';
import '../../../core/database/app_database.dart';
import '../../danmaku/data/danmaku_repository.dart';
import '../../danmaku/presentation/danmaku_controller.dart';
import '../../danmaku/presentation/danmaku_overlay.dart';
import '../../danmaku/presentation/danmaku_search_dialog.dart';
import '../../danmaku/presentation/danmaku_settings_sheet.dart';
import 'player_controller.dart';
import 'player_controls_overlay.dart';

enum _SideTab {
  danmaku('弹幕源'),
  episodes('选集');

  const _SideTab(this.label);
  final String label;
}

class PlayerPage extends ConsumerStatefulWidget {
  const PlayerPage({super.key, this.initialFilePath});

  final String? initialFilePath;

  @override
  ConsumerState<PlayerPage> createState() => _PlayerPageState();
}

class _PlayerPageState extends ConsumerState<PlayerPage> {
  final FocusNode _focusNode = FocusNode();
  Timer? _hideTimer;
  bool _controlsVisible = false;
  bool _isPointerInsideStage = false;
  bool _isDragging = false;
  bool _showSideWorkbench = true;
  _SideTab _activeTab = _SideTab.danmaku;

  @override
  void initState() {
    super.initState();
    final path = widget.initialFilePath;
    if (path != null && path.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ref.read(playerControllerProvider.notifier).openFile(path);
      });
    }
  }

  @override
  void didUpdateWidget(covariant PlayerPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    final nextPath = widget.initialFilePath;
    if (nextPath != null &&
        nextPath.isNotEmpty &&
        nextPath != oldWidget.initialFilePath) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ref.read(playerControllerProvider.notifier).openFile(nextPath);
      });
    }
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    _focusNode.dispose();
    super.dispose();
  }

  void _onStagePointerEnterOrHover() {
    _isPointerInsideStage = true;
    if (!_controlsVisible) {
      setState(() => _controlsVisible = true);
    }
    // 全屏模式下无法将鼠标移出屏幕边界，保留 3 秒静止自动隐藏光标与浮层；窗口模式下只要鼠标在视频内即保持显示，移出视频立即渐隐。
    if (ref.read(playerControllerProvider).isFullscreen) {
      _scheduleFullscreenIdleHide();
    } else {
      _hideTimer?.cancel();
    }
  }

  void _onStagePointerExit() {
    _isPointerInsideStage = false;
    _hideTimer?.cancel();
    // 若用户刚刚点开了倍速或字幕 PopupMenu（压入临时顶层路由导致底层触发 onExit），等菜单关闭后再收起
    if (ModalRoute.of(context)?.isCurrent == false) {
      return;
    }
    if (_controlsVisible) {
      setState(() => _controlsVisible = false);
    }
  }

  void _showControlsTemporarily() {
    if (_isPointerInsideStage) {
      _onStagePointerEnterOrHover();
      return;
    }
    if (!_controlsVisible) {
      setState(() => _controlsVisible = true);
    }
    _hideTimer?.cancel();
    _hideTimer = Timer(const Duration(milliseconds: 1200), () {
      if (!mounted || _isPointerInsideStage) return;
      setState(() => _controlsVisible = false);
    });
  }

  void _scheduleFullscreenIdleHide() {
    _hideTimer?.cancel();
    _hideTimer = Timer(const Duration(seconds: 3), () {
      if (!mounted) return;
      final isFullscreen = ref.read(playerControllerProvider).isFullscreen;
      final engine = ref.read(playerEngineProvider);
      if (isFullscreen && engine.isPlaying) {
        setState(() => _controlsVisible = false);
      }
    });
  }

  Future<void> _handleDrop(DropDetails details) async {
    setState(() => _isDragging = false);
    final fileItem = details.items.whereType<DropFileItem>().firstOrNull;
    final path = fileItem?.localPath;
    if (path == null || path.isEmpty) return;

    if (DanmakuRepository.isSupportedDanmakuFile(path)) {
      if (ref.read(playerControllerProvider).filePath == null) {
        if (mounted) {
          BangumiToast.show(
            context,
            '请先打开视频文件，再拖入本地弹幕',
            type: BangumiToastType.warning,
          );
        }
        return;
      }
      _showControlsTemporarily();
      final count = await ref
          .read(danmakuControllerProvider.notifier)
          .loadExternalDanmakuFile(path);
      if (mounted) {
        BangumiToast.show(
          context,
          '已追加挂载本地弹幕（共 $count 条）',
          type: BangumiToastType.success,
        );
      }
      return;
    }

    if (PlayerController.isSupportedSubtitleFile(path)) {
      if (ref.read(playerControllerProvider).filePath == null) {
        if (mounted) {
          BangumiToast.show(
            context,
            '请先打开视频文件，再拖入外挂字幕',
            type: BangumiToastType.warning,
          );
        }
        return;
      }
      _showControlsTemporarily();
      final mountedTrack = await ref
          .read(playerControllerProvider.notifier)
          .loadExternalSubtitleFile(path);
      if (mounted && mountedTrack != null) {
        BangumiToast.show(
          context,
          '已挂载${mountedTrack.label}：${p.basename(path)}',
          type: BangumiToastType.success,
        );
      }
      return;
    }

    if (!PlayerController.isSupportedVideoFile(path)) {
      if (mounted) {
        BangumiToast.show(
          context,
          '不支持的文件格式，请拖入 MKV/MP4 视频、ASS/SRT 字幕或 XML/JSON 弹幕',
          type: BangumiToastType.warning,
        );
      }
      return;
    }
    _showControlsTemporarily();
    await ref.read(playerControllerProvider.notifier).openFile(path);
  }

  Future<void> _openDanmakuSearch() async {
    final viewState = ref.read(playerControllerProvider);
    final filePath = viewState.filePath;
    var initialKeyword = p.basenameWithoutExtension(viewState.fileName ?? '');
    String? initialEpisode;
    if (filePath != null && filePath.isNotEmpty) {
      final suggested = await ref
          .read(danmakuRepositoryProvider)
          .suggestSearchQuery(
            filePath,
            parsedEpisode: viewState.parsedEpisode,
          );
      initialKeyword = suggested.keyword;
      initialEpisode = suggested.episode;
    }
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (_) => DanmakuSearchDialog(
        initialKeyword: initialKeyword,
        initialEpisode: initialEpisode ?? '',
      ),
    );
  }

  void _openDanmakuSettings() {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (_) => const DanmakuSettingsSheet(),
    );
  }

  Future<void> _handleBack() async {
    final controller = ref.read(playerControllerProvider.notifier);
    await controller.pauseForNavigationExit();
    if (mounted && ModalRoute.of(context)?.isCurrent == true) {
      if (context.canPop()) {
        context.pop();
      } else {
        context.go('/');
      }
    }
  }

  Widget _buildVideoStage({
    required PlayerViewState viewState,
    required DanmakuState danmakuState,
    required bool isFullscreen,
  }) {
    final engine = ref.watch(playerEngineProvider);
    final controller = ref.read(playerControllerProvider.notifier);

    final stageStack = MouseRegion(
      onEnter: (_) => _onStagePointerEnterOrHover(),
      onHover: (_) => _onStagePointerEnterOrHover(),
      onExit: (_) => _onStagePointerExit(),
      cursor: (_controlsVisible || viewState.isPreparing || !isFullscreen)
          ? SystemMouseCursors.basic
          : SystemMouseCursors.none,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          _focusNode.requestFocus();
          setState(() => _controlsVisible = !_controlsVisible);
          if (_controlsVisible && isFullscreen) {
            _scheduleFullscreenIdleHide();
          }
        },
        onDoubleTap: () {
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
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.movie_creation_outlined,
                        size: 52,
                        color: Colors.white54,
                      ),
                      SizedBox(height: 12),
                      Text(
                        '从「追番」或「本地」点选剧集，或直接将 MKV/MP4 视频拖入此处播放',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Colors.white70, fontSize: 14),
                      ),
                    ],
                  ),
                ),
              ),

            if (viewState.filePath != null)
              const ExcludeSemantics(child: DanmakuOverlay()),

            // 起播前统一预加载门禁卡片（媒体流 + 画质管线 + 多源弹幕池）
            if (viewState.isPreparing)
              _PrePlayLoadingOverlay(
                viewState: viewState,
                danmakuState: danmakuState,
                onSkipAndPlay: controller.skipPreparationAndPlay,
              ),

            if (viewState.errorMessage != null)
              Center(
                child: Container(
                  margin: const EdgeInsets.all(24),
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
                color: const Color(0x4DF09199),
                child: const Center(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: BangumiTheme.stageOverlayCard,
                      borderRadius: BorderRadius.all(Radius.circular(14)),
                    ),
                    child: Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: 24,
                        vertical: 16,
                      ),
                      child: Text(
                        '松开鼠标即可播放视频，或追加挂载外挂字幕 (.ass/.srt) 与本地弹幕 (.xml/.json)',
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

            PlayerControlsOverlay(
              visible: _controlsVisible && !viewState.isPreparing,
              showTopBar: isFullscreen,
              onUserInteraction: _showControlsTemporarily,
              onOpenDanmakuSearch: _openDanmakuSearch,
              onOpenDanmakuSettings: _openDanmakuSettings,
              onBack: _handleBack,
            ),
          ],
        ),
      ),
    );

    if (isFullscreen) {
      return ColoredBox(color: Colors.black, child: stageStack);
    }

    return DecoratedBox(
      decoration: BoxDecoration(
        color: BangumiTheme.stageBg,
        borderRadius: BorderRadius.circular(18),
        boxShadow: const [
          BoxShadow(
            color: BangumiTheme.stageShadow,
            blurRadius: 24,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: stageStack,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final viewState = ref.watch(playerControllerProvider);
    final danmakuState = ref.watch(danmakuControllerProvider);
    final controller = ref.read(playerControllerProvider.notifier);
    final isFullscreen = viewState.isFullscreen;
    final windowSize = MediaQuery.sizeOf(context);
    final canDockSideWorkbench = windowSize.width >= 860 && !isFullscreen;

    final mainTitle = [
      viewState.subjectTitle ??
          danmakuState.animeTitle ??
          (viewState.fileName != null
              ? p.basenameWithoutExtension(viewState.fileName!)
              : '播放工作台'),
      if (viewState.formattedEpisodeLabel != null)
        viewState.formattedEpisodeLabel!,
    ].join(' · ');

    final subCaption = viewState.fileName == null
        ? '支持拖入本地高码率 MKV 视频、外挂 ASS/SRT 字幕及 XML/JSON 弹幕文件'
        : [
            if (danmakuState.isLoading && danmakuState.tracks.isNotEmpty)
              '正在加载其余弹幕源（已就绪 ${danmakuState.tracks.length}/${danmakuState.pendingTrackTotal > 0 ? danmakuState.pendingTrackTotal : danmakuState.tracks.length} 源 · ${danmakuState.comments.length} 条）…'
            else if (danmakuState.tracks.isNotEmpty)
              '已启用 ${danmakuState.enabledTrackCount}/${danmakuState.tracks.length} 个弹幕源（共 ${danmakuState.comments.length} 条）'
            else if (danmakuState.isLoading)
              '正在匹配并合并多源弹幕…'
            else if (danmakuState.errorMessage != null)
              danmakuState.errorMessage!,
            if (viewState.subtitleTracks.length > 1)
              '已就绪 ${viewState.subtitleTracks.length - 1} 条字幕轨',
            if (viewState.syncStatusMessage != null)
              viewState.syncStatusMessage!,
            viewState.fileName!,
          ].join('  ·  ');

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
          backgroundColor:
              isFullscreen ? Colors.black : Theme.of(context).scaffoldBackgroundColor,
          body: DropTarget(
            acceptedKinds: const {DropItemKind.file},
            onEnter: (_) => setState(() => _isDragging = true),
            onLeave: () => setState(() => _isDragging = false),
            onDrop: _handleDrop,
            child: isFullscreen
                ? _buildVideoStage(
                    viewState: viewState,
                    danmakuState: danmakuState,
                    isFullscreen: true,
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // 顶部工作台标题栏
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 14, 20, 8),
                        child: Row(
                          children: [
                            IconButton(
                              icon: const Icon(Icons.arrow_back_rounded),
                              tooltip: '返回',
                              onPressed: _handleBack,
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    mainTitle,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 18,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    subCaption,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: Theme.of(context)
                                          .colorScheme
                                          .onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (canDockSideWorkbench)
                              OutlinedButton(
                                onPressed: () => setState(
                                  () =>
                                      _showSideWorkbench = !_showSideWorkbench,
                                ),
                                // 使用稳定单层 Row + AnimatedSize 平滑过渡按钮宽度，避免 AnimatedSwitcher 重挂载语义节点
                                child: AnimatedSize(
                                  duration: const Duration(milliseconds: 220),
                                  curve: Curves.easeOutCubic,
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        _showSideWorkbench
                                            ? Icons.view_sidebar_rounded
                                            : Icons.view_sidebar_outlined,
                                        size: 18,
                                      ),
                                      const SizedBox(width: 8),
                                      Text(
                                        _showSideWorkbench
                                            ? '收起侧栏'
                                            : '弹幕与选集',
                                      ),
                                    ],
                                  ),
                                ),
                              )
                            else
                              IconButton(
                                tooltip: '弹幕源与设置',
                                icon: const Icon(Icons.tune_rounded),
                                onPressed: _openDanmakuSettings,
                              ),
                            const SizedBox(width: 8),
                            FilledButton.tonalIcon(
                              onPressed: controller.toggleFullscreen,
                              icon: const Icon(
                                Icons.fullscreen_rounded,
                                size: 18,
                              ),
                              label: const Text('全屏'),
                            ),
                          ],
                        ),
                      ),

                      // 主体区域：左侧圆角视频舞台 + 右侧多源弹幕/选集工作台
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(20, 4, 20, 18),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Expanded(
                                child: Center(
                                  child: AspectRatio(
                                    aspectRatio: 16 / 9,
                                    child: _buildVideoStage(
                                      viewState: viewState,
                                      danmakuState: danmakuState,
                                      isFullscreen: false,
                                    ),
                                  ),
                                ),
                              ),
                              // 固定内部 320px 布局宽度，通过 AnimatedAlign(widthFactor) + 透明度与微位移实现丝滑收展且零溢出
                              if (canDockSideWorkbench)
                                ClipRect(
                                  child: AnimatedAlign(
                                    duration: const Duration(milliseconds: 280),
                                    curve: Curves.easeInOutCubic,
                                    alignment: Alignment.centerLeft,
                                    widthFactor:
                                        _showSideWorkbench ? 1.0 : 0.0,
                                    child: IgnorePointer(
                                      ignoring: !_showSideWorkbench,
                                      child: ExcludeFocus(
                                        excluding: !_showSideWorkbench,
                                        child: AnimatedOpacity(
                                          alwaysIncludeSemantics: true,
                                          duration: const Duration(
                                            milliseconds: 210,
                                          ),
                                          curve: Curves.easeOut,
                                          opacity:
                                              _showSideWorkbench ? 1.0 : 0.0,
                                          child: AnimatedSlide(
                                            duration: const Duration(
                                              milliseconds: 280,
                                            ),
                                            curve: Curves.easeOutCubic,
                                            offset: _showSideWorkbench
                                                ? Offset.zero
                                                : const Offset(0.08, 0),
                                            child: Padding(
                                              padding: const EdgeInsets.only(
                                                left: 16,
                                              ),
                                              child: SizedBox(
                                                width: 320,
                                                child: _PlayerSideWorkbench(
                                                  activeTab: _activeTab,
                                                  onTabChanged: (tab) =>
                                                      setState(
                                                        () => _activeTab = tab,
                                                      ),
                                                  onOpenDanmakuSearch:
                                                      _openDanmakuSearch,
                                                  onOpenDanmakuSettings:
                                                      _openDanmakuSettings,
                                                ),
                                              ),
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
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}

/// 视频视口中央的半透明预加载进度卡：展示三步初始化状态并支持一键立即起播。
class _PrePlayLoadingOverlay extends StatelessWidget {
  const _PrePlayLoadingOverlay({
    required this.viewState,
    required this.danmakuState,
    required this.onSkipAndPlay,
  });

  final PlayerViewState viewState;
  final DanmakuState danmakuState;
  final VoidCallback onSkipAndPlay;

  @override
  Widget build(BuildContext context) {
    final String danmakuLabel;
    if (danmakuState.isLoading && danmakuState.tracks.isNotEmpty) {
      final total = danmakuState.pendingTrackTotal > 0
          ? danmakuState.pendingTrackTotal
          : danmakuState.tracks.length;
      danmakuLabel =
          '正在装载弹幕源 (${danmakuState.tracks.length}/$total · ${danmakuState.comments.length} 条)';
    } else if (danmakuState.tracks.isNotEmpty) {
      danmakuLabel =
          '已合并 ${danmakuState.tracks.length} 个弹幕源（${danmakuState.comments.length} 条）';
    } else {
      danmakuLabel = '匹配并装载多源弹幕池';
    }

    return ColoredBox(
      color: BangumiTheme.stageOverlayScrim,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 344),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: BangumiTheme.stageOverlayCard,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Colors.white12),
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(22, 20, 22, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(
                    children: [
                      SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.2,
                          color: BangumiTheme.stageAccentPink,
                        ),
                      ),
                      SizedBox(width: 10),
                      Text(
                        '正在准备播放环境…',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  _PrepStepRow(
                    label: '加载媒体流、字幕轨与定位续播点',
                    done: viewState.mediaReady,
                    active: !viewState.mediaReady,
                  ),
                  const SizedBox(height: 8),
                  _PrepStepRow(
                    label: '初始化画质管线（超分 / 补帧）',
                    done: viewState.enhancementReady,
                    active: viewState.mediaReady && !viewState.enhancementReady,
                  ),
                  const SizedBox(height: 8),
                  _PrepStepRow(
                    label: danmakuLabel,
                    done: viewState.danmakuReady,
                    active:
                        viewState.enhancementReady && !viewState.danmakuReady,
                  ),
                  const SizedBox(height: 14),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton.icon(
                      onPressed: onSkipAndPlay,
                      style: TextButton.styleFrom(
                        foregroundColor: BangumiTheme.stageSoftPink,
                      ),
                      icon: const Icon(Icons.play_arrow_rounded, size: 18),
                      label: const Text('立即起播（后台继续加载）'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PrepStepRow extends StatelessWidget {
  const _PrepStepRow({
    required this.label,
    required this.done,
    required this.active,
  });

  final String label;
  final bool done;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final Widget icon;
    if (done) {
      icon = const Icon(
        Icons.check_circle_rounded,
        size: 16,
        color: BangumiTheme.stageAccentPink,
      );
    } else if (active) {
      icon = const SizedBox(
        width: 14,
        height: 14,
        child: CircularProgressIndicator(
          strokeWidth: 1.8,
          color: Colors.white70,
        ),
      );
    } else {
      icon = const Icon(
        Icons.radio_button_unchecked_rounded,
        size: 16,
        color: Colors.white30,
      );
    }

    return Row(
      children: [
        SizedBox(width: 18, child: Center(child: icon)),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12.5,
              color: done
                  ? Colors.white
                  : active
                      ? Colors.white70
                      : Colors.white38,
            ),
          ),
        ),
      ],
    );
  }
}

/// 右侧可折叠工作台：支持「多源弹幕列表（启用/删除/来源着色/偏移）」与「同番剧选集切换」。
class _PlayerSideWorkbench extends ConsumerWidget {
  const _PlayerSideWorkbench({
    required this.activeTab,
    required this.onTabChanged,
    required this.onOpenDanmakuSearch,
    required this.onOpenDanmakuSettings,
  });

  final _SideTab activeTab;
  final ValueChanged<_SideTab> onTabChanged;
  final VoidCallback onOpenDanmakuSearch;
  final VoidCallback onOpenDanmakuSettings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final viewState = ref.watch(playerControllerProvider);
    final danmakuState = ref.watch(danmakuControllerProvider);
    final colors = Theme.of(context).colorScheme;

    return DecoratedBox(
      decoration: BoxDecoration(
        color: BangumiTheme.railBg,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: BangumiTheme.divider),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
            child: SegmentedButton<_SideTab>(
              showSelectedIcon: false,
              segments: [
                ButtonSegment(
                  value: _SideTab.danmaku,
                  icon: const Icon(Icons.subtitles_outlined, size: 16),
                  label: Text('弹幕源 (${danmakuState.tracks.length})'),
                ),
                ButtonSegment(
                  value: _SideTab.episodes,
                  icon: const Icon(Icons.playlist_play_rounded, size: 18),
                  label: Text('选集 (${viewState.playlist.length})'),
                ),
              ],
              selected: {activeTab},
              onSelectionChanged: (s) => onTabChanged(s.first),
            ),
          ),
          Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.5)),
          Expanded(
            // 使用固定层级 Stack + Offstage 保持滚动位置并消除 AnimatedSwitcher 语义节点重挂载
            child: Stack(
              fit: StackFit.expand,
              children: [
                Offstage(
                  offstage: activeTab != _SideTab.danmaku,
                  child: TickerMode(
                    enabled: activeTab == _SideTab.danmaku,
                    child: _DanmakuSourcesTab(
                      onOpenSearch: onOpenDanmakuSearch,
                      onOpenSettings: onOpenDanmakuSettings,
                    ),
                  ),
                ),
                Offstage(
                  offstage: activeTab != _SideTab.episodes,
                  child: TickerMode(
                    enabled: activeTab == _SideTab.episodes,
                    child: _PlaylistEpisodesTab(
                      playlist: viewState.playlist,
                      activeFilePath: viewState.filePath,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _DanmakuSourcesTab extends ConsumerWidget {
  const _DanmakuSourcesTab({
    required this.onOpenSearch,
    required this.onOpenSettings,
  });

  final VoidCallback onOpenSearch;
  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(danmakuControllerProvider);
    final notifier = ref.read(danmakuControllerProvider.notifier);
    final cfg = state.config;
    final offset = cfg.timeOffsetSeconds;
    final offsetText = offset.abs() < 0.05
        ? '0.0s'
        : offset > 0
            ? '+${offset.toStringAsFixed(1)}s'
            : '${offset.toStringAsFixed(1)}s';

    void shiftOffset(double delta) {
      final next = ((offset + delta) * 2).round() / 2.0;
      notifier.updateConfig(
        cfg.copyWith(timeOffsetSeconds: next.clamp(-180.0, 180.0)),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
          child: Row(
            children: [
              Expanded(
                child: FilledButton.tonalIcon(
                  onPressed: onOpenSearch,
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: const Text('搜索添加源'),
                ),
              ),
              const SizedBox(width: 6),
              IconButton(
                tooltip: '重新拉取弹幕源',
                onPressed: state.isLoading ? null : notifier.refreshComments,
                icon: const Icon(Icons.refresh_rounded, size: 20),
              ),
              IconButton(
                tooltip: '弹幕字号 / 区域 / 透明度',
                onPressed: onOpenSettings,
                icon: const Icon(Icons.tune_rounded, size: 20),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Material(
            color: BangumiTheme.cardBg,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: const BorderSide(color: BangumiTheme.divider),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                SwitchListTile(
                  dense: true,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                  title: const Text(
                    '按弹幕源颜色区分',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                  subtitle: const Text(
                    '开启后弹幕按下方各平台色标渲染',
                    style: TextStyle(fontSize: 11),
                  ),
                  value: cfg.colorBySource,
                  onChanged: (_) => notifier.toggleColorBySource(),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 8, 8),
                  child: Row(
                    children: [
                      const Text(
                        '时间偏移',
                        style: TextStyle(fontSize: 12),
                      ),
                      const Spacer(),
                      _MiniStepButton(
                        label: '-0.5s',
                        onTap: () => shiftOffset(-0.5),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        child: InkWell(
                          onTap: offset == 0
                              ? null
                              : () => notifier.updateConfig(
                                    cfg.copyWith(timeOffsetSeconds: 0.0),
                                  ),
                          child: Text(
                            offsetText,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: Theme.of(context).colorScheme.primary,
                            ),
                          ),
                        ),
                      ),
                      _MiniStepButton(
                        label: '+0.5s',
                        onTap: () => shiftOffset(0.5),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        if (state.isLoading && state.tracks.isNotEmpty)
          const Padding(
            padding: EdgeInsets.fromLTRB(14, 0, 14, 6),
            child: ClipRRect(
              borderRadius: BorderRadius.all(Radius.circular(4)),
              child: LinearProgressIndicator(minHeight: 2.5),
            ),
          ),
        Expanded(
          child: state.isLoading && state.tracks.isEmpty
              ? const Center(child: CircularProgressIndicator())
              : state.tracks.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: Text(
                          state.errorMessage ??
                              '暂无已加载的弹幕源\n可点击上方「搜索添加源」或将本地 .xml 弹幕拖入窗口',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 12.5,
                            height: 1.5,
                            color:
                                Theme.of(context).colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(12, 2, 12, 12),
                      itemCount: state.tracks.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (context, index) {
                        final track = state.tracks[index];
                        final badgeColor = Color(track.signatureColorValue);
                        return DecoratedBox(
                          decoration: BoxDecoration(
                            color: track.enabled
                                ? BangumiTheme.cardBg
                                : BangumiTheme.mutedCardBg,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: track.enabled
                                  ? badgeColor.withValues(alpha: 0.6)
                                  : BangumiTheme.divider,
                              width: 1.2,
                            ),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(10, 8, 4, 8),
                            child: Row(
                              children: [
                                Checkbox(
                                  visualDensity: VisualDensity.compact,
                                  value: track.enabled,
                                  onChanged: (v) =>
                                      notifier.toggleTrackEnabled(
                                    track.id,
                                    v ?? true,
                                  ),
                                ),
                                Container(
                                  width: 10,
                                  height: 10,
                                  decoration: BoxDecoration(
                                    color: badgeColor,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Text(
                                            track.platformLabel,
                                            style: const TextStyle(
                                              fontSize: 13,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                          const SizedBox(width: 6),
                                          DecoratedBox(
                                            decoration: BoxDecoration(
                                              color: BangumiTheme.sakuraSoft,
                                              borderRadius:
                                                  BorderRadius.circular(10),
                                            ),
                                            child: Padding(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                horizontal: 7,
                                                vertical: 1.5,
                                              ),
                                              child: Text(
                                                '${track.comments.length} 条',
                                                style: const TextStyle(
                                                  fontSize: 11,
                                                  fontWeight: FontWeight.w600,
                                                  color: BangumiTheme
                                                      .onSakuraDark,
                                                ),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        track.episodeTitle.isNotEmpty
                                            ? track.episodeTitle
                                            : track.animeTitle,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          color: Theme.of(context)
                                              .colorScheme
                                              .onSurfaceVariant,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                IconButton(
                                  visualDensity: VisualDensity.compact,
                                  iconSize: 18,
                                  tooltip: '移除该弹幕源',
                                  onPressed: () =>
                                      notifier.removeTrack(track.id),
                                  icon: const Icon(Icons.close_rounded),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
        ),
      ],
    );
  }
}

class _MiniStepButton extends StatelessWidget {
  const _MiniStepButton({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(6),
      onTap: onTap,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border.all(color: BangumiTheme.sakuraBorder),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
          child: Text(label, style: const TextStyle(fontSize: 11)),
        ),
      ),
    );
  }
}

class _PlaylistEpisodesTab extends ConsumerWidget {
  const _PlaylistEpisodesTab({
    required this.playlist,
    required this.activeFilePath,
  });

  final List<LocalMediaFile> playlist;
  final String? activeFilePath;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (playlist.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Text(
            '当前未关联同系列本地剧集\n在「追番」或「本地」关联番剧目录后可在此一键连播选集',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 12.5,
              height: 1.5,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      );
    }

    final controller = ref.read(playerControllerProvider.notifier);
    return ListView.separated(
      padding: const EdgeInsets.all(12),
      itemCount: playlist.length,
      separatorBuilder: (_, _) => const SizedBox(height: 6),
      itemBuilder: (context, index) {
        final item = playlist[index];
        final active = item.filePath == activeFilePath;
        final epNum = item.episodeSort;
        final epText = (epNum != null && epNum.isFinite && epNum > 0)
            ? '第 ${epNum.truncateToDouble() == epNum ? epNum.toInt().toString().padLeft(2, '0') : epNum} 话'
            : item.fileName;

        return Material(
          color: active ? BangumiTheme.sakuraSoft : BangumiTheme.cardBg,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(
              color: active ? BangumiTheme.sakuraBorder : BangumiTheme.divider,
            ),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: active ? null : () => controller.openFile(item.filePath),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(
                children: [
                  Icon(
                    active
                        ? Icons.equalizer_rounded
                        : (item.bgmSynced
                            ? Icons.check_circle_outline_rounded
                            : Icons.play_circle_outline_rounded),
                    size: 18,
                    color: active
                        ? BangumiTheme.primaryPink
                        : const Color(0xFF8C6D73),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          epText,
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight:
                                active ? FontWeight.w700 : FontWeight.w600,
                            color: active ? BangumiTheme.onSakuraDark : null,
                          ),
                        ),
                        Text(
                          item.fileName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11,
                            color:
                                Theme.of(context).colorScheme.onSurfaceVariant,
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
      },
    );
  }
}
