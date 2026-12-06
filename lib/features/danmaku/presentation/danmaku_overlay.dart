import 'dart:async';

import 'package:canvas_danmaku/canvas_danmaku.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../player/presentation/player_controller.dart';
import '../domain/danmaku_models.dart';
import 'danmaku_controller.dart';

/// Renders DanDanPlay comments using `canvas_danmaku`, synchronized with
/// playback position, play/pause, rate, and seek operations.
class DanmakuOverlay extends ConsumerStatefulWidget {
  const DanmakuOverlay({super.key});

  @override
  ConsumerState<DanmakuOverlay> createState() => _DanmakuOverlayState();
}

class _DanmakuOverlayState extends ConsumerState<DanmakuOverlay> {
  DanmakuController<void>? _canvasController;
  StreamSubscription<Duration>? _positionSub;
  StreamSubscription<bool>? _playingSub;
  StreamSubscription<double>? _rateSub;

  List<DanmakuComment> _comments = const [];
  int _nextIndex = 0;
  double _lastPositionSec = -1.0;
  double _currentRate = 1.0;

  @override
  void initState() {
    super.initState();
    final engine = ref.read(playerEngineProvider);
    _currentRate = engine.currentRate > 0 ? engine.currentRate : 1.0;

    _playingSub = engine.playingStream.listen((playing) {
      final ctrl = _canvasController;
      if (ctrl == null) return;
      if (playing) {
        ctrl.resume();
      } else {
        ctrl.pause();
      }
    });

    _rateSub = engine.rateStream.listen((rate) {
      _currentRate = rate > 0 ? rate : 1.0;
      _applyOption(ref.read(danmakuControllerProvider).config);
    });

    _positionSub = engine.positionStream.listen(_onPositionTick);
  }

  @override
  void dispose() {
    _positionSub?.cancel();
    _playingSub?.cancel();
    _rateSub?.cancel();
    super.dispose();
  }

  DanmakuOption _buildOption(DanmakuDisplayConfig config) {
    final safeRate = _currentRate > 0 ? _currentRate : 1.0;
    return DanmakuOption(
      fontSize: config.fontSize,
      area: config.area,
      duration: (config.durationSeconds / safeRate).clamp(2.0, 20.0),
      staticDuration: (5.0 / safeRate).clamp(1.5, 10.0),
      opacity: config.opacity,
      hideTop: config.hideTop,
      hideBottom: config.hideBottom,
      hideScroll: config.hideScroll,
      safeArea: true,
    );
  }

  void _applyOption(DanmakuDisplayConfig config) {
    final ctrl = _canvasController;
    if (ctrl == null) return;
    ctrl.updateOption(_buildOption(config));
    if (!config.enabled) {
      ctrl.clear();
    }
  }

  /// Binary search returning the first index with `timeSeconds >= targetSec`.
  int _lowerBound(List<DanmakuComment> list, double targetSec) {
    var low = 0;
    var high = list.length;
    while (low < high) {
      final mid = (low + high) >> 1;
      if (list[mid].timeSeconds < targetSec) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    return low;
  }

  void _resetCursorForPosition(double positionSec) {
    _canvasController?.clear();
    _nextIndex = _lowerBound(_comments, positionSec);
    _lastPositionSec = positionSec;
  }

  void _onPositionTick(Duration position) {
    final ctrl = _canvasController;
    final danmakuState = ref.read(danmakuControllerProvider);
    if (ctrl == null || !danmakuState.config.enabled || _comments.isEmpty) {
      return;
    }

    final engine = ref.read(playerEngineProvider);
    if (!engine.isPlaying) {
      return;
    }

    final posSec = position.inMilliseconds / 1000.0;

    // Detect seek (backward jump or forward jump > 1.5s)
    if (_lastPositionSec < 0 ||
        posSec < _lastPositionSec ||
        (posSec - _lastPositionSec) > 1.5) {
      _resetCursorForPosition(posSec);
      return;
    }

    _lastPositionSec = posSec;

    // Emit up to 40 comments per tick to prevent burst stutter
    var emitted = 0;
    while (_nextIndex < _comments.length &&
        _comments[_nextIndex].timeSeconds <= posSec) {
      final item = _comments[_nextIndex];
      _nextIndex++;
      if (emitted < 40) {
        ctrl.addDanmaku(
          DanmakuContentItem<void>(
            item.text,
            color: Color(item.colorValue),
            type: switch (item.mode) {
              DanmakuMode.top => DanmakuItemType.top,
              DanmakuMode.bottom => DanmakuItemType.bottom,
              DanmakuMode.scroll => DanmakuItemType.scroll,
            },
          ),
        );
        emitted++;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final danmakuState = ref.watch(danmakuControllerProvider);

    ref.listen<DanmakuState>(danmakuControllerProvider, (prev, next) {
      if (!identical(prev?.comments, next.comments)) {
        _comments = next.comments;
        final posSec =
            ref.read(playerEngineProvider).currentPosition.inMilliseconds /
                1000.0;
        _resetCursorForPosition(posSec);
      }
      if (prev?.config != next.config) {
        _applyOption(next.config);
      }
    });

    if (!danmakuState.config.enabled) {
      return const SizedBox.shrink();
    }

    return IgnorePointer(
      child: DanmakuScreen<void>(
        option: _buildOption(danmakuState.config),
        createdController: (controller) {
          _canvasController = controller;
          _comments = danmakuState.comments;
          final engine = ref.read(playerEngineProvider);
          final posSec = engine.currentPosition.inMilliseconds / 1000.0;
          _resetCursorForPosition(posSec);
          if (!engine.isPlaying) {
            controller.pause();
          }
        },
      ),
    );
  }
}
