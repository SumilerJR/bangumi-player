import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/bangumi_theme.dart';
import '../../../core/player/player_engine.dart';
import '../../danmaku/presentation/danmaku_controller.dart';
import 'player_controller.dart';

class PlayerControlsOverlay extends ConsumerWidget {
  const PlayerControlsOverlay({
    super.key,
    required this.visible,
    required this.showTopBar,
    required this.onBack,
    required this.onUserInteraction,
    required this.onOpenDanmakuSearch,
    required this.onOpenDanmakuSettings,
  });

  final bool visible;

  /// 窗口工作台模式下顶部已有独立标题栏，仅在全屏模式下展示悬浮顶部 OSD 栏。
  final bool showTopBar;
  final VoidCallback onBack;
  final VoidCallback onUserInteraction;
  final VoidCallback onOpenDanmakuSearch;
  final VoidCallback onOpenDanmakuSettings;

  static const List<double> _rates = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0];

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

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final engine = ref.watch(playerEngineProvider);
    final viewState = ref.watch(playerControllerProvider);
    final danmakuState = ref.watch(danmakuControllerProvider);
    final controller = ref.read(playerControllerProvider.notifier);
    final danmakuNotifier = ref.read(danmakuControllerProvider.notifier);

    final primaryTitle = viewState.subjectTitle ??
        danmakuState.animeTitle ??
        viewState.fileName ??
        '本地番剧播放';
    final epLabel = viewState.formattedEpisodeLabel;

    final subtitleParts = <String>[
      ?epLabel,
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
                          Text(
                            primaryTitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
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
              )
            else
              const SizedBox.shrink(),

            // Bottom OSD bar
            AnimatedSlide(
              offset: visible ? Offset.zero : const Offset(0, 0.08),
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeOutCubic,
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
                        icon: const Icon(Icons.replay_10_rounded),
                        color: Colors.white70,
                        tooltip: '快退 10 秒',
                        onPressed: () {
                          onUserInteraction();
                          controller.seekRelative(const Duration(seconds: -10));
                        },
                      ),
                      IconButton(
                        icon: const Icon(Icons.forward_10_rounded),
                        color: Colors.white70,
                        tooltip: '快进 10 秒',
                        onPressed: () {
                          onUserInteraction();
                          controller.seekRelative(const Duration(seconds: 10));
                        },
                      ),
                      if (viewState.filePath != null)
                        TextButton(
                          onPressed: () {
                            onUserInteraction();
                            controller.skipIntro85s();
                          },
                          style: TextButton.styleFrom(
                            foregroundColor: Colors.white70,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            minimumSize: Size.zero,
                          ),
                          child: const Text(
                            '+85s 跳OP',
                            style: TextStyle(fontSize: 12),
                          ),
                        ),
                      const Spacer(),
                      if (viewState.filePath != null &&
                          viewState.subtitleTracks.length > 1)
                        PopupMenuButton<String>(
                          tooltip: '切换内封 / 外挂字幕轨道',
                          onSelected: (trackId) {
                            onUserInteraction();
                            controller.selectSubtitleTrack(trackId);
                          },
                          itemBuilder: (context) => [
                            for (final sub in viewState.subtitleTracks)
                              CheckedPopupMenuItem<String>(
                                value: sub.id,
                                checked: viewState.activeSubtitleId == sub.id,
                                child: Text(
                                  sub.label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                          ],
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 6,
                            ),
                            child: Icon(
                              viewState.activeSubtitleId ==
                                      PlayerSubtitleOption.off.id
                                  ? Icons.closed_caption_off_outlined
                                  : Icons.closed_caption_rounded,
                              size: 22,
                              color: viewState.activeSubtitleId ==
                                      PlayerSubtitleOption.off.id
                                  ? Colors.white54
                                  : BangumiTheme.stageAccentPink,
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
                      IconButton(
                        icon: const Icon(Icons.tune_rounded),
                        color: Colors.white,
                        tooltip: '弹幕样式设置',
                        onPressed: () {
                          onUserInteraction();
                          onOpenDanmakuSettings();
                        },
                      ),
                      StreamBuilder<double>(
                        stream: engine.rateStream,
                        initialData: engine.currentRate,
                        builder: (context, snap) {
                          final rate = snap.data ?? 1.0;
                          return PopupMenuButton<double>(
                            tooltip: '倍速播放',
                            onSelected: (value) {
                              onUserInteraction();
                              controller.setRate(value);
                            },
                            itemBuilder: (context) => _rates
                                .map(
                                  (r) => PopupMenuItem<double>(
                                    value: r,
                                    child: Text('${r}x'),
                                  ),
                                )
                                .toList(),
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
          ],
        ),
      ),
    );
  }
}
