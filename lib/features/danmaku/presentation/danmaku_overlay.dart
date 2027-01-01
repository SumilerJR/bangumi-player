import 'dart:async';

import 'package:canvas_danmaku/canvas_danmaku.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../player/presentation/player_controller.dart';
import '../domain/chinese_script_converter.dart';
import '../domain/danmaku_filter.dart';
import '../domain/danmaku_models.dart';
import 'danmaku_controller.dart';

class _StashedDanmaku {
  _StashedDanmaku({
    required this.item,
    required this.stashedAtMs,
  });

  final DanmakuItem<DanmakuComment> item;
  final int stashedAtMs;
}

/// 基于 `canvas_danmaku` 的同步弹幕叠加层：
/// - 勾选/取消勾选任意弹幕源：仅即时隐藏/恢复该来源的在屏弹幕，绝不清空或重置其余正在滚动的弹幕；
/// - 开关全局弹幕：保持底层时间轴连续推进，0 延迟显隐切换，不从头空屏重装；
/// - 切换「按弹幕源颜色区分」：在屏弹幕原地实时换色；
/// - 快退 / 快进 / 拖拽进度条 / 调整时间轴偏移：按既有有序弹幕列表二分定位当前时间窗口，
///   将本应在屏的滚动弹幕精确还原到对应横向进度与防重叠轨道，避免清空后重新从右边缘爬出。
class DanmakuOverlay extends ConsumerStatefulWidget {
  const DanmakuOverlay({super.key});

  @override
  ConsumerState<DanmakuOverlay> createState() => _DanmakuOverlayState();
}

class _DanmakuOverlayState extends ConsumerState<DanmakuOverlay> {
  /// 单次 Seek 回填窗口内的最大弹幕条数（高能弹幕雨场景下均匀抽样，避免瞬时创建过多纹理卡顿）。
  static const int _maxSeekBackfillCount = 60;

  /// 回填滚动弹幕在同一轨道上的最小水平安全间距（逻辑像素）。
  static const double _minTrackHorizontalGap = 16.0;

  DanmakuController<DanmakuComment>? _canvasController;
  StreamSubscription<Duration>? _positionSub;
  StreamSubscription<bool>? _playingSub;
  StreamSubscription<double>? _rateSub;

  /// 被用户临时取消勾选的在屏弹幕暂存池（短时间内重新勾选可原位恢复滚动，超时自动释放纹理）。
  final List<_StashedDanmaku> _stashedScrollItems = [];
  final List<_StashedDanmaku> _stashedStaticItems = [];

  List<DanmakuComment> _comments = const [];
  int _nextIndex = 0;
  double _lastPositionSec = double.negativeInfinity;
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
    _disposeAllStashed();
    super.dispose();
  }

  void _disposeAllStashed() {
    for (final entry in _stashedScrollItems) {
      entry.item.dispose();
    }
    _stashedScrollItems.clear();
    for (final entry in _stashedStaticItems) {
      entry.item.dispose();
    }
    _stashedStaticItems.clear();
  }

  void _pruneExpiredStashed(DanmakuDisplayConfig config) {
    if (_stashedScrollItems.isEmpty && _stashedStaticItems.isEmpty) return;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final maxAgeMs = ((config.durationSeconds + 6.0) * 1000).round();
    _stashedScrollItems.removeWhere((entry) {
      final expired = (nowMs - entry.stashedAtMs) > maxAgeMs;
      if (expired) entry.item.dispose();
      return expired;
    });
    _stashedStaticItems.removeWhere((entry) {
      final expired = (nowMs - entry.stashedAtMs) > maxAgeMs;
      if (expired) entry.item.dispose();
      return expired;
    });
  }

  DanmakuOption _buildOption(DanmakuDisplayConfig config) {
    final safeRate = _currentRate > 0 ? _currentRate : 1.0;
    return DanmakuOption(
      fontSize: config.fontSize,
      fontWeight: config.fontWeight,
      strokeWidth: config.strokeWidth,
      area: config.area,
      duration: (config.durationSeconds / safeRate).clamp(2.0, 20.0),
      staticDuration: (5.0 / safeRate).clamp(1.5, 10.0),
      opacity: config.enabled ? config.opacity : 0.0,
      hideTop: config.hideTop,
      hideBottom: config.hideBottom,
      hideScroll: config.hideScroll,
      safeArea: true,
    );
  }

  Color _resolveItemColor(DanmakuComment item, DanmakuDisplayConfig config) {
    if (config.colorBySource && item.sourceColorValue != null) {
      return Color(item.sourceColorValue!);
    }
    return Color(item.colorValue);
  }

  String _resolveItemText(DanmakuComment item, DanmakuDisplayConfig config) {
    if (!config.convertToSimplified) return item.text;
    return ChineseScriptConverter.toSimplified(item.text);
  }

  void _applyOption(DanmakuDisplayConfig config) {
    final ctrl = _canvasController;
    if (ctrl == null) return;
    ctrl.updateOption(_buildOption(config));
  }

  /// 在不清空任何在屏弹幕的前提下立即触发画布重绘（兼容视频暂停状态下的勾选/换色即时反馈）。
  void _forceCanvasRepaint(DanmakuDisplayConfig config) {
    final ctrl = _canvasController;
    if (ctrl == null) return;
    final base = _buildOption(config);
    ctrl.updateOption(base.copyWith(massiveMode: !base.massiveMode));
    ctrl.updateOption(base);
  }

  /// 二分查找第一个 `timeSeconds >= targetSec` 的弹幕下标。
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

  /// 二分查找第一个 `timeSeconds > targetSec` 的弹幕下标。
  int _upperBound(List<DanmakuComment> list, double targetSec) {
    var low = 0;
    var high = list.length;
    while (low < high) {
      final mid = (low + high) >> 1;
      if (list[mid].timeSeconds <= targetSec) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    return low;
  }

  /// 按 `canvas_danmaku` 内部相同规则计算滚动弹幕轨道 Y 坐标，用于 Seek 回填时无重叠排轨。
  List<double> _computeScrollTrackYPositions(
    DanmakuOption option,
    double viewHeight,
  ) {
    if (viewHeight <= 0) return const [];
    final tp = TextPainter(
      text: TextSpan(
        text: '弹幕',
        style: TextStyle(
          fontSize: option.fontSize,
          height: option.lineHeight,
          fontFamily: option.fontFamily,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final lineHeight = tp.height;
    tp.dispose();
    if (lineHeight <= 0) return const [];
    var trackCount = (viewHeight * option.area / lineHeight).floor();
    if (option.safeArea && option.area == 1.0) {
      trackCount -= 1;
    }
    if (trackCount <= 0) return const [];
    return List<double>.generate(
      trackCount,
      (i) => i * lineHeight,
      growable: false,
    );
  }

  /// 清空画布并同步游标（用于切集或置空场景，不做回填）。
  void _hardResetForPosition(double positionSec) {
    _disposeAllStashed();
    _canvasController?.clear();
    _nextIndex = _lowerBound(_comments, positionSec);
    _lastPositionSec = positionSec;
  }

  /// 进度回退 / 前跳 / 调整时间轴偏移时，清空旧弹幕并从有序 `_comments` 中零额外内存回填
  /// 当前时刻本应在屏的弹幕，将滚动弹幕直接定位到对应横向进度与防重叠轨道。
  void _resetAndBackfillForPosition(
    double positionSec,
    DanmakuDisplayConfig config, {
    bool repaintNow = false,
  }) {
    _disposeAllStashed();
    final ctrl = _canvasController;
    if (ctrl == null) {
      _nextIndex = _upperBound(_comments, positionSec);
      _lastPositionSec = positionSec;
      return;
    }

    ctrl.clear();
    final endIndex = _upperBound(_comments, positionSec);
    _nextIndex = endIndex;
    _lastPositionSec = positionSec;

    final viewWidth = ctrl.viewWidth;
    final viewHeight = ctrl.viewHeight;
    if (_comments.isEmpty || viewWidth <= 0 || viewHeight <= 0) {
      if (repaintNow) _forceCanvasRepaint(config);
      return;
    }

    final option = ctrl.option;
    final safeRate = _currentRate > 0 ? _currentRate : 1.0;
    // 单条弹幕在视频时间轴上的可见窗口（与倍速联动后的画布穿越时长严格一致）
    final scrollVideoDurationSec = (option.duration * safeRate).clamp(1.0, 60.0);
    // 静态顶/底弹幕因 canvas_danmaku 未暴露内部帧时钟，仅回填最近半窗口以避免残留过久
    final staticBackfillSec =
        (option.staticDuration * safeRate * 0.5).clamp(1.0, 5.0);

    final windowStart = positionSec - scrollVideoDurationSec;
    final startIndex = _upperBound(_comments, windowStart);
    if (startIndex >= endIndex) {
      if (repaintNow) _forceCanvasRepaint(config);
      return;
    }

    final filter = CompiledDanmakuFilter.fromConfig(config);
    var candidates = <DanmakuComment>[];
    for (var i = startIndex; i < endIndex; i++) {
      final item = _comments[i];
      if (filter.isBlocked(item)) continue;
      switch (item.mode) {
        case DanmakuMode.scroll:
          if (config.hideScroll) continue;
          candidates.add(item);
        case DanmakuMode.top:
          if (config.hideTop) continue;
          if ((positionSec - item.timeSeconds) <= staticBackfillSec) {
            candidates.add(item);
          }
        case DanmakuMode.bottom:
          if (config.hideBottom) continue;
          if ((positionSec - item.timeSeconds) <= staticBackfillSec) {
            candidates.add(item);
          }
      }
    }

    if (candidates.isEmpty) {
      if (repaintNow) _forceCanvasRepaint(config);
      return;
    }

    // 高能弹幕雨场景下按时间跨度均匀抽样，保持整屏左中右分布均衡
    if (candidates.length > _maxSeekBackfillCount) {
      final sampled = <DanmakuComment>[];
      final lastIdx = candidates.length - 1;
      for (var i = 0; i < _maxSeekBackfillCount; i++) {
        final idx = (i * lastIdx) ~/ (_maxSeekBackfillCount - 1);
        sampled.add(candidates[idx]);
      }
      candidates = sampled;
    }

    final trackYs = _computeScrollTrackYPositions(option, viewHeight);
    final placedScroll = <DanmakuItem<DanmakuComment>>[];

    double? findScrollTrackY({
      required DanmakuComment comment,
      required double targetX,
      required double itemWidth,
    }) {
      for (final trackY in trackYs) {
        var blocked = false;
        for (final other in placedScroll) {
          if ((other.yPosition - trackY).abs() > 0.5) continue;
          // 1. 当前瞬时横向区间不能重叠
          final overlapsNow =
              targetX < (other.xPosition + other.width + _minTrackHorizontalGap) &&
              (targetX + itemWidth + _minTrackHorizontalGap) > other.xPosition;
          if (overlapsNow) {
            blocked = true;
            break;
          }
          // 2. 追及校验：后发弹幕在先发弹幕尾部离屏前不能追上它
          final otherMeta = other.content.extra;
          if (otherMeta != null) {
            final dt = comment.timeSeconds - otherMeta.timeSeconds;
            final progressAtOtherExit =
                ((scrollVideoDurationSec - dt) / scrollVideoDurationSec)
                    .clamp(0.0, 1.0);
            final candidateXAtOtherExit =
                viewWidth - progressAtOtherExit * (viewWidth + itemWidth);
            if (candidateXAtOtherExit < _minTrackHorizontalGap) {
              blocked = true;
              break;
            }
          }
        }
        if (!blocked) return trackY;
      }
      return null;
    }

    // 按时间从早到晚依次回填，先放置靠左的早发弹幕，再防重叠排布后续弹幕
    for (final item in candidates) {
      final effectiveColor = _resolveItemColor(item, config);
      final effectiveText = _resolveItemText(item, config);
      final itemType = switch (item.mode) {
        DanmakuMode.top => DanmakuItemType.top,
        DanmakuMode.bottom => DanmakuItemType.bottom,
        DanmakuMode.scroll => DanmakuItemType.scroll,
      };

      final prevScrollLen = ctrl.scrollDanmaku.length;
      ctrl.addDanmaku(
        DanmakuContentItem<DanmakuComment>(
          effectiveText,
          color: effectiveColor,
          extra: item,
          type: itemType,
        ),
      );

      if (itemType == DanmakuItemType.scroll &&
          ctrl.scrollDanmaku.length > prevScrollLen) {
        final added = ctrl.scrollDanmaku.last;
        final elapsedSec =
            (positionSec - item.timeSeconds).clamp(0.0, scrollVideoDurationSec);
        final progress = elapsedSec / scrollVideoDurationSec;
        final targetX = viewWidth - progress * (viewWidth + added.width);
        if (targetX <= -added.width) {
          ctrl.scrollDanmaku.removeLast().dispose();
          continue;
        }
        final clampedX = targetX.clamp(-added.width + 1.0, viewWidth);
        final chosenY = findScrollTrackY(
          comment: item,
          targetX: clampedX,
          itemWidth: added.width,
        );
        if (chosenY == null && !option.massiveMode) {
          ctrl.scrollDanmaku.removeLast().dispose();
          continue;
        }
        added
          ..xPosition = clampedX
          ..yPosition = chosenY ?? added.yPosition;
        placedScroll.add(added);
      }
    }

    if (repaintNow) {
      _forceCanvasRepaint(config);
    }
  }

  /// 无损对齐游标：仅将下一条待发射指针定位至当前时间点，保留屏幕上所有正在滚动的弹幕。
  void _alignCursorWithoutClear(double positionSec) {
    _nextIndex = _lowerBound(_comments, positionSec);
    if (_lastPositionSec == double.negativeInfinity) {
      _lastPositionSec = positionSec;
    }
  }

  /// 同步单源勾选/取消勾选/删除变更：只对变更源的在屏弹幕做原位隐藏或恢复，不影响其余源滚动。
  void _syncInFlightTrackVisibility(DanmakuState next) {
    final ctrl = _canvasController;
    if (ctrl == null) return;

    _pruneExpiredStashed(next.config);
    final allTrackIds = {for (final t in next.tracks) t.id};
    final enabledTrackIds = {
      for (final t in next.tracks)
        if (t.enabled) t.id,
    };
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    var mutated = false;

    // 1. 彻底移除已被用户点「×」删除的弹幕源纹理
    bool purgeDeleted(DanmakuItem<DanmakuComment> item) {
      final sid = item.content.extra?.sourceId;
      if (sid != null && !allTrackIds.contains(sid)) {
        item.dispose();
        mutated = true;
        return true;
      }
      return false;
    }

    ctrl.scrollDanmaku.removeWhere(purgeDeleted);
    ctrl.staticDanmaku.removeWhere(purgeDeleted);
    _stashedScrollItems.removeWhere((e) => purgeDeleted(e.item));
    _stashedStaticItems.removeWhere((e) => purgeDeleted(e.item));

    // 2. 将刚刚取消勾选的弹幕源或新命中过滤规则的在屏弹幕移入暂存池（立即从画面消失，其余源继续平滑滚动）
    final filter = CompiledDanmakuFilter.fromConfig(next.config);
    bool shouldHide(DanmakuItem<DanmakuComment> item) {
      final meta = item.content.extra;
      if (meta == null) return false;
      final sid = meta.sourceId;
      if (sid != null && !enabledTrackIds.contains(sid)) return true;
      return filter.isBlocked(meta);
    }

    ctrl.scrollDanmaku.removeWhere((item) {
      if (shouldHide(item)) {
        _stashedScrollItems.add(
          _StashedDanmaku(item: item, stashedAtMs: nowMs),
        );
        mutated = true;
        return true;
      }
      return false;
    });
    ctrl.staticDanmaku.removeWhere((item) {
      if (shouldHide(item)) {
        _stashedStaticItems.add(
          _StashedDanmaku(item: item, stashedAtMs: nowMs),
        );
        mutated = true;
        return true;
      }
      return false;
    });

    // 3. 若用户重新勾选了弹幕源或取消了过滤规则，将尚未过期的在屏弹幕原位恢复回滚动列表
    _stashedScrollItems.removeWhere((entry) {
      if (!shouldHide(entry.item)) {
        ctrl.scrollDanmaku.add(entry.item);
        mutated = true;
        return true;
      }
      return false;
    });
    _stashedStaticItems.removeWhere((entry) {
      if (!shouldHide(entry.item)) {
        ctrl.staticDanmaku.add(entry.item);
        mutated = true;
        return true;
      }
      return false;
    });

    if (mutated) {
      _forceCanvasRepaint(next.config);
    }
  }

  /// 切换「按弹幕源颜色区分」时，原地刷新所有在屏与暂存弹幕的颜色位图，无需清空重跑。
  void _recolorInFlightItems(DanmakuDisplayConfig config) {
    final ctrl = _canvasController;
    if (ctrl == null) return;
    var changed = false;

    void recolorItem(DanmakuItem<DanmakuComment> item) {
      final meta = item.content.extra;
      if (meta == null) return;
      final nextColor = _resolveItemColor(meta, config);
      if (item.content.color != nextColor) {
        item.content.color = nextColor;
        // 释放旧颜色位图缓存，下一帧由 Painter 在当前 (x, y) 原位重绘新颜色文字
        item.dispose();
        changed = true;
      }
    }

    for (final item in ctrl.scrollDanmaku) {
      recolorItem(item);
    }
    for (final item in ctrl.staticDanmaku) {
      recolorItem(item);
    }
    for (final entry in _stashedScrollItems) {
      recolorItem(entry.item);
    }
    for (final entry in _stashedStaticItems) {
      recolorItem(entry.item);
    }

    if (changed) {
      _forceCanvasRepaint(config);
    }
  }

  /// 切换「繁体弹幕转简体」开关时，原地无缝替换所有在屏与暂存弹幕文本，不清空画布也不重置滚动位置。
  void _retextInFlightItems(DanmakuDisplayConfig config) {
    final ctrl = _canvasController;
    if (ctrl == null) return;
    var changed = false;

    DanmakuItem<DanmakuComment> transformItem(
      DanmakuItem<DanmakuComment> oldItem,
    ) {
      final meta = oldItem.content.extra;
      if (meta == null) return oldItem;
      final nextText = _resolveItemText(meta, config);
      if (nextText == oldItem.content.text) return oldItem;
      oldItem.dispose();
      changed = true;
      return DanmakuItem<DanmakuComment>(
        content: DanmakuContentItem<DanmakuComment>(
          nextText,
          color: _resolveItemColor(meta, config),
          extra: meta,
          type: oldItem.content.type,
        ),
        xPosition: oldItem.xPosition,
        yPosition: oldItem.yPosition,
        width: oldItem.width,
        height: oldItem.height,
        drawTick: oldItem.drawTick,
      )
        ..expired = oldItem.expired
        ..suspend = oldItem.suspend;
    }

    for (var i = 0; i < ctrl.scrollDanmaku.length; i++) {
      ctrl.scrollDanmaku[i] = transformItem(ctrl.scrollDanmaku[i]);
    }
    for (var i = 0; i < ctrl.staticDanmaku.length; i++) {
      ctrl.staticDanmaku[i] = transformItem(ctrl.staticDanmaku[i]);
    }
    for (var i = 0; i < _stashedScrollItems.length; i++) {
      final entry = _stashedScrollItems[i];
      final nextItem = transformItem(entry.item);
      if (!identical(nextItem, entry.item)) {
        _stashedScrollItems[i] = _StashedDanmaku(
          item: nextItem,
          stashedAtMs: entry.stashedAtMs,
        );
      }
    }
    for (var i = 0; i < _stashedStaticItems.length; i++) {
      final entry = _stashedStaticItems[i];
      final nextItem = transformItem(entry.item);
      if (!identical(nextItem, entry.item)) {
        _stashedStaticItems[i] = _StashedDanmaku(
          item: nextItem,
          stashedAtMs: entry.stashedAtMs,
        );
      }
    }

    if (changed) {
      _forceCanvasRepaint(config);
    }
  }

  void _onPositionTick(Duration position) {
    final ctrl = _canvasController;
    final danmakuState = ref.read(danmakuControllerProvider);
    if (ctrl == null || _comments.isEmpty) {
      return;
    }

    final engine = ref.read(playerEngineProvider);
    final posSec =
        (position.inMilliseconds / 1000.0) -
        danmakuState.config.timeOffsetSeconds;

    final isSeekJump = _lastPositionSec == double.negativeInfinity ||
        posSec < (_lastPositionSec - 0.15) ||
        (posSec - _lastPositionSec) > 1.5;

    if (!engine.isPlaying) {
      // 暂停态下按左/右键或拖拽进度条跳转时，同步回填并重绘目标时刻的在屏弹幕
      if (isSeekJump || (posSec - _lastPositionSec).abs() > 0.05) {
        _resetAndBackfillForPosition(
          posSec,
          danmakuState.config,
          repaintNow: true,
        );
      }
      return;
    }

    _pruneExpiredStashed(danmakuState.config);

    // 检测快退、快进或拖拽进度条（后退 > 0.15s 或大幅前跳 > 1.5s）时回填当前时间窗口在屏弹幕
    if (isSeekJump) {
      _resetAndBackfillForPosition(posSec, danmakuState.config);
      return;
    }

    _lastPositionSec = posSec;

    // 即使当前处于全局隐藏态（enabled == false），仍保持发射与游标同步（画布 opacity 为 0 零绘制开销），
    // 这样用户再次点开弹幕开关时屏幕上立刻呈现当前时间窗口正在流动的弹幕，无需从右侧边缘重新起步。
    final filter = CompiledDanmakuFilter.fromConfig(danmakuState.config);
    var emitted = 0;
    while (_nextIndex < _comments.length &&
        _comments[_nextIndex].timeSeconds <= posSec) {
      final item = _comments[_nextIndex];
      _nextIndex++;
      if (filter.isBlocked(item)) continue;
      if (emitted < 40) {
        final effectiveColor = _resolveItemColor(item, danmakuState.config);
        final effectiveText = _resolveItemText(item, danmakuState.config);
        ctrl.addDanmaku(
          DanmakuContentItem<DanmakuComment>(
            effectiveText,
            color: effectiveColor,
            extra: item,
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
      final posSec =
          (ref.read(playerEngineProvider).currentPosition.inMilliseconds /
              1000.0) -
          next.config.timeOffsetSeconds;

      // 1. 切换新视频文件或强制刷新重装初始置空时，彻底清空画布
      final resetToEmpty =
          next.tracks.isEmpty &&
          next.comments.isEmpty &&
          (prev?.tracks.isNotEmpty == true || prev?.comments.isNotEmpty == true);
      if (resetToEmpty) {
        _comments = const [];
        _hardResetForPosition(posSec);
        return;
      }

      // 2. 调整时间偏移时需按新时间轴重定位并即时回填在屏弹幕
      final offsetChanged =
          prev?.config.timeOffsetSeconds != next.config.timeOffsetSeconds;
      final filterRuleChanged =
          prev?.config.hideColor != next.config.hideColor ||
          prev?.config.blockRules != next.config.blockRules ||
          prev?.config.convertToSimplified != next.config.convertToSimplified;
      if (offsetChanged) {
        _comments = next.comments;
        _resetAndBackfillForPosition(
          posSec,
          next.config,
          repaintNow: !ref.read(playerEngineProvider).isPlaying,
        );
      } else if (!identical(prev?.tracks, next.tracks) ||
          !identical(prev?.comments, next.comments) ||
          filterRuleChanged) {
        // 3. 首次加载到非 0 进度（如断点续播）且画布为空时，直接回填当前时间窗口在屏弹幕；
        //    其余单源勾选/取消勾选、删除单源、过滤规则变更或增量新源到达：原位过滤 + 无损更新游标，绝不 clear()
        final isInitialLoadToEmptyCanvas =
            (prev?.comments.isEmpty ?? true) &&
            next.comments.isNotEmpty &&
            (_canvasController?.scrollDanmaku.isEmpty ?? false) &&
            (_canvasController?.staticDanmaku.isEmpty ?? false);
        _comments = next.comments;
        if (isInitialLoadToEmptyCanvas && posSec > 0) {
          _resetAndBackfillForPosition(
            posSec,
            next.config,
            repaintNow: !ref.read(playerEngineProvider).isPlaying,
          );
        } else {
          _syncInFlightTrackVisibility(next);
          _alignCursorWithoutClear(posSec);
        }
      }

      // 4. 繁体转简体开关变化：原地无缝刷新在屏弹幕文字
      if (prev?.config.convertToSimplified != next.config.convertToSimplified) {
        _retextInFlightItems(next.config);
      }

      // 5. 按弹幕源颜色区分开关变化：原地实时换色
      if (prev?.config.colorBySource != next.config.colorBySource) {
        _recolorInFlightItems(next.config);
      }

      // 6. 其余显示参数（全局显隐、透明度、字号、描边、字重、显示区域、顶/底/滚动屏蔽）平滑更新
      if (prev?.config != next.config) {
        final typographyChanged =
            prev?.config.fontSize != next.config.fontSize ||
            prev?.config.strokeWidth != next.config.strokeWidth ||
            prev?.config.fontWeight != next.config.fontWeight;
        if (typographyChanged) {
          for (final entry in _stashedScrollItems) {
            entry.item.dispose();
          }
          for (final entry in _stashedStaticItems) {
            entry.item.dispose();
          }
        }
        _applyOption(next.config);
      }
    });

    // 弹幕画布常驻挂载并通过 Opacity 瞬时显隐，避免开关弹幕时销毁重建导致重头加载。
    return ExcludeSemantics(
      child: IgnorePointer(
        child: Opacity(
          opacity: danmakuState.config.enabled ? 1.0 : 0.0,
          child: DanmakuScreen<DanmakuComment>(
            option: _buildOption(danmakuState.config),
            createdController: (controller) {
              _canvasController = controller;
              _comments = danmakuState.comments;
              final engine = ref.read(playerEngineProvider);
              final posSec =
                  (engine.currentPosition.inMilliseconds / 1000.0) -
                  danmakuState.config.timeOffsetSeconds;
              _alignCursorWithoutClear(posSec);
              if (!engine.isPlaying) {
                controller.pause();
              }
            },
          ),
        ),
      ),
    );
  }
}
