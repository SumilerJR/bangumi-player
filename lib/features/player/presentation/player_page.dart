import 'dart:async';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/gestures.dart'
    show
        PointerPanZoomEndEvent,
        PointerPanZoomStartEvent,
        PointerPanZoomUpdateEvent,
        PointerScrollEvent,
        PointerSignalEvent;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:path/path.dart' as p;
import 'package:window_manager/window_manager.dart';

import '../../../app/bangumi_popup_menu.dart';
import '../../../app/bangumi_theme.dart';
import '../../../app/bangumi_toast.dart';
import '../../../core/database/app_database.dart';
import '../../../core/player/player_engine.dart';
import '../../../core/player/video_screenshot_service.dart';
import '../../../core/utils/external_url_launcher.dart';
import '../../bangumi/data/bangumi_api_service.dart';
import '../../bangumi/data/bangumi_comments_repository.dart';
import '../../bangumi/data/bangumi_subject_detail_service.dart';
import '../../bangumi/domain/bangumi_comment_models.dart';
import '../../bangumi/domain/bangumi_models.dart';
import '../../bangumi/presentation/bangumi_comment_widgets.dart';
import '../../danmaku/data/danmaku_repository.dart';
import '../../danmaku/presentation/danmaku_controller.dart';
import '../../danmaku/presentation/danmaku_filter_dialog.dart';
import '../../danmaku/presentation/danmaku_overlay.dart';
import '../../danmaku/presentation/danmaku_search_dialog.dart';
import '../../danmaku/presentation/danmaku_settings_sheet.dart';
import '../../library/domain/local_episode_counts.dart';
import '../../library/presentation/local_episode_tile.dart';
import '../../settings/domain/app_shortcuts.dart';
import '../../settings/presentation/settings_controller.dart';
import 'player_controller.dart';
import 'player_controls_overlay.dart';

enum _SideTab {
  danmaku('弹幕'),
  episodes('选集'),
  comments('吐槽');

  const _SideTab(this.label);
  final String label;
}

typedef _PlaybackDiscussionKey = ({
  String filePath,
  int? bgmEpisodeId,
  int? bgmSubjectId,
  String? subjectTitle,
  double? episodeSort,
});

final _playerEpisodeDiscussionProvider = FutureProvider.autoDispose
    .family<ResolvedEpisodeDiscussion?, _PlaybackDiscussionKey>((ref, key) {
      return ref
          .watch(bangumiCommentsRepositoryProvider)
          .resolveAndFetchForPlayback(
            bgmEpisodeId: key.bgmEpisodeId,
            bgmSubjectId: key.bgmSubjectId,
            subjectTitle: key.subjectTitle,
            filePath: key.filePath,
            episodeSort: key.episodeSort,
          );
    }, retry: (_, _) => null);

/// 按 Bangumi 条目 ID 懒加载并内存缓存正片与 SP 章节列表，
/// 供播放页右侧「选集」工作台展示每集官方中文/原名集名。
/// 优先复用番剧详情页已缓存的章节数据（零网络请求）；未命中时单次拉取全部分类避免发两次请求。
final playerPlaylistEpisodesProvider =
    FutureProvider.family<List<BangumiEpisode>, int>((ref, subjectId) async {
      if (subjectId <= 0) return const <BangumiEpisode>[];
      if (ref.read(subjectDetailProvider(subjectId).exists)) {
        final cached = ref.read(subjectDetailProvider(subjectId)).asData?.value;
        if (cached != null && cached.episodes.isNotEmpty) {
          return List<BangumiEpisode>.unmodifiable([
            for (final ep in cached.episodes)
              if (ep.type == 0 || ep.type == 1)
                BangumiEpisode(
                  id: ep.id,
                  subjectId: ep.subjectId,
                  type: ep.type,
                  sort: ep.sort,
                  name: ep.name,
                  nameCn: ep.nameCn,
                ),
          ]);
        }
      }
      final api = BangumiApiService(
        ref.watch(publicBangumiDioProvider),
        apiMode: ref.watch(bangumiApiModeProvider),
      );
      try {
        final all = await api.getAllEpisodes(subjectId);
        return List<BangumiEpisode>.unmodifiable(
          all.where((ep) => ep.type == 0 || ep.type == 1),
        );
      } catch (_) {
        return const <BangumiEpisode>[];
      }
    }, retry: (_, _) => null);

class PlayerPage extends ConsumerStatefulWidget {
  const PlayerPage({super.key, this.initialFilePath});

  final String? initialFilePath;

  @override
  ConsumerState<PlayerPage> createState() => _PlayerPageState();
}

class _PlayerPageState extends ConsumerState<PlayerPage> {
  final FocusNode _focusNode = FocusNode();
  final GlobalKey _videoCaptureKey = GlobalKey();
  final GlobalKey _danmakuCaptureKey = GlobalKey();
  Timer? _hideTimer;
  static const Duration _holdForwardThreshold = Duration(milliseconds: 250);

  bool _controlsVisible = false;
  bool _isPointerInsideStage = false;
  bool _isOverlayPopoverOpen = false;
  bool _isDragging = false;
  bool _isCapturingScreenshot = false;
  bool _volumeHudVisible = false;
  double _volumeHudValue = 100.0;
  Timer? _volumeHudTimer;
  double _wheelVolumeAccumulator = 0.0;
  DateTime? _lastWheelScrollAt;
  Duration? _lastWheelEventTimestamp;
  bool _showSideWorkbench = true;
  _SideTab _activeTab = _SideTab.danmaku;
  int _centerFeedbackSeq = 0;
  IconData? _centerFeedbackIcon;
  int _shutterFlashSeq = 0;
  Timer? _holdForwardTimer;
  bool _holdForwardKeyDown = false;
  bool _holdForwardActive = false;
  double? _rateBeforeHoldForward;
  bool _pausedBeforeHoldForward = false;

  @override
  void initState() {
    super.initState();
    _focusNode.addListener(_handleStageFocusChanged);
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
    _volumeHudTimer?.cancel();
    _holdForwardTimer?.cancel();
    _holdForwardTimer = null;
    if (_holdForwardActive) {
      final restoreRate = _rateBeforeHoldForward ?? 1.0;
      final restorePaused = _pausedBeforeHoldForward;
      _holdForwardActive = false;
      _holdForwardKeyDown = false;
      _rateBeforeHoldForward = null;
      _pausedBeforeHoldForward = false;
      try {
        final engine = ref.read(playerEngineProvider);
        unawaited(engine.setRate(restoreRate));
        if (restorePaused) {
          unawaited(engine.pause());
        }
      } catch (_) {}
    }
    _focusNode.removeListener(_handleStageFocusChanged);
    _hideTimer?.cancel();
    _focusNode.dispose();
    super.dispose();
  }

  void _handleStageFocusChanged() {
    if (!_focusNode.hasFocus && (_holdForwardKeyDown || _holdForwardActive)) {
      _endHoldForward();
    }
  }

  bool _matchesBindingModifiers(ShortcutBinding binding) {
    final kb = HardwareKeyboard.instance;
    return kb.isControlPressed == binding.control &&
        kb.isShiftPressed == binding.shift &&
        kb.isAltPressed == binding.alt &&
        kb.isMetaPressed == binding.meta;
  }

  void _beginHoldForward() {
    _holdForwardTimer = null;
    if (!mounted || !_holdForwardKeyDown) return;
    final viewState = ref.read(playerControllerProvider);
    if (viewState.filePath == null || viewState.isPreparing) {
      _holdForwardKeyDown = false;
      return;
    }
    final engine = ref.read(playerEngineProvider);
    final controller = ref.read(playerControllerProvider.notifier);
    _rateBeforeHoldForward = engine.currentRate > 0 ? engine.currentRate : 1.0;
    _pausedBeforeHoldForward = !engine.isPlaying;
    setState(() => _holdForwardActive = true);
    unawaited(controller.setRate(viewState.holdSpeedRate));
    if (_pausedBeforeHoldForward) {
      unawaited(engine.play());
    }
  }

  void _endHoldForward() {
    _holdForwardTimer?.cancel();
    _holdForwardTimer = null;
    _holdForwardKeyDown = false;
    if (!_holdForwardActive) return;
    final restoreRate = _rateBeforeHoldForward ?? 1.0;
    final restorePaused = _pausedBeforeHoldForward;
    _rateBeforeHoldForward = null;
    _pausedBeforeHoldForward = false;
    if (mounted) {
      setState(() => _holdForwardActive = false);
    } else {
      _holdForwardActive = false;
    }
    final controller = ref.read(playerControllerProvider.notifier);
    unawaited(controller.setRate(restoreRate));
    if (restorePaused) {
      unawaited(ref.read(playerEngineProvider).pause());
    }
  }

  KeyEventResult _handleStageKeyEvent(FocusNode node, KeyEvent event) {
    final shortcuts = ref.read(appShortcutsProvider);
    final forwardBinding = shortcuts.bindingOf(AppShortcutAction.seekForward);

    if (event is KeyUpEvent &&
        _holdForwardKeyDown &&
        event.logicalKey == forwardBinding.trigger) {
      _holdForwardTimer?.cancel();
      _holdForwardTimer = null;
      _holdForwardKeyDown = false;
      if (_holdForwardActive) {
        _endHoldForward();
      } else {
        unawaited(
          ref.read(playerControllerProvider.notifier).seekSmallForward(),
        );
      }
      return KeyEventResult.handled;
    }

    if (event is KeyRepeatEvent &&
        _holdForwardKeyDown &&
        event.logicalKey == forwardBinding.trigger) {
      return KeyEventResult.handled;
    }

    if (event is KeyDownEvent &&
        event.logicalKey == forwardBinding.trigger &&
        _matchesBindingModifiers(forwardBinding)) {
      if (_isEditingTextInput && !forwardBinding.hasPrimaryModifier) {
        return KeyEventResult.ignored;
      }
      final viewState = ref.read(playerControllerProvider);
      if (viewState.filePath == null || viewState.isPreparing) {
        return KeyEventResult.ignored;
      }
      if (!_holdForwardKeyDown) {
        _holdForwardKeyDown = true;
        _holdForwardActive = false;
        _holdForwardTimer?.cancel();
        _holdForwardTimer = Timer(_holdForwardThreshold, _beginHoldForward);
      }
      return KeyEventResult.handled;
    }

    return KeyEventResult.ignored;
  }

  void _showVolumeHud(double volume) {
    final clamped = volume.clamp(0.0, 100.0).toDouble();
    setState(() {
      _volumeHudValue = clamped;
      _volumeHudVisible = true;
    });
    _volumeHudTimer?.cancel();
    _volumeHudTimer = Timer(const Duration(milliseconds: 1100), () {
      if (!mounted) return;
      setState(() => _volumeHudVisible = false);
    });
  }

  bool _canAdjustVolumeByPointer() {
    if (_isOverlayPopoverOpen || ModalRoute.of(context)?.isCurrent == false) {
      return false;
    }
    return !ref.read(playerControllerProvider).isPreparing;
  }

  void _applyPointerVolumeDelta(double delta) {
    if (delta == 0.0) return;
    final engine = ref.read(playerEngineProvider);
    final controller = ref.read(playerControllerProvider.notifier);
    final next = (engine.currentVolume + delta).clamp(0.0, 100.0).toDouble();
    controller.setVolume(next);
    _showVolumeHud(next);
  }

  /// 视频画面上滚动物理鼠标滚轮调节音量（不弹出底部 OSD，右侧贴边竖条实时指示）：
  /// - 物理步进滚轮单格（`|dy| >= 10` 或间隔 `>= 60ms` 的单格慢滚，兼容 macOS Retina 慢滚 `1~5px` 小增量）立即步进 `±5%`；
  /// - 60Hz/120Hz 平滑滚轮连续微增量流（`< 60ms` 且 `|dy| < 10`）按 10px 累计步进 `±5%`。
  void _handleStagePointerSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent || !_canAdjustVolumeByPointer()) return;

    final dy = event.scrollDelta.dy;
    final dx = event.scrollDelta.dx;
    if (dy == 0 || dx.abs() > dy.abs()) return;

    final now = DateTime.now();
    final eventTs = event.timeStamp > Duration.zero ? event.timeStamp : null;
    final int elapsedMs;
    if (eventTs != null && _lastWheelEventTimestamp != null) {
      elapsedMs = (eventTs - _lastWheelEventTimestamp!).inMilliseconds.abs();
    } else if (_lastWheelScrollAt != null) {
      elapsedMs = now.difference(_lastWheelScrollAt!).inMilliseconds;
    } else {
      elapsedMs = 9999;
    }
    if (elapsedMs > 400) {
      _wheelVolumeAccumulator = 0.0;
    }
    _lastWheelScrollAt = now;
    if (eventTs != null) {
      _lastWheelEventTimestamp = eventTs;
    }

    if (dy.abs() >= 10.0 || elapsedMs >= 60) {
      _wheelVolumeAccumulator = 0.0;
      _applyPointerVolumeDelta(dy < 0 ? 5.0 : -5.0);
      return;
    }

    _wheelVolumeAccumulator += -dy;
    const fineStepPx = 10.0;
    if (_wheelVolumeAccumulator.abs() >= fineStepPx) {
      final steps = (_wheelVolumeAccumulator / fineStepPx).truncate();
      _wheelVolumeAccumulator -= steps * fineStepPx;
      _applyPointerVolumeDelta(steps * 5.0);
    }
  }

  void _handleStagePanZoomStart(PointerPanZoomStartEvent event) {
    _wheelVolumeAccumulator = 0.0;
    _lastWheelScrollAt = DateTime.now();
  }

  /// macOS 触控板双指上下滑动 / Magic Mouse / 平滑滚轮工具在 Flutter 中以 `PointerPanZoomUpdateEvent` 派发。
  void _handleStagePanZoomUpdate(PointerPanZoomUpdateEvent event) {
    if (!_canAdjustVolumeByPointer()) return;
    // 忽略双指捏合缩放与横向滑动
    if ((event.scale - 1.0).abs() > 0.02) return;
    final dy = event.panDelta.dy;
    final dx = event.panDelta.dx;
    if (dy == 0 || dx.abs() > dy.abs()) return;

    _wheelVolumeAccumulator += -dy;
    const trackpadStepPx = 14.0;
    if (_wheelVolumeAccumulator.abs() >= trackpadStepPx) {
      final steps = (_wheelVolumeAccumulator / trackpadStepPx).truncate();
      _wheelVolumeAccumulator -= steps * trackpadStepPx;
      _applyPointerVolumeDelta(steps * 5.0);
    }
  }

  void _handleStagePanZoomEnd(PointerPanZoomEndEvent event) {
    _wheelVolumeAccumulator = 0.0;
  }

  static const Duration _idleHideControlsDelay = Duration(milliseconds: 1500);

  void _onStagePointerEnterOrHover() {
    _isPointerInsideStage = true;
    if (!_controlsVisible) {
      setState(() => _controlsVisible = true);
    }
    // 窗口模式与全屏模式保持一致（无论播放还是暂停）：鼠标静止 1.5 秒后自动隐藏 OSD 浮层，移出画面立即隐藏。
    _scheduleIdleHide();
  }

  void _onStagePointerExit() {
    _isPointerInsideStage = false;
    _hideTimer?.cancel();
    // 若倍速/音量/画质等悬浮弹窗或菜单正处于打开状态，等待其关闭后再收起 OSD
    if (_isOverlayPopoverOpen || ModalRoute.of(context)?.isCurrent == false) {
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
      if (!mounted || _isPointerInsideStage || _isOverlayPopoverOpen) return;
      setState(() => _controlsVisible = false);
    });
  }

  void _scheduleIdleHide() {
    _hideTimer?.cancel();
    _hideTimer = Timer(_idleHideControlsDelay, () {
      if (!mounted) return;
      // 悬浮弹窗/子菜单打开期间保持 OSD 可见，待其关闭后再重新计时收起
      if (_isOverlayPopoverOpen || ModalRoute.of(context)?.isCurrent == false) {
        return;
      }
      if (_controlsVisible) {
        setState(() => _controlsVisible = false);
      }
    });
  }

  void _onOverlayPopoverOpenChanged(bool open) {
    _isOverlayPopoverOpen = open;
    if (open) {
      _hideTimer?.cancel();
      if (!_controlsVisible && mounted) {
        setState(() => _controlsVisible = true);
      }
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _isOverlayPopoverOpen) return;
      if (ModalRoute.of(context)?.isCurrent != true) return;
      if (!_isPointerInsideStage && _controlsVisible) {
        setState(() => _controlsVisible = false);
      } else if (_isPointerInsideStage && _controlsVisible) {
        _scheduleIdleHide();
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
          .suggestSearchQuery(filePath, parsedEpisode: viewState.parsedEpisode);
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

  void _openDanmakuSettings(BuildContext anchorContext) {
    showBangumiAnchoredPopover(
      anchorContext: anchorContext,
      maxWidth: 368,
      dark: false,
      builder: (_) => const DanmakuSettingsPopover(dark: false),
    );
  }

  bool get _isEditingTextInput =>
      FocusManager.instance.primaryFocus?.context?.widget is EditableText;

  Future<void> _openScreenshotDirectory() async {
    try {
      final prefs = ref.read(playbackPreferencesProvider).asData?.value;
      final rootDir = await VideoScreenshotService.resolveSaveDirectory(
        customDirectory: prefs?.screenshotDirectory,
      );
      var targetPath = rootDir.path;
      final viewState = ref.read(playerControllerProvider);
      if (viewState.filePath != null) {
        final danmakuState = ref.read(danmakuControllerProvider);
        final effectiveSubjectId =
            viewState.bgmSubjectId ??
            viewState.playlist.map((f) => f.bgmSubjectId).nonNulls.firstOrNull;
        final bgmEpisodes = (effectiveSubjectId != null && effectiveSubjectId > 0)
            ? (ref
                      .read(playerPlaylistEpisodesProvider(effectiveSubjectId))
                      .asData
                      ?.value ??
                  const <BangumiEpisode>[])
            : const <BangumiEpisode>[];
        final currentEp = _matchCurrentEpisode(viewState, bgmEpisodes);
        final baseTitle =
            viewState.subjectTitle ??
            danmakuState.animeTitle ??
            p.basenameWithoutExtension(viewState.fileName ?? 'Bangumi');
        final resolved = VideoScreenshotService.resolvePathFromTemplate(
          template: prefs?.screenshotPathTemplate,
          baseTitle: baseTitle,
          subjectId: effectiveSubjectId,
          episodeSort: currentEp?.sort ?? viewState.parsedEpisode,
          episodeType: currentEp?.type,
          episodeLabel: _formatCurrentEpisodeLabel(viewState, currentEp),
          episodeTitle: currentEp?.displayTitle,
          position: Duration.zero,
          mode: VideoScreenshotMode.cleanVideo,
        );
        targetPath = VideoScreenshotService.resolveExistingSubdirectoryPath(
          rootDir,
          resolved.subDirectories,
        );
      }
      final opened = await ExternalUrlLauncher.openLocalDirectory(targetPath);
      if (mounted && !opened) {
        BangumiToast.show(
          context,
          '截图目录：$targetPath',
          type: BangumiToastType.info,
        );
      }
    } catch (e) {
      if (mounted) {
        BangumiToast.show(context, '无法打开截图目录：$e', type: BangumiToastType.error);
      }
    }
  }

  Future<void> _captureScreenshot(VideoScreenshotMode mode) async {
    if (_isCapturingScreenshot) return;
    final viewState = ref.read(playerControllerProvider);
    if (viewState.filePath == null || viewState.isPreparing) {
      if (mounted) {
        BangumiToast.show(
          context,
          '请先播放视频后再执行截图',
          type: BangumiToastType.warning,
        );
      }
      return;
    }

    _isCapturingScreenshot = true;
    setState(() => _shutterFlashSeq++);
    try {
      final engine = ref.read(playerEngineProvider);
      final danmakuState = ref.read(danmakuControllerProvider);
      final prefs = ref.read(playbackPreferencesProvider).asData?.value;
      final dpr = MediaQuery.devicePixelRatioOf(context);
      final effectiveSubjectId =
          viewState.bgmSubjectId ??
          viewState.playlist.map((f) => f.bgmSubjectId).nonNulls.firstOrNull;
      final bgmEpisodes = (effectiveSubjectId != null && effectiveSubjectId > 0)
          ? (ref
                    .read(playerPlaylistEpisodesProvider(effectiveSubjectId))
                    .asData
                    ?.value ??
                const <BangumiEpisode>[])
          : const <BangumiEpisode>[];
      final currentEp = _matchCurrentEpisode(viewState, bgmEpisodes);
      final baseTitle =
          viewState.subjectTitle ??
          danmakuState.animeTitle ??
          p.basenameWithoutExtension(viewState.fileName ?? 'Bangumi');

      final result = await VideoScreenshotService.captureAndSave(
        mode: mode,
        videoBoundaryKey: _videoCaptureKey,
        danmakuBoundaryKey: _danmakuCaptureKey,
        engine: engine,
        devicePixelRatio: dpr,
        baseTitle: baseTitle,
        subjectId: effectiveSubjectId,
        episodeSort: currentEp?.sort ?? viewState.parsedEpisode,
        episodeType: currentEp?.type,
        episodeLabel: _formatCurrentEpisodeLabel(viewState, currentEp),
        episodeTitle: currentEp?.displayTitle,
        position: engine.currentPosition,
        customSaveDirectory: prefs?.screenshotDirectory,
        pathTemplate: prefs?.screenshotPathTemplate,
        danmakuEnabled: danmakuState.config.enabled,
      );

      if (!mounted) return;
      final tags = <String>[
        result.resolutionLabel,
        if (result.capturedWithEnhancement)
          '含 ${result.enhancementLabel ?? 'Anime4K'} 超分'
        else if (result.usedNativeFallback)
          '已回退原画帧',
      ];
      BangumiToast.show(
        context,
        '已保存${mode.shortTag}（${tags.join(' · ')}）',
        type: BangumiToastType.success,
        duration: const Duration(seconds: 3),
        actionLabel: '打开目录',
        onAction: () => unawaited(
          ExternalUrlLauncher.openLocalDirectory(result.directoryPath),
        ),
      );
    } catch (e) {
      if (mounted) {
        BangumiToast.show(context, '截图失败：$e', type: BangumiToastType.error);
      }
    } finally {
      _isCapturingScreenshot = false;
    }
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

  static BangumiEpisode? _matchCurrentEpisode(
    PlayerViewState viewState,
    List<BangumiEpisode> episodes,
  ) {
    if (episodes.isEmpty) return null;
    final epId = viewState.bgmEpisodeId;
    if (epId != null && epId > 0) {
      for (final ep in episodes) {
        if (ep.id == epId) return ep;
      }
    }
    final sort = viewState.parsedEpisode;
    if (sort != null && sort.isFinite) {
      for (final ep in episodes) {
        if (ep.type == 0 && (ep.sort - sort).abs() < 1e-4) return ep;
      }
    }
    return null;
  }

  static String _formatExtraEpisodeCode(int type, double sort) {
    final s = sort.truncateToDouble() == sort ? '${sort.toInt()}' : '$sort';
    final prefix = switch (type) {
      1 => 'SP',
      2 => 'OP',
      3 => 'ED',
      4 => 'PV',
      5 => 'MAD',
      _ => '其它',
    };
    return '$prefix $s';
  }

  static String? _formatCurrentEpisodeLabel(
    PlayerViewState viewState,
    BangumiEpisode? matchedEp,
  ) {
    if (matchedEp != null && matchedEp.type != 0) {
      return _formatExtraEpisodeCode(matchedEp.type, matchedEp.sort);
    }
    return viewState.formattedEpisodeLabel;
  }

  Widget _buildVideoStage({
    required PlayerViewState viewState,
    required DanmakuState danmakuState,
    required bool isFullscreen,
    String? currentEpisodeLabel,
    String? currentEpisodeTitle,
  }) {
    final engine = ref.watch(playerEngineProvider);
    final controller = ref.read(playerControllerProvider.notifier);

    final stageStack = Listener(
      behavior: HitTestBehavior.translucent,
      onPointerSignal: _handleStagePointerSignal,
      onPointerPanZoomStart: _handleStagePanZoomStart,
      onPointerPanZoomUpdate: _handleStagePanZoomUpdate,
      onPointerPanZoomEnd: _handleStagePanZoomEnd,
      child: MouseRegion(
        onEnter: (_) => _onStagePointerEnterOrHover(),
        onHover: (_) => _onStagePointerEnterOrHover(),
        onExit: (_) => _onStagePointerExit(),
        cursor: (_controlsVisible || viewState.isPreparing || !isFullscreen)
            ? SystemMouseCursors.basic
            : SystemMouseCursors.none,
        child: Stack(
        fit: StackFit.expand,
        children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {
              _focusNode.requestFocus();
              final showVisualPulse =
                  viewState.filePath != null ||
                  engine.isPlaying ||
                  engine.currentDuration > Duration.zero;
              final nextIcon = engine.isPlaying
                  ? Icons.pause_rounded
                  : Icons.play_arrow_rounded;
              setState(() {
                _controlsVisible = true;
                if (showVisualPulse && !viewState.isPreparing) {
                  _centerFeedbackSeq++;
                  _centerFeedbackIcon = nextIcon;
                }
              });
              unawaited(controller.togglePlayOrPause());
              _scheduleIdleHide();
            },
            onDoubleTap: () {
              controller.toggleFullscreen();
            },
            child: Stack(
              fit: StackFit.expand,
              children: [
                RepaintBoundary(
                  key: _videoCaptureKey,
                  child: viewState.filePath != null
                      ? ValueListenableBuilder<VideoController?>(
                          valueListenable: engine.videoControllerListenable,
                          builder: (context, vc, _) {
                            if (vc != null) {
                              return Video(
                                key: ObjectKey(vc),
                                controller: vc,
                                controls: NoVideoControls,
                              );
                            }
                            return const Center(
                              child: Padding(
                                padding: EdgeInsets.all(24),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.play_circle_outline_rounded,
                                      size: 54,
                                      color: BangumiTheme.stageSoftPink,
                                    ),
                                    SizedBox(height: 12),
                                    Text(
                                      '已自动休眠并释放视频显存 · 点击画面或按空格键继续播放',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        color: Colors.white70,
                                        fontSize: 14,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        )
                      : const Center(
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
                                  style: TextStyle(
                                    color: Colors.white70,
                                    fontSize: 14,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                ),
                if (viewState.filePath != null)
                  RepaintBoundary(
                    key: _danmakuCaptureKey,
                    child: const ExcludeSemantics(child: DanmakuOverlay()),
                  ),
              ],
            ),
          ),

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
                    padding: EdgeInsets.symmetric(horizontal: 24, vertical: 16),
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

          if (_centerFeedbackIcon != null && _centerFeedbackSeq > 0)
            IgnorePointer(
              child: ExcludeSemantics(
                child: Center(
                  child: TweenAnimationBuilder<double>(
                    key: ValueKey<int>(_centerFeedbackSeq),
                    tween: Tween<double>(begin: 0.0, end: 1.0),
                    duration: const Duration(milliseconds: 420),
                    curve: Curves.easeOutCubic,
                    builder: (context, t, _) {
                      final opacity = (1.0 - t).clamp(0.0, 1.0);
                      if (opacity <= 0.01) return const SizedBox.shrink();
                      final scale = 0.84 + 0.24 * t;
                      return Opacity(
                        opacity: opacity,
                        child: Transform.scale(
                          scale: scale,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: const Color(0xCC1A1316),
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: BangumiTheme.stageAccentPink.withValues(
                                  alpha: 0.55,
                                ),
                                width: 1.2,
                              ),
                            ),
                            child: SizedBox.square(
                              dimension: 58,
                              child: Icon(
                                _centerFeedbackIcon,
                                size: 32,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),

          if (_shutterFlashSeq > 0)
            IgnorePointer(
              child: ExcludeSemantics(
                child: TweenAnimationBuilder<double>(
                  key: ValueKey<int>(_shutterFlashSeq),
                  tween: Tween<double>(begin: 0.34, end: 0.0),
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                  builder: (_, alpha, _) => alpha <= 0.005
                      ? const SizedBox.shrink()
                      : ColoredBox(
                          color: Colors.white.withValues(alpha: alpha),
                        ),
                ),
              ),
            ),

          if (viewState.showMiniProgressBar &&
              viewState.filePath != null &&
              !viewState.isPreparing)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: IgnorePointer(
                child: ExcludeSemantics(
                  child: AnimatedOpacity(
                    opacity: _controlsVisible ? 0.0 : 1.0,
                    duration: const Duration(milliseconds: 180),
                    curve: Curves.easeOutCubic,
                    child: _MiniBottomProgressBar(engine: engine),
                  ),
                ),
              ),
            ),

          if (_holdForwardActive)
            Positioned(
              top: isFullscreen && _controlsVisible ? 72 : 18,
              left: 0,
              right: 0,
              child: IgnorePointer(
                child: ExcludeSemantics(
                  child: Center(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: const Color(0xD91A1316),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: BangumiTheme.stageAccentPink.withValues(
                            alpha: 0.72,
                          ),
                          width: 1.1,
                        ),
                        boxShadow: const [
                          BoxShadow(
                            color: Color(0x45000000),
                            blurRadius: 12,
                            offset: Offset(0, 4),
                          ),
                        ],
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 6,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.fast_forward_rounded,
                              size: 17,
                              color: BangumiTheme.stageAccentPink,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              '${viewState.holdSpeedRate}x 临时快进中',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                fontFeatures: [FontFeature.tabularFigures()],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),

          if (!viewState.isPreparing)
            Positioned(
              right: 20,
              top: 0,
              bottom: 0,
              child: IgnorePointer(
                child: Center(
                  child: _RightEdgeVolumeHud(
                    visible: _volumeHudVisible,
                    volume: _volumeHudValue,
                  ),
                ),
              ),
            ),

          PlayerControlsOverlay(
            visible: _controlsVisible && !viewState.isPreparing,
            showTopBar: isFullscreen,
            episodeLabelOverride: currentEpisodeLabel,
            episodeTitle: currentEpisodeTitle,
            onUserInteraction: _showControlsTemporarily,
            onOpenDanmakuSearch: _openDanmakuSearch,
            onCaptureScreenshot: _captureScreenshot,
            onOpenScreenshotDirectory: _openScreenshotDirectory,
            onPopoverOpenChanged: _onOverlayPopoverOpenChanged,
            onBack: _handleBack,
          ),

          if (viewState.showUpNextPrompt &&
              viewState.hasNextEpisode &&
              !viewState.isPreparing)
            Positioned(
              right: 18,
              bottom: _controlsVisible ? 104 : 24,
              child: _UpNextPromptCard(
                nextEpisodeLabel:
                    viewState.nextEpisodeLabel ??
                    viewState.nextEpisode!.fileName,
                nextFileName: viewState.nextEpisode!.fileName,
                remainingSeconds: viewState.upNextRemainingSeconds,
                autoPlayEnabled: viewState.autoPlayNextEpisode,
                onPlayNow: () =>
                    unawaited(controller.playNextEpisode(isAutoNext: false)),
                onDismiss: controller.cancelAutoNextForCurrentEpisode,
              ),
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
    ref.listen<EpisodeSwitchNotice?>(
      playerControllerProvider.select((s) => s.episodeSwitchNotice),
      (prev, next) {
        if (next == null || next.seq == prev?.seq) return;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          BangumiToast.show(
            context,
            next.toastMessage,
            type: BangumiToastType.info,
            duration: const Duration(seconds: 3),
          );
        });
      },
    );

    ref.listen<String?>(playerControllerProvider.select((s) => s.filePath), (
      prev,
      next,
    ) {
      if (prev != next && (_holdForwardKeyDown || _holdForwardActive)) {
        _endHoldForward();
      }
    });

    final viewState = ref.watch(playerControllerProvider);
    final danmakuState = ref.watch(danmakuControllerProvider);
    final controller = ref.read(playerControllerProvider.notifier);
    final isFullscreen = viewState.isFullscreen;
    final windowSize = MediaQuery.sizeOf(context);
    final canDockSideWorkbench = windowSize.width >= 860 && !isFullscreen;

    final effectiveSubjectId =
        viewState.bgmSubjectId ??
        viewState.playlist.map((f) => f.bgmSubjectId).nonNulls.firstOrNull;
    final bgmEpisodes = (effectiveSubjectId != null && effectiveSubjectId > 0)
        ? (ref
                  .watch(playerPlaylistEpisodesProvider(effectiveSubjectId))
                  .asData
                  ?.value ??
              const <BangumiEpisode>[])
        : const <BangumiEpisode>[];
    final currentEpisode = _matchCurrentEpisode(viewState, bgmEpisodes);
    final currentEpisodeLabel = _formatCurrentEpisodeLabel(
      viewState,
      currentEpisode,
    );
    final currentEpisodeTitle = currentEpisode?.bilingualTitle ?? '';

    final mainTitle = [
      viewState.subjectTitle ??
          danmakuState.animeTitle ??
          (viewState.fileName != null
              ? p.basenameWithoutExtension(viewState.fileName!)
              : '播放工作台'),
      if (currentEpisodeLabel != null && currentEpisodeLabel.isNotEmpty)
        currentEpisodeLabel,
      if (currentEpisodeTitle.isNotEmpty) currentEpisodeTitle,
    ].join(' · ');

    final subCaption = viewState.fileName == null
        ? '支持拖入本地高码率 MKV 视频、外挂 ASS/SRT 字幕及 XML/JSON 弹幕文件'
        : [
            if (viewState.enhancementBadgeLabel != null)
              '画质增强：${viewState.enhancementBadgeLabel}',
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

    final shortcuts = ref.watch(appShortcutsProvider);

    void guardTextInput(AppShortcutAction action, VoidCallback run) {
      final binding = shortcuts.bindingOf(action);
      if (_isEditingTextInput && !binding.hasPrimaryModifier) return;
      run();
    }

    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        shortcuts.bindingOf(AppShortcutAction.togglePlayPause).toActivator():
            () => guardTextInput(AppShortcutAction.togglePlayPause, () {
              controller.togglePlayOrPause();
            }),
        shortcuts.bindingOf(AppShortcutAction.seekBackward).toActivator(): () =>
            guardTextInput(AppShortcutAction.seekBackward, () {
              controller.seekSmallBackward();
            }),
        shortcuts.bindingOf(AppShortcutAction.seekLargeBackward).toActivator():
            () => guardTextInput(AppShortcutAction.seekLargeBackward, () {
              controller.seekLargeBackward();
            }),
        shortcuts.bindingOf(AppShortcutAction.seekLargeForward).toActivator():
            () => guardTextInput(AppShortcutAction.seekLargeForward, () {
              controller.seekLargeForward();
            }),
        shortcuts.bindingOf(AppShortcutAction.volumeUp).toActivator(): () =>
            guardTextInput(AppShortcutAction.volumeUp, () {
              final next = (ref.read(playerEngineProvider).currentVolume + 5)
                  .clamp(0.0, 100.0)
                  .toDouble();
              controller.setVolume(next);
              _showVolumeHud(next);
            }),
        shortcuts.bindingOf(AppShortcutAction.volumeDown).toActivator(): () =>
            guardTextInput(AppShortcutAction.volumeDown, () {
              final next = (ref.read(playerEngineProvider).currentVolume - 5)
                  .clamp(0.0, 100.0)
                  .toDouble();
              controller.setVolume(next);
              _showVolumeHud(next);
            }),
        shortcuts
            .bindingOf(AppShortcutAction.exitFullscreen)
            .toActivator(): () {
          // 全屏时退出全屏；非全屏时与左上角「返回」按钮一致（编辑弹幕/搜索输入框时仅失焦）
          if (viewState.isFullscreen) {
            _showControlsTemporarily();
            controller.exitFullscreen();
          } else if (_isEditingTextInput) {
            FocusManager.instance.primaryFocus?.unfocus();
          } else {
            _handleBack();
          }
        },
        shortcuts.bindingOf(AppShortcutAction.toggleFullscreen).toActivator():
            () => guardTextInput(AppShortcutAction.toggleFullscreen, () {
              _showControlsTemporarily();
              controller.toggleFullscreen();
            }),
        shortcuts.bindingOf(AppShortcutAction.screenshotClean).toActivator():
            () => guardTextInput(AppShortcutAction.screenshotClean, () {
              unawaited(_captureScreenshot(VideoScreenshotMode.cleanVideo));
            }),
        shortcuts
            .bindingOf(AppShortcutAction.screenshotWithDanmaku)
            .toActivator(): () =>
            guardTextInput(AppShortcutAction.screenshotWithDanmaku, () {
              unawaited(_captureScreenshot(VideoScreenshotMode.withDanmaku));
            }),
      },
      child: Focus(
        focusNode: _focusNode,
        autofocus: true,
        onKeyEvent: _handleStageKeyEvent,
        child: Scaffold(
          backgroundColor: isFullscreen
              ? Colors.black
              : Theme.of(context).scaffoldBackgroundColor,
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
                    currentEpisodeLabel: currentEpisodeLabel,
                    currentEpisodeTitle: currentEpisodeTitle,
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
                              child: DragToMoveArea(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Tooltip(
                                      message: mainTitle,
                                      waitDuration: const Duration(
                                        milliseconds: 500,
                                      ),
                                      child: Text(
                                        mainTitle,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 18,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      subCaption,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: Theme.of(
                                          context,
                                        ).colorScheme.onSurfaceVariant,
                                      ),
                                    ),
                                  ],
                                ),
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
                                        _showSideWorkbench ? '收起侧栏' : '弹幕与选集',
                                      ),
                                    ],
                                  ),
                                ),
                              )
                            else
                              Builder(
                                builder: (btnCtx) => IconButton(
                                  tooltip: '弹幕源与设置',
                                  icon: const Icon(Icons.tune_rounded),
                                  onPressed: () => _openDanmakuSettings(btnCtx),
                                ),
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
                                      currentEpisodeLabel: currentEpisodeLabel,
                                      currentEpisodeTitle: currentEpisodeTitle,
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
                                    widthFactor: _showSideWorkbench ? 1.0 : 0.0,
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
                                          opacity: _showSideWorkbench
                                              ? 1.0
                                              : 0.0,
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
                                                width: 344,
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
                    label: '初始化画质管线（Anime4K 超分）',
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
  final ValueChanged<BuildContext> onOpenDanmakuSettings;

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
            padding: const EdgeInsets.fromLTRB(10, 12, 10, 8),
            child: SegmentedButton<_SideTab>(
              showSelectedIcon: false,
              style: const ButtonStyle(
                visualDensity: VisualDensity.compact,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                padding: WidgetStatePropertyAll(
                  EdgeInsets.symmetric(horizontal: 4, vertical: 6),
                ),
                textStyle: WidgetStatePropertyAll(
                  TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                ),
              ),
              segments: [
                ButtonSegment(
                  value: _SideTab.danmaku,
                  icon: const Icon(Icons.subtitles_outlined, size: 15),
                  label: Text(
                    '弹幕 (${danmakuState.tracks.length})',
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                ButtonSegment(
                  value: _SideTab.episodes,
                  icon: const Icon(Icons.playlist_play_rounded, size: 16),
                  label: Text(
                    '选集 (${viewState.playlist.length})',
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const ButtonSegment(
                  value: _SideTab.comments,
                  icon: Icon(Icons.forum_outlined, size: 15),
                  label: Text(
                    '吐槽',
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
              selected: {activeTab},
              onSelectionChanged: (s) => onTabChanged(s.first),
            ),
          ),
          Divider(
            height: 1,
            color: colors.outlineVariant.withValues(alpha: 0.5),
          ),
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
                      bgmSubjectId: viewState.bgmSubjectId,
                      active: activeTab == _SideTab.episodes,
                    ),
                  ),
                ),
                Offstage(
                  offstage: activeTab != _SideTab.comments,
                  child: TickerMode(
                    enabled: activeTab == _SideTab.comments,
                    child: PlayerEpisodeCommentsTab(
                      viewState: viewState,
                      active: activeTab == _SideTab.comments,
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
  final ValueChanged<BuildContext> onOpenSettings;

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
              Builder(
                builder: (btnCtx) => IconButton(
                  tooltip: '弹幕字号 / 区域 / 透明度',
                  onPressed: () => onOpenSettings(btnCtx),
                  icon: const Icon(Icons.tune_rounded, size: 20),
                ),
              ),
              IconButton(
                tooltip: cfg.activeBlockRuleCount > 0 || cfg.hideColor
                    ? '弹幕过滤规则（已启用过滤）'
                    : '关键词 / 正则剧透屏蔽',
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (_) => const DanmakuFilterDialog(),
                ),
                icon: Icon(
                  Icons.filter_alt_outlined,
                  size: 20,
                  color: (cfg.activeBlockRuleCount > 0 || cfg.hideColor)
                      ? BangumiTheme.primaryPink
                      : null,
                ),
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
                      const Text('时间偏移', style: TextStyle(fontSize: 12)),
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
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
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
                              onChanged: (v) => notifier.toggleTrackEnabled(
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
                                crossAxisAlignment: CrossAxisAlignment.start,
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
                                          borderRadius: BorderRadius.circular(
                                            10,
                                          ),
                                        ),
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 7,
                                            vertical: 1.5,
                                          ),
                                          child: Text(
                                            '${track.comments.length} 条',
                                            style: const TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.w600,
                                              color: BangumiTheme.onSakuraDark,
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
                                      color: Theme.of(
                                        context,
                                      ).colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              iconSize: 18,
                              tooltip: '移除该弹幕源',
                              onPressed: () => notifier.removeTrack(track.id),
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

class _PlaylistEpisodesTab extends ConsumerStatefulWidget {
  const _PlaylistEpisodesTab({
    required this.playlist,
    required this.activeFilePath,
    required this.bgmSubjectId,
    required this.active,
  });

  final List<LocalMediaFile> playlist;
  final String? activeFilePath;
  final int? bgmSubjectId;
  final bool active;

  @override
  ConsumerState<_PlaylistEpisodesTab> createState() =>
      _PlaylistEpisodesTabState();
}

class _PlaylistEpisodesTabState extends ConsumerState<_PlaylistEpisodesTab> {
  bool _hasActivated = false;

  @override
  void initState() {
    super.initState();
    _hasActivated = widget.active;
  }

  @override
  void didUpdateWidget(covariant _PlaylistEpisodesTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && !_hasActivated) {
      _hasActivated = true;
    }
  }

  static BangumiEpisode? _matchEpisode(
    LocalMediaFile item,
    List<BangumiEpisode> episodes,
  ) {
    if (episodes.isEmpty) return null;
    if (item.bgmEpisodeId != null && item.bgmEpisodeId! > 0) {
      for (final ep in episodes) {
        if (ep.id == item.bgmEpisodeId) return ep;
      }
    }
    final sort = item.episodeSort;
    if (sort != null &&
        sort.isFinite &&
        sort >= 0 &&
        LocalEpisodeCounts.effectiveEpisodeType(item) == 0) {
      for (final ep in episodes) {
        if (ep.type == 0 && (ep.sort - sort).abs() < 1e-4) {
          return ep;
        }
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final playlist = widget.playlist;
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

    final effectiveSubjectId =
        widget.bgmSubjectId ??
        playlist.map((f) => f.bgmSubjectId).nonNulls.firstOrNull;
    final episodes =
        (_hasActivated && effectiveSubjectId != null && effectiveSubjectId > 0)
        ? (ref
                  .watch(playerPlaylistEpisodesProvider(effectiveSubjectId))
                  .asData
                  ?.value ??
              const <BangumiEpisode>[])
        : const <BangumiEpisode>[];

    final controller = ref.read(playerControllerProvider.notifier);
    return ListView.separated(
      padding: const EdgeInsets.all(12),
      itemCount: playlist.length,
      separatorBuilder: (_, _) => const SizedBox(height: 6),
      itemBuilder: (context, index) {
        final item = playlist[index];
        final active = item.filePath == widget.activeFilePath;
        final matchedEp = _matchEpisode(item, episodes);
        final epTitle = matchedEp?.displayTitle ?? '';
        final epOriginalTitle = matchedEp?.secondaryOriginalTitle;
        final String epLabel;
        if (matchedEp != null && matchedEp.type != 0) {
          epLabel = _PlayerPageState._formatExtraEpisodeCode(
            matchedEp.type,
            matchedEp.sort,
          );
        } else {
          epLabel = LocalEpisodeCounts.formatShortEpisodeLabel(
                item,
                padMain: true,
                padSp: false,
              ) ??
              item.fileName;
        }

        final progress = LocalMediaProgress.of(item);
        final progressTag = progress.isCompleted
            ? '已看完'
            : (progress.isInProgress && progress.percent != null
                  ? '已看 ${progress.percent}%'
                  : null);

        final tooltipLines = <String>[
          if (epTitle.isNotEmpty) '$epLabel · $epTitle' else epLabel,
          if (matchedEp != null &&
              matchedEp.name.trim().isNotEmpty &&
              matchedEp.name.trim() != epTitle)
            matchedEp.name.trim(),
          item.fileName,
          if (progress.hasStarted) progress.summaryLabel,
        ];

        return Tooltip(
          message: tooltipLines.join('\n'),
          waitDuration: const Duration(milliseconds: 500),
          child: Material(
            color: active ? BangumiTheme.sakuraSoft : BangumiTheme.cardBg,
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(
                color: active
                    ? BangumiTheme.sakuraBorder
                    : BangumiTheme.divider,
              ),
            ),
            child: RowProgressFillBackdrop(
              ratio: active ? null : progress.ratio,
              isCompleted: progress.isCompleted,
              child: InkWell(
                onTap: active
                    ? null
                    : () => controller.openEpisodeFromPlaylist(item),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  child: Row(
                    children: [
                      Icon(
                        active
                            ? Icons.equalizer_rounded
                            : (progress.isCompleted || item.bgmSynced
                                  ? Icons.check_circle_outline_rounded
                                  : Icons.play_circle_outline_rounded),
                        size: 18,
                        color: active
                            ? BangumiTheme.primaryPink
                            : (progress.isCompleted
                                  ? const Color(0xFF2B8A57)
                                  : const Color(0xFF8C6D73)),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              epTitle.isNotEmpty
                                  ? '$epLabel · $epTitle'
                                  : epLabel,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13.5,
                                height: 1.3,
                                fontWeight: active
                                    ? FontWeight.w700
                                    : FontWeight.w600,
                                color: active
                                    ? BangumiTheme.onSakuraDark
                                    : null,
                              ),
                            ),
                            if (epOriginalTitle != null) ...[
                              const SizedBox(height: 1.5),
                              Text(
                                epOriginalTitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  height: 1.25,
                                  color: Theme.of(
                                    context,
                                  ).colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                            const SizedBox(height: 2),
                            Text(
                              progressTag != null
                                  ? '$progressTag · ${item.fileName}'
                                  : item.fileName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11,
                                color: progress.isInProgress && !active
                                    ? BangumiTheme.primaryPink
                                    : Theme.of(
                                        context,
                                      ).colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// 播放页右侧工作台「吐槽」页签：自动展示当前播放集在 Bangumi 的单集讨论与楼中楼回复。
class PlayerEpisodeCommentsTab extends ConsumerStatefulWidget {
  const PlayerEpisodeCommentsTab({
    super.key,
    required this.viewState,
    required this.active,
  });

  final PlayerViewState viewState;
  final bool active;

  @override
  ConsumerState<PlayerEpisodeCommentsTab> createState() =>
      _PlayerEpisodeCommentsTabState();
}

class _PlayerEpisodeCommentsTabState
    extends ConsumerState<PlayerEpisodeCommentsTab> {
  bool _hasActivatedOnce = false;

  @override
  void initState() {
    super.initState();
    if (widget.active) _hasActivatedOnce = true;
  }

  @override
  void didUpdateWidget(covariant PlayerEpisodeCommentsTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && !_hasActivatedOnce) {
      _hasActivatedOnce = true;
    }
  }

  @override
  Widget build(BuildContext context) {
    final vs = widget.viewState;
    final path = vs.filePath;
    if (path == null || path.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Text(
            '打开番剧视频后，即可在此边看边刷 Bangumi 本集吐槽与楼中楼讨论',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 12.5,
              height: 1.55,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      );
    }

    // 若已知精确 bgmEpisodeId 则立即后台预拉取；若是未绑定独立视频，待用户首次切到「吐槽」页签时再执行只读匹配拉取。
    final shouldFetch =
        _hasActivatedOnce || (vs.bgmEpisodeId != null && vs.bgmEpisodeId! > 0);
    if (!shouldFetch) {
      return const SizedBox.shrink();
    }

    final key = (
      filePath: path,
      bgmEpisodeId: vs.bgmEpisodeId,
      bgmSubjectId: vs.bgmSubjectId,
      subjectTitle: vs.subjectTitle,
      episodeSort: vs.parsedEpisode,
    );

    final discussionAsync = ref.watch(_playerEpisodeDiscussionProvider(key));
    return discussionAsync.when(
      loading: () => const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox.square(
              dimension: 22,
              child: CircularProgressIndicator(strokeWidth: 2.2),
            ),
            SizedBox(height: 10),
            Text(
              '正在定位并加载 Bangumi 本集吐槽…',
              style: TextStyle(fontSize: 12.5, color: Color(0xFF6E5B5F)),
            ),
          ],
        ),
      ),
      error: (_, _) => Center(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                '拉取 Bangumi 本集吐槽失败',
                style: TextStyle(fontSize: 12.5, color: Color(0xFF6E5B5F)),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                ),
                onPressed: () =>
                    ref.invalidate(_playerEpisodeDiscussionProvider(key)),
                icon: const Icon(Icons.refresh_rounded, size: 15),
                label: const Text('重试'),
              ),
            ],
          ),
        ),
      ),
      data: (resolved) {
        if (resolved == null) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Text(
                '未能从当前视频文件名匹配到对应的 Bangumi 章节\n可在「追番」或「本地」关联该目录以精确绑定',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.55,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          );
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 8, 4),
              child: Row(
                children: [
                  const Icon(
                    Icons.forum_outlined,
                    size: 16,
                    color: BangumiTheme.primaryPink,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '本集吐槽（${resolved.comments.length} 楼）',
                          style: const TextStyle(
                            fontSize: 12.8,
                            fontWeight: FontWeight.w700,
                            color: BangumiTheme.onSakuraDark,
                          ),
                        ),
                        Text(
                          resolved.headerSummary,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 11,
                            color: Color(0xFF7B676B),
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: '刷新本集吐槽',
                    onPressed: () =>
                        ref.invalidate(_playerEpisodeDiscussionProvider(key)),
                    icon: const Icon(Icons.refresh_rounded, size: 17),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: '在浏览器打开 Bangumi 本集讨论页',
                    onPressed: () =>
                        ExternalUrlLauncher.openUrl(resolved.webUrl),
                    icon: const Icon(Icons.open_in_new_rounded, size: 16),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: resolved.comments.isEmpty
                  ? const Center(
                      child: Text(
                        '本集暂无 Bangumi 吐槽记录',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: Color(0xFF7B676B),
                        ),
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(10, 8, 10, 12),
                      itemCount: resolved.comments.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (context, index) {
                        final floor = resolved.comments[index];
                        return _PlayerCommentFloorTile(comment: floor);
                      },
                    ),
            ),
          ],
        );
      },
    );
  }
}

class _PlayerCommentFloorTile extends StatefulWidget {
  const _PlayerCommentFloorTile({required this.comment});

  final BangumiEpisodeComment comment;

  @override
  State<_PlayerCommentFloorTile> createState() =>
      _PlayerCommentFloorTileState();
}

class _PlayerCommentFloorTileState extends State<_PlayerCommentFloorTile> {
  bool _showAllReplies = false;

  @override
  Widget build(BuildContext context) {
    final c = widget.comment;
    final replies = c.replies;
    final visibleReplies = (_showAllReplies || replies.length <= 2)
        ? replies
        : replies.take(2).toList();

    return DecoratedBox(
      decoration: BoxDecoration(
        color: BangumiTheme.cardBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: BangumiTheme.divider),
      ),
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                BangumiCommentAvatar(user: c.user, size: 24),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    c.user.displayName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: BangumiTheme.sakuraSoft,
                    borderRadius: BorderRadius.circular(5),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 5,
                      vertical: 1.5,
                    ),
                    child: Text(
                      c.floorLabel,
                      style: const TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        color: BangumiTheme.primaryPink,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            if (c.createdAt > 0)
              Padding(
                padding: const EdgeInsets.only(top: 2, bottom: 5),
                child: Text(
                  formatBangumiUnixSeconds(c.createdAt),
                  style: const TextStyle(
                    fontSize: 10,
                    color: Color(0xFF8C787C),
                  ),
                ),
              )
            else
              const SizedBox(height: 6),
            if (c.isNormal && c.content.isNotEmpty)
              BangumiBbcodeView(rawText: c.content, fontSize: 12.2)
            else
              const Text(
                '（该楼层已折叠或删除）',
                style: TextStyle(fontSize: 11.5, color: Color(0xFF9C898D)),
              ),
            if (replies.isNotEmpty) ...[
              const SizedBox(height: 7),
              DecoratedBox(
                decoration: const BoxDecoration(
                  color: Color(0xFFFCF8F9),
                  borderRadius: BorderRadius.all(Radius.circular(8)),
                  border: Border(
                    left: BorderSide(
                      color: BangumiTheme.sakuraBorder,
                      width: 2.5,
                    ),
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(8, 6, 7, 6),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (var i = 0; i < visibleReplies.length; i++) ...[
                        if (i > 0)
                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 4),
                            child: Divider(height: 1),
                          ),
                        Text(
                          '${visibleReplies[i].user.displayName}：',
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: BangumiTheme.onSakuraDark,
                          ),
                        ),
                        const SizedBox(height: 2),
                        BangumiBbcodeView(
                          rawText: visibleReplies[i].content,
                          fontSize: 11.5,
                        ),
                      ],
                      if (replies.length > 2)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: InkWell(
                            onTap: () => setState(
                              () => _showAllReplies = !_showAllReplies,
                            ),
                            child: Text(
                              _showAllReplies
                                  ? '收起回复'
                                  : '展开全部 ${replies.length} 条回复',
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: BangumiTheme.primaryPink,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// 临近当前集播完时在视频舞台右下角弹出的切集悬浮卡片：
/// - 显示下一集话数与自动连播倒计时；
/// - 点击「立即播放下一集」立刻切集，点击右上角「×」取消本集自动连播。
class _UpNextPromptCard extends StatelessWidget {
  const _UpNextPromptCard({
    required this.nextEpisodeLabel,
    required this.nextFileName,
    required this.remainingSeconds,
    required this.autoPlayEnabled,
    required this.onPlayNow,
    required this.onDismiss,
  });

  final String nextEpisodeLabel;
  final String nextFileName;
  final int? remainingSeconds;
  final bool autoPlayEnabled;
  final VoidCallback onPlayNow;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final subtitle = autoPlayEnabled
        ? (remainingSeconds != null
              ? '剩余 ${remainingSeconds}s 后自动连播'
              : '播完后自动连播下一集')
        : '点击立即切换至下一集';

    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 300),
      child: Material(
        color: Colors.transparent,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: BangumiTheme.stageOverlayCard,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: BangumiTheme.stageAccentPink.withValues(alpha: 0.55),
              width: 1.15,
            ),
            boxShadow: const [
              BoxShadow(
                color: Color(0x66000000),
                blurRadius: 18,
                offset: Offset(0, 6),
              ),
            ],
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 10, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.skip_next_rounded,
                      size: 17,
                      color: BangumiTheme.stageAccentPink,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        '即将播放 · $nextEpisodeLabel',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints.tightFor(
                        width: 24,
                        height: 24,
                      ),
                      tooltip: '取消本集自动连播',
                      icon: const Icon(
                        Icons.close_rounded,
                        size: 16,
                        color: Colors.white60,
                      ),
                      onPressed: onDismiss,
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: const TextStyle(
                    color: BangumiTheme.stageSoftPink,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                if (nextFileName != nextEpisodeLabel) ...[
                  const SizedBox(height: 2),
                  Text(
                    nextFileName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white54,
                      fontSize: 10.5,
                    ),
                  ),
                ],
                const SizedBox(height: 10),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(
                      onPressed: onDismiss,
                      style: TextButton.styleFrom(
                        foregroundColor: Colors.white70,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        minimumSize: Size.zero,
                      ),
                      child: const Text('暂不切换', style: TextStyle(fontSize: 12)),
                    ),
                    const SizedBox(width: 6),
                    FilledButton.icon(
                      onPressed: onPlayNow,
                      style: FilledButton.styleFrom(
                        backgroundColor: BangumiTheme.primaryPink,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 7,
                        ),
                        minimumSize: Size.zero,
                      ),
                      icon: const Icon(Icons.play_arrow_rounded, size: 16),
                      label: const Text(
                        '立即播放下一集',
                        style: TextStyle(fontSize: 12),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 隐藏播放操作栏时常驻画面最底部的极细进度条（独立于截图区域之外，不拦截点击与无障碍节点）。
class _MiniBottomProgressBar extends StatelessWidget {
  const _MiniBottomProgressBar({required this.engine});

  final PlayerEngine engine;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<Duration>(
      stream: engine.durationStream,
      initialData: engine.currentDuration,
      builder: (context, durationSnap) {
        final duration = durationSnap.data ?? Duration.zero;
        final totalMs = duration.inMilliseconds;
        return StreamBuilder<Duration>(
          stream: engine.positionStream,
          initialData: engine.currentPosition,
          builder: (context, posSnap) {
            final pos = posSnap.data ?? Duration.zero;
            final ratio = totalMs > 0
                ? (pos.inMilliseconds / totalMs).clamp(0.0, 1.0)
                : 0.0;
            return SizedBox(
              key: const Key('player_mini_bottom_progress_bar'),
              height: 2.5,
              width: double.infinity,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.14),
                ),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: FractionallySizedBox(
                    widthFactor: ratio,
                    heightFactor: 1.0,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: BangumiTheme.stageAccentPink.withValues(
                          alpha: 0.92,
                        ),
                        borderRadius: const BorderRadius.horizontal(
                          right: Radius.circular(2),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }
}

/// 播放器右侧贴边居中垂直音量指示器（按 `↑` / `↓` 或滚轮调音量时淡入展示，0% 时展示独立静音图标）。
class _RightEdgeVolumeHud extends StatelessWidget {
  const _RightEdgeVolumeHud({required this.visible, required this.volume});

  final bool visible;
  final double volume;

  static const double _barHeight = 104;

  @override
  Widget build(BuildContext context) {
    final pct = volume.round().clamp(0, 100);
    final isMuted = pct <= 0;
    final fillHeight = _barHeight * (pct / 100.0);
    final IconData icon = isMuted
        ? Icons.volume_off_rounded
        : pct < 50
            ? Icons.volume_down_rounded
            : Icons.volume_up_rounded;

    return AnimatedOpacity(
      key: const Key('player_edge_volume_hud'),
      opacity: visible ? 1.0 : 0.0,
      duration: const Duration(milliseconds: 160),
      curve: Curves.easeOutCubic,
      child: AnimatedSlide(
        offset: visible ? Offset.zero : const Offset(0.18, 0),
        duration: const Duration(milliseconds: 160),
        curve: Curves.easeOutCubic,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: const Color(0xCC181114),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.16),
              width: 1,
            ),
            boxShadow: const [
              BoxShadow(
                color: Color(0x55000000),
                blurRadius: 16,
                offset: Offset(0, 4),
              ),
            ],
          ),
          child: SizedBox(
            width: 52,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 6),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    isMuted ? '静音' : '$pct%',
                    style: TextStyle(
                      color: isMuted
                          ? const Color(0xFFFF8A9B)
                          : Colors.white,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    width: 5.5,
                    height: _barHeight,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(999),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.22),
                        ),
                        child: Align(
                          alignment: Alignment.bottomCenter,
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 110),
                            curve: Curves.easeOutCubic,
                            width: 5.5,
                            height: fillHeight,
                            decoration: const BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.bottomCenter,
                                end: Alignment.topCenter,
                                colors: [
                                  BangumiTheme.primaryPink,
                                  BangumiTheme.stageAccentPink,
                                ],
                              ),
                              borderRadius: BorderRadius.all(
                                Radius.circular(999),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Icon(
                    icon,
                    key: ValueKey('edge_volume_icon_${isMuted ? 'muted' : 'audible'}'),
                    size: 20,
                    color: isMuted ? const Color(0xFFFF8A9B) : Colors.white,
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
