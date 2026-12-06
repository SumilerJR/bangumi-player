import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'player_controller.dart';

class PlayerControlsOverlay extends ConsumerWidget {
  const PlayerControlsOverlay({
    super.key,
    required this.visible,
    required this.onBack,
    required this.onUserInteraction,
  });

  final bool visible;
  final VoidCallback onBack;
  final VoidCallback onUserInteraction;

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
    final controller = ref.read(playerControllerProvider.notifier);

    return IgnorePointer(
      ignoring: !visible,
      child: AnimatedOpacity(
        opacity: visible ? 1.0 : 0.0,
        duration: const Duration(milliseconds: 180),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            // Top OSD bar
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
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
                    tooltip: '返回媒体库',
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
                          viewState.fileName ?? '拖入本地视频文件即可开始播放',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (viewState.parsedEpisode != null ||
                            viewState.fileHash16mb != null)
                          Text(
                            [
                              if (viewState.parsedEpisode != null)
                                'EP ${viewState.parsedEpisode!.truncateToDouble() == viewState.parsedEpisode ? viewState.parsedEpisode!.toInt() : viewState.parsedEpisode}',
                              if (viewState.fileHash16mb != null)
                                'MD5: ${viewState.fileHash16mb!.substring(0, 8)}…',
                            ].join(' · '),
                            style: const TextStyle(
                              color: Colors.white70,
                              fontSize: 11,
                            ),
                          ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: Icon(
                      viewState.isFullscreen
                          ? Icons.fullscreen_exit_rounded
                          : Icons.fullscreen_rounded,
                    ),
                    color: Colors.white,
                    tooltip: viewState.isFullscreen ? '退出全屏 (Esc)' : '全屏 (F)',
                    onPressed: () {
                      onUserInteraction();
                      controller.toggleFullscreen();
                    },
                  ),
                ],
              ),
            ),

            // Bottom OSD bar
            Container(
              padding: const EdgeInsets.fromLTRB(16, 20, 16, 12),
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.bottomCenter,
                  end: Alignment.topCenter,
                  colors: [Colors.black87, Colors.transparent],
                ),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Progress slider
                  StreamBuilder<Duration>(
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
                                  fontFeatures: [FontFeature.tabularFigures()],
                                ),
                              ),
                              Expanded(
                                child: SliderTheme(
                                  data: SliderTheme.of(context).copyWith(
                                    trackHeight: 3,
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
                                  fontFeatures: [FontFeature.tabularFigures()],
                                ),
                              ),
                            ],
                          );
                        },
                      );
                    },
                  ),

                  // Control buttons row
                  Row(
                    children: [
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
                      IconButton(
                        icon: const Icon(Icons.replay_10_rounded),
                        color: Colors.white,
                        tooltip: '快退 10 秒',
                        onPressed: () {
                          onUserInteraction();
                          controller.seekRelative(const Duration(seconds: -10));
                        },
                      ),
                      IconButton(
                        icon: const Icon(Icons.forward_10_rounded),
                        color: Colors.white,
                        tooltip: '快进 10 秒',
                        onPressed: () {
                          onUserInteraction();
                          controller.seekRelative(const Duration(seconds: 10));
                        },
                      ),
                      const Spacer(),
                      // Playback rate selector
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
                                horizontal: 10,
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
                      // Volume slider
                      StreamBuilder<double>(
                        stream: engine.volumeStream,
                        initialData: engine.currentVolume,
                        builder: (context, snap) {
                          final volume = (snap.data ?? 100.0).clamp(0.0, 100.0);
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
                              SizedBox(
                                width: 96,
                                child: Slider(
                                  value: volume,
                                  max: 100,
                                  onChanged: (v) {
                                    onUserInteraction();
                                    controller.setVolume(v);
                                  },
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                    ],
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
