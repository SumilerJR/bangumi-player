import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/bangumi_popup_menu.dart';
import '../../../app/bangumi_theme.dart';
import '../../../app/bangumi_toast.dart';
import '../../../core/player/player_engine.dart';
import '../../../core/player/vapoursynth_manager.dart';
import '../../../core/player/video_screenshot_service.dart';
import '../../danmaku/presentation/danmaku_controller.dart';
import '../../danmaku/presentation/danmaku_settings_sheet.dart';
import '../../settings/domain/app_shortcuts.dart';
import '../../settings/presentation/settings_controller.dart';
import 'player_controller.dart';

class PlayerControlsOverlay extends ConsumerWidget {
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

  Future<void> _openAnchored(
    BuildContext buttonContext, {
    required double maxWidth,
    required WidgetBuilder builder,
  }) async {
    onUserInteraction();
    await showBangumiAnchoredPopover(
      anchorContext: buttonContext,
      maxWidth: maxWidth,
      dark: true,
      builder: builder,
    );
    onPopoverClosed?.call();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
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
                          _smallBackwardIcon(viewState.smallSeekSeconds),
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
                          _smallForwardIcon(viewState.smallSeekSeconds),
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
                      Builder(
                        builder: (btnContext) => Tooltip(
                          message: '画质增强（Anime4K 超分 / 平滑补帧）',
                          child: MouseRegion(
                            cursor: SystemMouseCursors.click,
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: () => _openAnchored(
                                btnContext,
                                maxWidth: 332,
                                builder: (_) =>
                                    const _VideoEnhancementPopover(),
                              ),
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
                          builder: (btnContext) {
                            final shortcuts = ref.watch(appShortcutsProvider);
                            final cleanShotLabel = shortcuts
                                .bindingOf(AppShortcutAction.screenshotClean)
                                .formatDisplayLabel();
                            final fullShotLabel = shortcuts
                                .bindingOf(
                                  AppShortcutAction.screenshotWithDanmaku,
                                )
                                .formatDisplayLabel();
                            return IconButton(
                              tooltip:
                                  '一键截图（$cleanShotLabel 纯净 / $fullShotLabel 含弹幕）',
                              icon: const Icon(
                                Icons.photo_camera_outlined,
                                size: 21,
                              ),
                              color: Colors.white,
                              onPressed: () => _openAnchored(
                                btnContext,
                                maxWidth: 320,
                                builder: (popoverCtx) => _ScreenshotPopover(
                                  shaderPreset: viewState.shaderPreset,
                                  interpolationMode:
                                      viewState.interpolationMode,
                                  danmakuEnabled: danmakuState.config.enabled,
                                  cleanShortcutLabel: cleanShotLabel,
                                  fullShortcutLabel: fullShotLabel,
                                  onSelectMode: (mode) {
                                    Navigator.of(popoverCtx).pop();
                                    onCaptureScreenshot!(mode);
                                  },
                                  onOpenFolder:
                                      onOpenScreenshotDirectory == null
                                          ? null
                                          : () {
                                              Navigator.of(popoverCtx).pop();
                                              onOpenScreenshotDirectory!();
                                            },
                                ),
                              ),
                            );
                          },
                        ),
                      if (viewState.filePath != null &&
                          viewState.subtitleTracks.length > 1)
                        Builder(
                          builder: (btnContext) => IconButton(
                            tooltip: '切换内封 / 外挂字幕轨道',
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
                            onPressed: () => _openAnchored(
                              btnContext,
                              maxWidth: 320,
                              builder: (_) => const _SubtitleTracksPopover(),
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
                      Builder(
                        builder: (btnContext) => IconButton(
                          icon: const Icon(Icons.tune_rounded),
                          color: Colors.white,
                          tooltip: '弹幕样式设置',
                          onPressed: () => _openAnchored(
                            btnContext,
                            maxWidth: 368,
                            builder: (_) =>
                                const DanmakuSettingsPopover(dark: true),
                          ),
                        ),
                      ),
                      StreamBuilder<double>(
                        stream: engine.rateStream,
                        initialData: engine.currentRate,
                        builder: (context, snap) {
                          final rate = snap.data ?? 1.0;
                          return Builder(
                            builder: (btnContext) => Tooltip(
                              message: '倍速播放',
                              child: MouseRegion(
                                cursor: SystemMouseCursors.click,
                                child: GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onTap: () => _openAnchored(
                                    btnContext,
                                    maxWidth: 176,
                                    builder: (_) => const _PlaybackRatePopover(
                                      rates: _rates,
                                    ),
                                  ),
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
                          return Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                icon: Icon(
                                  volume == 0
                                      ? Icons.volume_off_rounded
                                      : volume < 50
                                          ? Icons.volume_down_rounded
                                          : Icons.volume_up_rounded,
                                ),
                                color: Colors.white,
                                onPressed: () {
                                  onUserInteraction();
                                  controller.setVolume(volume == 0 ? 100 : 0);
                                },
                              ),
                              if (MediaQuery.sizeOf(context).width >= 760)
                                SizedBox(
                                  width: 84,
                                  child: SliderTheme(
                                    data: SliderTheme.of(context).copyWith(
                                      trackHeight: 3,
                                      activeTrackColor: Colors.white,
                                      inactiveTrackColor: Colors.white24,
                                      thumbColor: Colors.white,
                                      thumbShape: const RoundSliderThumbShape(
                                        enabledThumbRadius: 5,
                                      ),
                                    ),
                                    child: Slider(
                                      value: volume,
                                      max: 100,
                                      onChanged: (v) {
                                        onUserInteraction();
                                        controller.setVolume(v);
                                      },
                                    ),
                                  ),
                                ),
                            ],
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
  VapourSynthEnvironment? _vsEnv;
  Timer? _pollTimer;
  StreamSubscription<bool>? _playingSub;
  int? _prevVoDrops;
  DateTime? _prevPollAt;
  double _voDropRatePerSec = 0.0;

  @override
  void initState() {
    super.initState();
    _refreshStats();
    _probeVapourSynth();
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

  Future<void> _probeVapourSynth() async {
    try {
      final env = await VapourSynthManager.detectEnvironment();
      if (mounted) {
        setState(() => _vsEnv = env);
      }
    } catch (_) {}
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

  String? _trailingBadgeForMode(InterpolationMode mode) {
    final env = _vsEnv;
    if (env == null) return null;
    if (mode != InterpolationMode.off && !env.libmpvSupportsVapourSynth) {
      return '内核不支持';
    }
    return switch (mode) {
      InterpolationMode.off => null,
      InterpolationMode.mvtoolsOpticalFlow =>
        env.hasMvtools ? '已就绪' : '未装插件',
      InterpolationMode.rifeVulkanAi => env.hasRife ? '已就绪' : '需 RIFE',
      InterpolationMode.vapourSynthRife => null,
    };
  }

  @override
  Widget build(BuildContext context) {
    final viewState = ref.watch(playerControllerProvider);
    final controller = ref.read(playerControllerProvider.notifier);
    final stats = _stats;
    final env = _vsEnv;

    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 4, 16, 4),
            child: Text(
              '超分清晰度 · Anime4K',
              style: TextStyle(
                color: Colors.white54,
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          for (final preset in ShaderPreset.values)
            BangumiSelectableRow(
              label: preset == ShaderPreset.off
                  ? 'Anime4K 超分：关闭'
                  : preset.label,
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
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            child: Divider(
              height: 1,
              color: Colors.white.withValues(alpha: 0.12),
            ),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 2, 16, 4),
            child: Text(
              '跨平台真运动补帧 · VapourSynth (音频主时钟锁定)',
              style: TextStyle(
                color: Colors.white54,
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          for (final mode in InterpolationMode.values)
            if (mode != InterpolationMode.vapourSynthRife ||
                viewState.vapourSynthScriptPath.trim().isNotEmpty ||
                viewState.interpolationMode ==
                    InterpolationMode.vapourSynthRife)
              BangumiSelectableRow(
                label: mode == InterpolationMode.off
                    ? '运动补帧：关闭'
                    : mode.label,
                trailingText: _trailingBadgeForMode(mode),
                checked: viewState.interpolationMode == mode,
                leadingIcon: mode == InterpolationMode.off
                    ? Icons.motion_photos_off_outlined
                    : Icons.motion_photos_on_rounded,
                dark: true,
                onTap: () async {
                  if (mode != InterpolationMode.off &&
                      env != null &&
                      !env.libmpvSupportsVapourSynth) {
                    BangumiToast.show(
                      context,
                      env.setupHint,
                      type: BangumiToastType.warning,
                    );
                  } else if (mode == InterpolationMode.mvtoolsOpticalFlow &&
                      env != null &&
                      !env.hasMvtools) {
                    BangumiToast.show(
                      context,
                      '未检测到 MVTools 插件：${env.setupHint}',
                      type: BangumiToastType.warning,
                    );
                  } else if (mode == InterpolationMode.rifeVulkanAi &&
                      env != null &&
                      !env.hasRife) {
                    BangumiToast.show(
                      context,
                      '当前尚未安装 vs-rife 插件，可先使用 MVTools 动漫光流 60fps',
                      type: BangumiToastType.warning,
                    );
                  }
                  _resetDropBaseline();
                  await controller.setInterpolationMode(mode);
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
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    [
                      if (stats.containerFps != null &&
                          stats.estimatedVfFps != null)
                        '${stats.containerFps!.toStringAsFixed(2)} → ${stats.estimatedVfFps!.toStringAsFixed(2)}fps'
                      else if (stats.containerFps != null)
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
                      color: (stats.avSyncMs.abs() > 45 ||
                              _voDropRatePerSec >= 1.5)
                          ? Colors.amberAccent
                          : Colors.white54,
                      fontSize: 10.5,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  if (viewState.interpolationMode != InterpolationMode.off &&
                      env != null &&
                      !env.libmpvSupportsVapourSynth) ...[
                    const SizedBox(height: 3),
                    const Text(
                      '当前内置 libmpv 未启用 VapourSynth，已自动保持满血超分',
                      style: TextStyle(
                        color: Colors.amberAccent,
                        fontSize: 10,
                      ),
                    ),
                  ] else if (viewState.interpolationMode !=
                          InterpolationMode.off &&
                      viewState.shaderPreset.requires2xFbo) ...[
                    const SizedBox(height: 3),
                    Text(
                      viewState.shaderPreset == ShaderPreset.anime4kQuality
                          ? '60fps 协同：线条复原 + 轻量超分 · 真 4K'
                          : '60fps 协同：线条复原 + 轻量超分 · 2K',
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.42),
                        fontSize: 10,
                      ),
                    ),
                  ],
                ],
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

    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 4, 16, 4),
            child: Text(
              '字幕轨道',
              style: TextStyle(
                color: Colors.white54,
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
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
        return SingleChildScrollView(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 4, 16, 4),
                child: Text(
                  '播放速度',
                  style: TextStyle(
                    color: Colors.white54,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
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
    required this.interpolationMode,
    required this.danmakuEnabled,
    required this.cleanShortcutLabel,
    required this.fullShortcutLabel,
    required this.onSelectMode,
    this.onOpenFolder,
  });

  final ShaderPreset shaderPreset;
  final InterpolationMode interpolationMode;
  final bool danmakuEnabled;
  final String cleanShortcutLabel;
  final String fullShortcutLabel;
  final ValueChanged<VideoScreenshotMode> onSelectMode;
  final VoidCallback? onOpenFolder;

  @override
  Widget build(BuildContext context) {
    final shaderActive = shaderPreset != ShaderPreset.off;
    final interpActive = interpolationMode != InterpolationMode.off;
    final enhancementHint = shaderActive
        ? '将保留 ${shaderPreset.shortBadge ?? 'Anime4K'} 超分${interpActive ? ' + 补帧当前帧' : ''}与字幕'
        : interpActive
            ? '将截取补帧当前帧与字幕'
            : '当前为原画直出（保留 ASS 字幕）';

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '视频帧截图',
                  style: TextStyle(
                    color: Colors.white54,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  enhancementHint,
                  style: TextStyle(
                    color: shaderActive
                        ? BangumiTheme.stageSoftPink
                        : Colors.white60,
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ),
          BangumiSelectableRow(
            label: '纯净截图（无弹幕）',
            trailingText: cleanShortcutLabel,
            checked: false,
            leadingIcon: Icons.crop_original_rounded,
            dark: true,
            onTap: () => onSelectMode(VideoScreenshotMode.cleanVideo),
          ),
          BangumiSelectableRow(
            label: danmakuEnabled ? '完整截图（含弹幕）' : '完整截图（弹幕已关）',
            trailingText: fullShortcutLabel,
            checked: false,
            leadingIcon: Icons.subtitles_rounded,
            dark: true,
            onTap: () => onSelectMode(VideoScreenshotMode.withDanmaku),
          ),
          if (onOpenFolder != null) ...[
            const Divider(height: 12, color: Colors.white12),
            BangumiSelectableRow(
              label: '打开截图文件夹',
              checked: false,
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
