import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart'
    show PointerPanZoomUpdateEvent, PointerScrollEvent;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/bangumi_popup_menu.dart';
import '../../../app/bangumi_theme.dart';
import '../../../core/player/player_engine.dart';
import '../../../core/player/video_screenshot_service.dart';
import '../../danmaku/presentation/danmaku_controller.dart';
import '../../danmaku/presentation/danmaku_settings_sheet.dart';
import '../../settings/domain/app_shortcuts.dart';
import '../../settings/presentation/settings_controller.dart';
import 'player_controller.dart';

class PlayerControlsOverlay extends ConsumerStatefulWidget {
  const PlayerControlsOverlay({
    super.key,
    required this.visible,
    required this.showTopBar,
    required this.onBack,
    required this.onUserInteraction,
    required this.onOpenDanmakuSearch,
    this.episodeLabelOverride,
    this.episodeTitle,
    this.onOpenDanmakuSettings,
    this.onCaptureScreenshot,
    this.onOpenScreenshotDirectory,
    this.onPopoverClosed,
    this.onPopoverOpenChanged,
  });

  final bool visible;

  /// 窗口工作台模式下顶部已有独立标题栏，仅在全屏模式下展示悬浮顶部 OSD 栏。
  final bool showTopBar;
  final VoidCallback onBack;
  final VoidCallback onUserInteraction;
  final VoidCallback onOpenDanmakuSearch;
  final String? episodeLabelOverride;
  final String? episodeTitle;
  final VoidCallback? onOpenDanmakuSettings;
  final ValueChanged<VideoScreenshotMode>? onCaptureScreenshot;
  final VoidCallback? onOpenScreenshotDirectory;
  final VoidCallback? onPopoverClosed;
  final ValueChanged<bool>? onPopoverOpenChanged;

  static const List<double> _rates = [
    0.5,
    0.75,
    1.0,
    1.25,
    1.5,
    2.0,
    2.5,
    3.0,
    4.0,
    5.0,
  ];

  static IconData _smallBackwardIcon(int seconds) => switch (seconds) {
        5 => Icons.replay_5_rounded,
        10 => Icons.replay_10_rounded,
        30 => Icons.replay_30_rounded,
        _ => Icons.fast_rewind_rounded,
      };

  static IconData _smallForwardIcon(int seconds) => switch (seconds) {
        5 => Icons.forward_5_rounded,
        10 => Icons.forward_10_rounded,
        30 => Icons.forward_30_rounded,
        _ => Icons.fast_forward_rounded,
      };

  @override
  ConsumerState<PlayerControlsOverlay> createState() =>
      _PlayerControlsOverlayState();
}

class _PlayerControlsOverlayState extends ConsumerState<PlayerControlsOverlay> {
  static const Duration _popoverHoverCloseGrace = Duration(milliseconds: 180);

  OverlayEntry? _activePopoverEntry;
  String? _activePopoverId;
  Timer? _popoverCloseTimer;
  bool _isPointerOnPopover = false;
  bool _isPointerOnTrigger = false;
  bool _isDraggingPopoverControl = false;
  double _volumeBtnPanAcc = 0.0;
  final Object _popoverTapGroupId = Object();

  @override
  void didUpdateWidget(covariant PlayerControlsOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.visible && _activePopoverEntry != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !widget.visible) {
          _closePopoverImmediate();
        }
      });
    }
  }

  @override
  void dispose() {
    _popoverCloseTimer?.cancel();
    _popoverCloseTimer = null;
    _activePopoverEntry?.remove();
    _activePopoverEntry = null;
    _activePopoverId = null;
    super.dispose();
  }

  String _formatDuration(Duration d) {
    final totalSeconds = d.inSeconds;
    final hours = totalSeconds ~/ 3600;
    final minutes = (totalSeconds % 3600) ~/ 60;
    final seconds = totalSeconds % 60;
    final mm = minutes.toString().padLeft(2, '0');
    final ss = seconds.toString().padLeft(2, '0');
    if (hours > 0) {
      return '$hours:$mm:$ss';
    }
    return '$mm:$ss';
  }

  /// 统一打开非模态悬浮浮窗（悬停与点击共用）：
  /// - 互斥切换：滑向相邻按钮时直接无缝替换旧浮窗；
  /// - 无阻挡背板：鼠标可在底部各功能按钮之间自由滑动切换；
  /// - 点击浮窗与触发按钮之外任意区域时通过 `TapRegion` 立即收起。
  void _openHoverPopover({
    required String id,
    required BuildContext anchorContext,
    required double maxWidth,
    required WidgetBuilder builder,
    bool fromHover = false,
  }) {
    _popoverCloseTimer?.cancel();
    _popoverCloseTimer = null;
    if (fromHover) {
      _isPointerOnTrigger = true;
    }
    widget.onUserInteraction();

    if (_activePopoverId == id && _activePopoverEntry != null) {
      return;
    }

    final overlay = Overlay.maybeOf(context);
    if (overlay == null) return;
    final overlayBox = overlay.context.findRenderObject() as RenderBox?;
    final anchorBox = anchorContext.findRenderObject() as RenderBox?;
    Rect anchorRect = Rect.zero;
    if (overlayBox != null &&
        anchorBox != null &&
        anchorBox.hasSize &&
        anchorBox.attached) {
      final topLeft = anchorBox.localToGlobal(
        Offset.zero,
        ancestor: overlayBox,
      );
      anchorRect = topLeft & anchorBox.size;
    }

    final hadOpen = _activePopoverEntry != null;
    _activePopoverEntry?.remove();
    _activePopoverEntry = null;
    _activePopoverId = id;
    _isPointerOnPopover = false;
    _isDraggingPopoverControl = false;

    final entry = OverlayEntry(
      builder: (overlayCtx) => CustomSingleChildLayout(
        delegate: _HoverPopoverLayoutDelegate(
          anchorRect: anchorRect,
          maxWidth: maxWidth,
        ),
        child: TapRegion(
          groupId: _popoverTapGroupId,
          onTapOutside: (_) => _closePopoverImmediate(),
          child: MouseRegion(
            onEnter: (_) {
              _isPointerOnPopover = true;
              _popoverCloseTimer?.cancel();
              widget.onUserInteraction();
            },
            onExit: (_) {
              _isPointerOnPopover = false;
              _scheduleClosePopover(id);
            },
            // 底部预留 10px 透明悬停桥接区，鼠标从按钮垂直滑入浮窗零断层
            child: Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Material(
                color: BangumiPopupStyle.darkColor,
                elevation: 12,
                shadowColor: const Color(0x66000000),
                surfaceTintColor: Colors.transparent,
                shape: BangumiPopupStyle.darkShape(),
                clipBehavior: Clip.antiAlias,
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: maxWidth),
                  child: builder(overlayCtx),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    _activePopoverEntry = entry;
    overlay.insert(entry);
    if (!hadOpen) {
      widget.onPopoverOpenChanged?.call(true);
    }
  }

  void _onTriggerExit(String id) {
    if (_activePopoverId == id) {
      _isPointerOnTrigger = false;
      _scheduleClosePopover(id);
    }
  }

  void _scheduleClosePopover(String expectedId) {
    _popoverCloseTimer?.cancel();
    _popoverCloseTimer = Timer(_popoverHoverCloseGrace, () {
      if (!mounted) return;
      if (_activePopoverId != expectedId) return;
      if (_isPointerOnPopover ||
          _isPointerOnTrigger ||
          _isDraggingPopoverControl) {
        return;
      }
      _closePopoverImmediate();
    });
  }

  void _setDraggingPopoverControl(bool dragging) {
    _isDraggingPopoverControl = dragging;
    if (dragging) {
      _popoverCloseTimer?.cancel();
      widget.onUserInteraction();
    } else {
      final id = _activePopoverId;
      if (id != null && !_isPointerOnPopover && !_isPointerOnTrigger) {
        _scheduleClosePopover(id);
      }
    }
  }

  void _closePopoverImmediate() {
    _popoverCloseTimer?.cancel();
    _popoverCloseTimer = null;
    if (_activePopoverEntry == null) return;
    _activePopoverEntry?.remove();
    _activePopoverEntry = null;
    _activePopoverId = null;
    _isPointerOnPopover = false;
    _isPointerOnTrigger = false;
    _isDraggingPopoverControl = false;
    widget.onPopoverOpenChanged?.call(false);
    widget.onPopoverClosed?.call();
  }

  Widget _buildHoverTrigger({
    required String id,
    required double maxWidth,
    required WidgetBuilder popoverBuilder,
    required Widget Function(BuildContext btnContext, VoidCallback openOnTap)
    childBuilder,
  }) {
    return Builder(
      builder: (btnContext) => TapRegion(
        groupId: _popoverTapGroupId,
        child: MouseRegion(
          onEnter: (_) => _openHoverPopover(
            id: id,
            anchorContext: btnContext,
            maxWidth: maxWidth,
            builder: popoverBuilder,
            fromHover: true,
          ),
          onExit: (_) => _onTriggerExit(id),
          child: childBuilder(
            btnContext,
            () => _openHoverPopover(
              id: id,
              anchorContext: btnContext,
              maxWidth: maxWidth,
              builder: popoverBuilder,
              fromHover: false,
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final visible = widget.visible;
    final showTopBar = widget.showTopBar;
    final onBack = widget.onBack;
    final onUserInteraction = widget.onUserInteraction;
    final onOpenDanmakuSearch = widget.onOpenDanmakuSearch;
    final episodeLabelOverride = widget.episodeLabelOverride;
    final episodeTitle = widget.episodeTitle;
    final onCaptureScreenshot = widget.onCaptureScreenshot;
    final onOpenScreenshotDirectory = widget.onOpenScreenshotDirectory;

    final engine = ref.watch(playerEngineProvider);
    final viewState = ref.watch(playerControllerProvider);
    final danmakuState = ref.watch(danmakuControllerProvider);
    final controller = ref.read(playerControllerProvider.notifier);
    final danmakuNotifier = ref.read(danmakuControllerProvider.notifier);
    final shortcuts = ref.watch(appShortcutsProvider);
    final smallBackKey = shortcuts
        .bindingOf(AppShortcutAction.seekBackward)
        .formatDisplayLabel();
    final smallFwdKey = shortcuts
        .bindingOf(AppShortcutAction.seekForward)
        .formatDisplayLabel();
    final largeFwdKey = shortcuts
        .bindingOf(AppShortcutAction.seekLargeForward)
        .formatDisplayLabel();

    final primaryTitle = viewState.subjectTitle ??
        danmakuState.animeTitle ??
        viewState.fileName ??
        '本地番剧播放';
    final epLabel = episodeLabelOverride ?? viewState.formattedEpisodeLabel;
    final cleanEpTitle = episodeTitle?.trim() ?? '';
    final headerTitle = [
      primaryTitle,
      if (epLabel != null && epLabel.isNotEmpty) epLabel,
      if (cleanEpTitle.isNotEmpty) cleanEpTitle,
    ].join(' · ');

    final enhancementBadge = viewState.enhancementBadgeLabel;
    final subtitleParts = <String>[
      ?enhancementBadge,
      if (danmakuState.isLoading)
        '正在装载弹幕…'
      else if (danmakuState.tracks.isNotEmpty)
        '已启用 ${danmakuState.enabledTrackCount}/${danmakuState.tracks.length} 源 · ${danmakuState.comments.length} 条'
      else if (danmakuState.errorMessage != null)
        danmakuState.errorMessage!,
      if (viewState.syncStatusMessage != null) viewState.syncStatusMessage!,
    ];

    return IgnorePointer(
      ignoring: !visible,
      child: AnimatedOpacity(
        // 保持语义子树常驻稳定，避免自动隐藏 OSD 时反复销毁/重挂载 macOS AccessibilityNode
        alwaysIncludeSemantics: true,
        opacity: visible ? 1.0 : 0.0,
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            if (showTopBar)
              AnimatedSlide(
                offset: visible ? Offset.zero : const Offset(0, -0.08),
                duration: const Duration(milliseconds: 200),
                curve: Curves.easeOutCubic,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: onUserInteraction,
                  child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Colors.black87, Colors.transparent],
                  ),
                ),
                child: Row(
                  children: [
                    IconButton(
                      icon: const Icon(Icons.arrow_back_rounded),
                      color: Colors.white,
                      tooltip: '返回',
                      onPressed: () {
                        onUserInteraction();
                        onBack();
                      },
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Tooltip(
                            message: headerTitle,
                            waitDuration: const Duration(milliseconds: 500),
                            child: Text(
                              headerTitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          if (subtitleParts.isNotEmpty)
                            Text(
                              subtitleParts.join(' · '),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white70,
                                fontSize: 11,
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (viewState.filePath != null)
                      IconButton(
                        icon: const Icon(Icons.search_rounded),
                        color: Colors.white,
                        tooltip: '搜索添加弹幕源',
                        onPressed: () {
                          onUserInteraction();
                          onOpenDanmakuSearch();
                        },
                      ),
                    IconButton(
                      icon: Icon(
                        viewState.isFullscreen
                            ? Icons.fullscreen_exit_rounded
                            : Icons.fullscreen_rounded,
                      ),
                      color: Colors.white,
                      tooltip:
                          viewState.isFullscreen ? '退出全屏 (Esc)' : '全屏 (F)',
                      onPressed: () {
                        onUserInteraction();
                        controller.toggleFullscreen();
                      },
                    ),
                  ],
                ),
              ),
              ),
              )
            else
              const SizedBox.shrink(),

            // Bottom OSD bar（独立于底层画面手势层之上，拦截控条区域点击而不引入双击延迟）
            AnimatedSlide(
              offset: visible ? Offset.zero : const Offset(0, 0.08),
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeOutCubic,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onUserInteraction,
                child: Container(
              padding: const EdgeInsets.fromLTRB(14, 24, 14, 10),
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.bottomCenter,
                  end: Alignment.topCenter,
                  colors: [Color(0xEB140F12), Colors.transparent],
                ),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // 隔离高频播放进度刷新对 macOS NSAccessibility 的逐帧脏标记冲击
                  ExcludeSemantics(
                    child: StreamBuilder<Duration>(
                      stream: engine.durationStream,
                      initialData: engine.currentDuration,
                      builder: (context, durationSnap) {
                        final duration = durationSnap.data ?? Duration.zero;
                        final maxMs = duration.inMilliseconds > 0
                            ? duration.inMilliseconds.toDouble()
                            : 1.0;

                        return StreamBuilder<Duration>(
                          stream: engine.positionStream,
                          initialData: engine.currentPosition,
                          builder: (context, posSnap) {
                            final position = posSnap.data ?? Duration.zero;
                            final posMs = position.inMilliseconds
                                .clamp(0, maxMs.toInt())
                                .toDouble();

                            return Row(
                              children: [
                                Text(
                                  _formatDuration(position),
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 12,
                                    fontFeatures: [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                                Expanded(
                                  child: SliderTheme(
                                    data: SliderTheme.of(context).copyWith(
                                      trackHeight: 3.5,
                                      activeTrackColor:
                                          BangumiTheme.stageAccentPink,
                                      inactiveTrackColor: Colors.white24,
                                      thumbColor: Colors.white,
                                      thumbShape: const RoundSliderThumbShape(
                                        enabledThumbRadius: 6,
                                      ),
                                    ),
                                    child: Slider(
                                      value: posMs,
                                      max: maxMs,
                                      onChanged: (value) {
                                        onUserInteraction();
                                        engine.seek(
                                          Duration(milliseconds: value.round()),
                                        );
                                      },
                                    ),
                                  ),
                                ),
                                Text(
                                  _formatDuration(duration),
                                  style: const TextStyle(
                                    color: Colors.white70,
                                    fontSize: 12,
                                    fontFeatures: [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ],
                            );
                          },
                        );
                      },
                    ),
                  ),

                  Row(
                    children: [
                      if (viewState.hasPreviousEpisode)
                        IconButton(
                          icon: const Icon(Icons.skip_previous_rounded),
                          color: Colors.white,
                          tooltip: '上一集',
                          onPressed: () {
                            onUserInteraction();
                            controller.playPreviousEpisode();
                          },
                        ),
                      StreamBuilder<bool>(
                        stream: engine.playingStream,
                        initialData: engine.isPlaying,
                        builder: (context, snap) {
                          final playing = snap.data ?? false;
                          return IconButton(
                            icon: Icon(
                              playing
                                  ? Icons.pause_rounded
                                  : Icons.play_arrow_rounded,
                            ),
                            iconSize: 28,
                            color: Colors.white,
                            tooltip: playing ? '暂停 (Space)' : '播放 (Space)',
                            onPressed: () {
                              onUserInteraction();
                              controller.togglePlayOrPause();
                            },
                          );
                        },
                      ),
                      if (viewState.hasNextEpisode)
                        IconButton(
                          icon: const Icon(Icons.skip_next_rounded),
                          color: Colors.white,
                          tooltip: '下一集',
                          onPressed: () {
                            onUserInteraction();
                            controller.playNextEpisode();
                          },
                        ),
                      IconButton(
                        icon: Icon(
                          PlayerControlsOverlay._smallBackwardIcon(
                            viewState.smallSeekSeconds,
                          ),
                        ),
                        color: Colors.white70,
                        tooltip:
                            '小跳快退 ${viewState.smallSeekSeconds} 秒 ($smallBackKey)',
                        onPressed: () {
                          onUserInteraction();
                          controller.seekSmallBackward();
                        },
                      ),
                      IconButton(
                        icon: Icon(
                          PlayerControlsOverlay._smallForwardIcon(
                            viewState.smallSeekSeconds,
                          ),
                        ),
                        color: Colors.white70,
                        tooltip:
                            '小跳快进 ${viewState.smallSeekSeconds} 秒 ($smallFwdKey，长按 ${viewState.holdSpeedRate}x 快进)',
                        onPressed: () {
                          onUserInteraction();
                          controller.seekSmallForward();
                        },
                      ),
                      if (viewState.filePath != null)
                        Tooltip(
                          message:
                              '大跳快进 ${viewState.largeSeekSeconds} 秒 ($largeFwdKey)',
                          child: TextButton(
                            onPressed: () {
                              onUserInteraction();
                              controller.seekLargeForward();
                            },
                            style: TextButton.styleFrom(
                              foregroundColor: Colors.white70,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 4,
                              ),
                              minimumSize: Size.zero,
                            ),
                            child: Text(
                              '+${viewState.largeSeekSeconds}s 跳OP',
                              style: const TextStyle(fontSize: 12),
                            ),
                          ),
                        ),
                      const Spacer(),
                      _buildHoverTrigger(
                        id: 'quality',
                        maxWidth: 312,
                        popoverBuilder: (_) => const _VideoEnhancementPopover(),
                        childBuilder: (_, openOnTap) => Semantics(
                          label: '画质增强（Anime4K 超分）',
                          button: true,
                          child: MouseRegion(
                            cursor: SystemMouseCursors.click,
                            child: GestureDetector(
                              key: const Key('osd_quality_button'),
                              behavior: HitTestBehavior.opaque,
                              onTap: openOnTap,
                              child: Container(
                                margin:
                                    const EdgeInsets.symmetric(horizontal: 4),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: viewState.hasActiveEnhancement
                                      ? BangumiTheme.stageAccentPink
                                          .withValues(alpha: 0.2)
                                      : Colors.white.withValues(alpha: 0.08),
                                  borderRadius: BorderRadius.circular(999),
                                  border: Border.all(
                                    color: viewState.hasActiveEnhancement
                                        ? BangumiTheme.stageAccentPink
                                            .withValues(alpha: 0.65)
                                        : Colors.white24,
                                    width: 1,
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.auto_fix_high_rounded,
                                      size: 15,
                                      color: viewState.hasActiveEnhancement
                                          ? BangumiTheme.stageAccentPink
                                          : Colors.white70,
                                    ),
                                    const SizedBox(width: 4),
                                    Text(
                                      viewState.enhancementBadgeLabel ?? '画质',
                                      style: TextStyle(
                                        color: viewState.hasActiveEnhancement
                                            ? BangumiTheme.stageAccentPink
                                            : Colors.white70,
                                        fontSize: 11.5,
                                        fontWeight:
                                            viewState.hasActiveEnhancement
                                                ? FontWeight.w700
                                                : FontWeight.w500,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      if (viewState.filePath != null &&
                          onCaptureScreenshot != null)
                        Builder(
                          builder: (_) {
                            final cleanShotLabel = shortcuts
                                .bindingOf(AppShortcutAction.screenshotClean)
                                .formatDisplayLabel();
                            final fullShotLabel = shortcuts
                                .bindingOf(
                                  AppShortcutAction.screenshotWithDanmaku,
                                )
                                .formatDisplayLabel();
                            return _buildHoverTrigger(
                              id: 'screenshot',
                              maxWidth: 312,
                              popoverBuilder: (_) => _ScreenshotPopover(
                                shaderPreset: viewState.shaderPreset,
                                danmakuEnabled: danmakuState.config.enabled,
                                cleanShortcutLabel: cleanShotLabel,
                                fullShortcutLabel: fullShotLabel,
                                onSelectMode: (mode) {
                                  _closePopoverImmediate();
                                  onCaptureScreenshot(mode);
                                },
                                onOpenFolder: onOpenScreenshotDirectory == null
                                    ? null
                                    : () {
                                        _closePopoverImmediate();
                                        onOpenScreenshotDirectory();
                                      },
                              ),
                              childBuilder: (_, openOnTap) => Semantics(
                                label:
                                    '一键截图（$cleanShotLabel 纯净 / $fullShotLabel 含弹幕）',
                                button: true,
                                child: IconButton(
                                  key: const Key('osd_screenshot_button'),
                                  icon: const Icon(
                                    Icons.photo_camera_outlined,
                                    size: 21,
                                  ),
                                  color: Colors.white,
                                  onPressed: openOnTap,
                                ),
                              ),
                            );
                          },
                        ),
                      if (viewState.filePath != null &&
                          viewState.subtitleTracks.length > 1)
                        _buildHoverTrigger(
                          id: 'subtitle',
                          maxWidth: 320,
                          popoverBuilder: (_) => const _SubtitleTracksPopover(),
                          childBuilder: (_, openOnTap) => Semantics(
                            label: '切换内封 / 外挂字幕轨道',
                            button: true,
                            child: IconButton(
                              key: const Key('osd_subtitle_button'),
                              icon: Icon(
                                viewState.activeSubtitleId ==
                                        PlayerSubtitleOption.off.id
                                    ? Icons.closed_caption_off_outlined
                                    : Icons.closed_caption_rounded,
                                size: 22,
                              ),
                              color: viewState.activeSubtitleId ==
                                      PlayerSubtitleOption.off.id
                                  ? Colors.white54
                                  : BangumiTheme.stageAccentPink,
                              onPressed: openOnTap,
                            ),
                          ),
                        ),
                      IconButton(
                        icon: Icon(
                          danmakuState.config.enabled
                              ? Icons.subtitles_rounded
                              : Icons.subtitles_off_outlined,
                        ),
                        color: danmakuState.config.enabled
                            ? BangumiTheme.stageAccentPink
                            : Colors.white54,
                        tooltip:
                            danmakuState.config.enabled ? '关闭弹幕' : '开启弹幕',
                        onPressed: () {
                          onUserInteraction();
                          danmakuNotifier.toggleEnabled();
                        },
                      ),
                      _buildHoverTrigger(
                        id: 'danmakuStyle',
                        maxWidth: 368,
                        popoverBuilder: (_) =>
                            const DanmakuSettingsPopover(dark: true),
                        childBuilder: (_, openOnTap) => Semantics(
                          label: '弹幕样式设置',
                          button: true,
                          child: IconButton(
                            key: const Key('osd_danmaku_style_button'),
                            icon: const Icon(Icons.tune_rounded),
                            color: Colors.white,
                            onPressed: openOnTap,
                          ),
                        ),
                      ),
                      StreamBuilder<double>(
                        stream: engine.rateStream,
                        initialData: engine.currentRate,
                        builder: (context, snap) {
                          final rate = snap.data ?? 1.0;
                          return _buildHoverTrigger(
                            id: 'rate',
                            maxWidth: 184,
                            popoverBuilder: (_) => const _PlaybackRatePopover(
                              rates: PlayerControlsOverlay._rates,
                            ),
                            childBuilder: (_, openOnTap) => Semantics(
                              label: '倍速播放',
                              button: true,
                              child: MouseRegion(
                                cursor: SystemMouseCursors.click,
                                child: GestureDetector(
                                  key: const Key('osd_rate_button'),
                                  behavior: HitTestBehavior.opaque,
                                  onTap: openOnTap,
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 6,
                                    ),
                                    child: Text(
                                      '${rate}x',
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 13,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                      StreamBuilder<double>(
                        stream: engine.volumeStream,
                        initialData: engine.currentVolume,
                        builder: (context, snap) {
                          final volume =
                              (snap.data ?? 100.0).clamp(0.0, 100.0);
                          final isMuted = volume <= 0;
                          return Builder(
                            builder: (btnContext) => TapRegion(
                              groupId: _popoverTapGroupId,
                              child: Listener(
                                onPointerSignal: (event) {
                                  if (event is PointerScrollEvent &&
                                      event.scrollDelta.dy != 0 &&
                                      event.scrollDelta.dy.abs() >=
                                          event.scrollDelta.dx.abs()) {
                                    onUserInteraction();
                                    final delta =
                                        event.scrollDelta.dy < 0 ? 5.0 : -5.0;
                                    unawaited(controller.adjustVolume(delta));
                                  }
                                },
                                onPointerPanZoomStart: (_) =>
                                    _volumeBtnPanAcc = 0.0,
                                onPointerPanZoomUpdate: (event) {
                                  if ((event.scale - 1.0).abs() > 0.02) return;
                                  final dy = event.panDelta.dy;
                                  if (dy == 0 ||
                                      event.panDelta.dx.abs() > dy.abs()) {
                                    return;
                                  }
                                  _volumeBtnPanAcc += -dy;
                                  if (_volumeBtnPanAcc.abs() >= 14.0) {
                                    final steps =
                                        (_volumeBtnPanAcc / 14.0).truncate();
                                    _volumeBtnPanAcc -= steps * 14.0;
                                    onUserInteraction();
                                    unawaited(
                                      controller.adjustVolume(steps * 5.0),
                                    );
                                  }
                                },
                                onPointerPanZoomEnd: (_) =>
                                    _volumeBtnPanAcc = 0.0,
                                child: MouseRegion(
                                  onEnter: (_) => _openHoverPopover(
                                    id: 'volume',
                                    anchorContext: btnContext,
                                    maxWidth: 64,
                                    builder: (_) => _VerticalVolumePopover(
                                      onDragStateChanged:
                                          _setDraggingPopoverControl,
                                    ),
                                    fromHover: true,
                                  ),
                                  onExit: (_) => _onTriggerExit('volume'),
                                  child: Semantics(
                                    label: isMuted ? '取消静音' : '静音与音量调节',
                                    button: true,
                                    child: IconButton(
                                      key: const Key('osd_volume_button'),
                                      icon: Icon(
                                        isMuted
                                            ? Icons.volume_off_rounded
                                            : volume < 50
                                                ? Icons.volume_down_rounded
                                                : Icons.volume_up_rounded,
                                      ),
                                      color: isMuted
                                          ? const Color(0xFFFF8A9B)
                                          : Colors.white,
                                      onPressed: () {
                                        onUserInteraction();
                                        unawaited(controller.toggleMute());
                                      },
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                      IconButton(
                        icon: Icon(
                          viewState.isFullscreen
                              ? Icons.fullscreen_exit_rounded
                              : Icons.fullscreen_rounded,
                        ),
                        color: Colors.white,
                        tooltip:
                            viewState.isFullscreen ? '退出全屏 (Esc)' : '全屏 (F)',
                        onPressed: () {
                          onUserInteraction();
                          controller.toggleFullscreen();
                        },
                      ),
                    ],
                  ),
                ],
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

class _VideoEnhancementPopover extends ConsumerStatefulWidget {
  const _VideoEnhancementPopover();

  @override
  ConsumerState<_VideoEnhancementPopover> createState() =>
      _VideoEnhancementPopoverState();
}

class _VideoEnhancementPopoverState
    extends ConsumerState<_VideoEnhancementPopover> {
  PlayerDiagnosticStats? _stats;
  Timer? _pollTimer;
  StreamSubscription<bool>? _playingSub;
  int? _prevVoDrops;
  DateTime? _prevPollAt;
  double _voDropRatePerSec = 0.0;

  @override
  void initState() {
    super.initState();
    _refreshStats();
    final engine = ref.read(playerEngineProvider);
    _syncPollingForPlayback(engine.isPlaying);
    _playingSub = engine.playingStream.listen((playing) {
      if (!mounted) return;
      _syncPollingForPlayback(playing);
      if (!playing) {
        // 暂停瞬间单次对齐统计快照，随后停表避免暂停期间空跑原生 FFI 读取
        unawaited(_refreshStats());
      }
    });
  }

  void _syncPollingForPlayback(bool isPlaying) {
    if (!isPlaying) {
      _pollTimer?.cancel();
      _pollTimer = null;
      return;
    }
    _pollTimer ??= Timer.periodic(
      const Duration(milliseconds: 1200),
      (_) => _refreshStats(),
    );
  }

  @override
  void dispose() {
    _playingSub?.cancel();
    _pollTimer?.cancel();
    super.dispose();
  }

  void _resetDropBaseline() {
    _prevVoDrops = null;
    _prevPollAt = null;
    _voDropRatePerSec = 0.0;
  }

  Future<void> _refreshStats() async {
    try {
      final engine = ref.read(playerEngineProvider);
      final snap = await engine.readDiagnosticStats();
      if (mounted && snap != null) {
        final now = DateTime.now();
        var nextRate = _voDropRatePerSec;
        final prevDrops = _prevVoDrops;
        final prevAt = _prevPollAt;
        if (prevDrops != null && prevAt != null) {
          if (snap.voDropCount < prevDrops) {
            // 播放器重建或重载后丢帧计数已归零
            nextRate = 0.0;
          } else {
            final dtSec = now.difference(prevAt).inMilliseconds / 1000.0;
            if (dtSec >= 0.4) {
              nextRate = (snap.voDropCount - prevDrops) / dtSec;
            }
          }
        }
        _prevVoDrops = snap.voDropCount;
        _prevPollAt = now;
        setState(() {
          _stats = snap;
          _voDropRatePerSec = nextRate;
        });
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final viewState = ref.watch(playerControllerProvider);
    final controller = ref.read(playerControllerProvider.notifier);
    final stats = _stats;
    final shaderActive = viewState.shaderPreset != ShaderPreset.off;

    return BangumiPopoverPanel(
      title: 'Anime4K 超分',
      leadingIcon: Icons.auto_fix_high_rounded,
      badgeText: viewState.shaderPreset.shortBadge ?? '原画',
      badgeHighlighted: shaderActive,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final preset in ShaderPreset.values)
            BangumiSelectableRow(
              label: preset.label,
              checked: viewState.shaderPreset == preset,
              leadingIcon: preset == ShaderPreset.off
                  ? Icons.auto_fix_off_rounded
                  : Icons.hd_rounded,
              dark: true,
              onTap: () async {
                _resetDropBaseline();
                await controller.setShaderPreset(preset);
                unawaited(_refreshStats());
              },
            ),
          if (stats != null) ...[
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              child: Divider(
                height: 1,
                color: Colors.white.withValues(alpha: 0.12),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 4),
              child: Text(
                [
                  if (stats.containerFps != null)
                    '片源 ${stats.containerFps!.toStringAsFixed(2)}fps',
                  if (stats.outputResolutionLabel != null)
                    stats.outputResolutionLabel!,
                  if (stats.avSyncSeconds != null)
                    '音画差 ${stats.avSyncMs >= 0 ? '+${stats.avSyncMs}' : '${stats.avSyncMs}'}ms',
                  _voDropRatePerSec >= 0.5
                      ? '丢帧 +${_voDropRatePerSec.toStringAsFixed(1)}/s (累计 ${stats.voDropCount})'
                      : '丢帧 0/s (累计 ${stats.voDropCount})',
                ].join(' · '),
                style: TextStyle(
                  color: (stats.avSyncMs.abs() > 45 || _voDropRatePerSec >= 1.5)
                      ? Colors.amberAccent
                      : Colors.white54,
                  fontSize: 10.5,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _SubtitleTracksPopover extends ConsumerWidget {
  const _SubtitleTracksPopover();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final viewState = ref.watch(playerControllerProvider);
    final controller = ref.read(playerControllerProvider.notifier);
    final availableCount = viewState.subtitleTracks
        .where((t) => t.id != PlayerSubtitleOption.off.id)
        .length;
    final subActive = viewState.activeSubtitleId != PlayerSubtitleOption.off.id;

    return BangumiPopoverPanel(
      title: '字幕轨道',
      leadingIcon: subActive
          ? Icons.closed_caption_rounded
          : Icons.closed_caption_off_outlined,
      badgeText: '$availableCount 轨',
      badgeHighlighted: subActive,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final sub in viewState.subtitleTracks)
            Tooltip(
              message: sub.externalPath ?? sub.label,
              waitDuration: const Duration(milliseconds: 500),
              child: BangumiSelectableRow(
                label: sub.label,
                checked: viewState.activeSubtitleId == sub.id,
                leadingIcon: sub.id == PlayerSubtitleOption.off.id
                    ? Icons.closed_caption_off_outlined
                    : Icons.closed_caption_rounded,
                dark: true,
                onTap: () => controller.selectSubtitleTrack(sub.id),
              ),
            ),
        ],
      ),
    );
  }
}

class _PlaybackRatePopover extends ConsumerStatefulWidget {
  const _PlaybackRatePopover({required this.rates});

  final List<double> rates;

  @override
  ConsumerState<_PlaybackRatePopover> createState() =>
      _PlaybackRatePopoverState();
}

class _PlaybackRatePopoverState extends ConsumerState<_PlaybackRatePopover> {
  double? _optimisticRate;

  @override
  Widget build(BuildContext context) {
    final engine = ref.watch(playerEngineProvider);
    final controller = ref.read(playerControllerProvider.notifier);

    return StreamBuilder<double>(
      stream: engine.rateStream,
      initialData: engine.currentRate,
      builder: (context, snap) {
        final activeRate = _optimisticRate ?? snap.data ?? 1.0;
        return BangumiPopoverPanel(
          title: '倍速播放',
          leadingIcon: Icons.speed_rounded,
          badgeText: '${activeRate}x',
          badgeHighlighted: (activeRate - 1.0).abs() >= 0.01,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final r in widget.rates)
                BangumiSelectableRow(
                  label: '${r}x',
                  checked: (activeRate - r).abs() < 0.01,
                  dark: true,
                  onTap: () {
                    setState(() => _optimisticRate = r);
                    controller.setRate(r);
                  },
                ),
            ],
          ),
        );
      },
    );
  }
}

class _ScreenshotPopover extends StatelessWidget {
  const _ScreenshotPopover({
    required this.shaderPreset,
    required this.danmakuEnabled,
    required this.cleanShortcutLabel,
    required this.fullShortcutLabel,
    required this.onSelectMode,
    this.onOpenFolder,
  });

  final ShaderPreset shaderPreset;
  final bool danmakuEnabled;
  final String cleanShortcutLabel;
  final String fullShortcutLabel;
  final ValueChanged<VideoScreenshotMode> onSelectMode;
  final VoidCallback? onOpenFolder;

  @override
  Widget build(BuildContext context) {
    final shaderActive = shaderPreset != ShaderPreset.off;
    final badgeText = shaderActive
        ? '含 ${shaderPreset.shortBadge ?? 'Anime4K'} · 字幕'
        : '原画 · 含字幕';

    return BangumiPopoverPanel(
      title: '一键截图',
      leadingIcon: Icons.photo_camera_outlined,
      badgeText: badgeText,
      badgeHighlighted: shaderActive,
      scrollable: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          BangumiSelectableRow(
            label: '纯净截图（无弹幕）',
            trailingText: cleanShortcutLabel,
            checked: false,
            showCheckSlot: false,
            leadingIcon: Icons.crop_original_rounded,
            dark: true,
            onTap: () => onSelectMode(VideoScreenshotMode.cleanVideo),
          ),
          BangumiSelectableRow(
            label: danmakuEnabled ? '完整截图（含弹幕）' : '完整截图（弹幕已关）',
            trailingText: fullShortcutLabel,
            checked: false,
            showCheckSlot: false,
            leadingIcon: Icons.subtitles_rounded,
            dark: true,
            onTap: () => onSelectMode(VideoScreenshotMode.withDanmaku),
          ),
          if (onOpenFolder != null) ...[
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              child: Divider(
                height: 1,
                color: Colors.white.withValues(alpha: 0.12),
              ),
            ),
            BangumiSelectableRow(
              label: '打开截图文件夹',
              checked: false,
              showCheckSlot: false,
              leadingIcon: Icons.folder_open_rounded,
              dark: true,
              onTap: onOpenFolder!,
            ),
          ],
        ],
      ),
    );
  }
}

/// 悬停音量图标弹出的竖向音量滑块浮窗：支持上下拖拽调音，拉到最底部自动静音，底部提供独立静音图标切换。
class _VerticalVolumePopover extends ConsumerStatefulWidget {
  const _VerticalVolumePopover({required this.onDragStateChanged});

  final ValueChanged<bool> onDragStateChanged;

  @override
  ConsumerState<_VerticalVolumePopover> createState() =>
      _VerticalVolumePopoverState();
}

class _VerticalVolumePopoverState
    extends ConsumerState<_VerticalVolumePopover> {
  double? _dragVolume;
  double _panAcc = 0.0;

  @override
  Widget build(BuildContext context) {
    final engine = ref.watch(playerEngineProvider);
    final controller = ref.read(playerControllerProvider.notifier);

    return StreamBuilder<double>(
      stream: engine.volumeStream,
      initialData: engine.currentVolume,
      builder: (context, snap) {
        final volume = (_dragVolume ?? snap.data ?? engine.currentVolume)
            .clamp(0.0, 100.0)
            .toDouble();
        final pct = volume.round();
        final isMuted = pct <= 0;

        return Listener(
          onPointerSignal: (event) {
            if (event is PointerScrollEvent &&
                event.scrollDelta.dy != 0 &&
                event.scrollDelta.dy.abs() >= event.scrollDelta.dx.abs()) {
              final delta = event.scrollDelta.dy < 0 ? 5.0 : -5.0;
              final next = (volume + delta).clamp(0.0, 100.0).toDouble();
              setState(() => _dragVolume = null);
              unawaited(controller.setVolume(next));
            }
          },
          onPointerPanZoomStart: (_) => _panAcc = 0.0,
          onPointerPanZoomUpdate: (PointerPanZoomUpdateEvent event) {
            if ((event.scale - 1.0).abs() > 0.02) return;
            final dy = event.panDelta.dy;
            if (dy == 0 || event.panDelta.dx.abs() > dy.abs()) return;
            _panAcc += -dy;
            if (_panAcc.abs() >= 14.0) {
              final steps = (_panAcc / 14.0).truncate();
              _panAcc -= steps * 14.0;
              final next = (volume + steps * 5.0).clamp(0.0, 100.0).toDouble();
              setState(() => _dragVolume = null);
              unawaited(controller.setVolume(next));
            }
          },
          onPointerPanZoomEnd: (_) => _panAcc = 0.0,
          child: SizedBox(
            key: const Key('osd_vertical_volume_popover'),
            width: 58,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(6, 12, 6, 8),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    isMuted ? '静音' : '$pct%',
                    style: TextStyle(
                      color: isMuted ? const Color(0xFFFF8A9B) : Colors.white,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    height: 124,
                    width: 36,
                    child: RotatedBox(
                      quarterTurns: 3,
                      child: SliderTheme(
                        data: SliderTheme.of(context).copyWith(
                          trackHeight: 4,
                          activeTrackColor: BangumiTheme.stageAccentPink,
                          inactiveTrackColor: Colors.white24,
                          thumbColor: Colors.white,
                          overlayColor: BangumiTheme.stageAccentPink.withValues(
                            alpha: 0.22,
                          ),
                          thumbShape: const RoundSliderThumbShape(
                            enabledThumbRadius: 6,
                          ),
                          overlayShape: const RoundSliderOverlayShape(
                            overlayRadius: 12,
                          ),
                        ),
                        child: Slider(
                          key: const Key('osd_vertical_volume_slider'),
                          value: volume,
                          min: 0,
                          max: 100,
                          onChangeStart: (v) {
                            widget.onDragStateChanged(true);
                            setState(() => _dragVolume = v);
                          },
                          onChanged: (v) {
                            final rounded = v.roundToDouble();
                            setState(() => _dragVolume = rounded);
                            unawaited(controller.setVolume(rounded));
                          },
                          onChangeEnd: (v) {
                            final rounded = v.roundToDouble();
                            setState(() => _dragVolume = null);
                            unawaited(controller.setVolume(rounded));
                            widget.onDragStateChanged(false);
                          },
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Semantics(
                    label: isMuted ? '取消静音' : '静音',
                    button: true,
                    child: IconButton(
                      key: const Key('osd_vertical_volume_mute_btn'),
                      visualDensity: VisualDensity.compact,
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints.tightFor(
                        width: 30,
                        height: 30,
                      ),
                      icon: Icon(
                        isMuted
                            ? Icons.volume_off_rounded
                            : volume < 50
                                ? Icons.volume_down_rounded
                                : Icons.volume_up_rounded,
                        size: 18,
                      ),
                      color: isMuted ? const Color(0xFFFF8A9B) : Colors.white70,
                      onPressed: () {
                        setState(() => _dragVolume = null);
                        unawaited(controller.toggleMute());
                      },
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

/// 将非模态悬浮浮窗锚定在触发按钮正上方（底部自带 10px 悬停桥接区，自动钳制视口边距）。
class _HoverPopoverLayoutDelegate extends SingleChildLayoutDelegate {
  const _HoverPopoverLayoutDelegate({
    required this.anchorRect,
    required this.maxWidth,
  });

  final Rect anchorRect;
  final double maxWidth;

  static const double _edgeMargin = 12.0;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    final allowedWidth =
        math.min(maxWidth, math.max(56.0, constraints.maxWidth - 24.0));
    final allowedHeight = math.max(120.0, constraints.maxHeight - 24.0);
    return BoxConstraints(
      maxWidth: allowedWidth,
      maxHeight: allowedHeight,
    );
  }

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    if (anchorRect == Rect.zero) {
      return Offset(
        (size.width - childSize.width) / 2,
        (size.height - childSize.height) / 2,
      );
    }
    final maxLeft =
        math.max(_edgeMargin, size.width - childSize.width - _edgeMargin);
    final dx =
        (anchorRect.center.dx - childSize.width / 2).clamp(_edgeMargin, maxLeft);

    // 子节点底部自带 10px 悬停桥接区，直接贴合 anchorRect.top 消除鼠标上移断层
    final aboveTop = anchorRect.top - childSize.height;
    final maxTop =
        math.max(_edgeMargin, size.height - childSize.height - _edgeMargin);
    final dy = aboveTop >= _edgeMargin
        ? aboveTop
        : (anchorRect.bottom).clamp(_edgeMargin, maxTop);
    return Offset(dx, dy);
  }

  @override
  bool shouldRelayout(covariant _HoverPopoverLayoutDelegate oldDelegate) {
    return anchorRect != oldDelegate.anchorRect ||
        maxWidth != oldDelegate.maxWidth;
  }
}
