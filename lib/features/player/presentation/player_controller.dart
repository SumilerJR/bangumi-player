import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:window_manager/window_manager.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/database/app_database.dart';
import '../../../core/logging/app_logger.dart';
import '../../../core/player/local_sidecar_scanner.dart';
import '../../../core/player/mpv_player_engine.dart';
import '../../../core/player/playback_wakelock.dart';
import '../../../core/player/player_engine.dart';
import '../../../core/utils/episode_parser.dart';
import '../../../core/utils/file_hash_util.dart';
import '../../bangumi/data/bangumi_repository.dart';
import '../../bangumi/data/bangumi_subject_detail_service.dart';
import '../../bangumi/domain/bangumi_models.dart';
import '../../bangumi/presentation/collection_providers.dart';
import '../../danmaku/presentation/danmaku_controller.dart';
import '../../library/domain/local_episode_counts.dart';
import '../../library/presentation/library_controller.dart';
import '../../settings/data/settings_repository.dart';
import '../../settings/presentation/settings_controller.dart';

/// 切换到下一集后的顶部播报事件（通过递增 `seq` 保证每次切集精准触发一次 Toast）。
class EpisodeSwitchNotice {
  const EpisodeSwitchNotice({
    required this.seq,
    required this.fileName,
    required this.isAutoNext,
    this.episodeLabel,
  });

  final int seq;
  final String fileName;
  final bool isAutoNext;
  final String? episodeLabel;

  String get toastMessage {
    final prefix = isAutoNext ? '已自动切换到下一集' : '已切换到下一集';
    if (episodeLabel != null && episodeLabel!.trim().isNotEmpty) {
      return '$prefix · 当前是$episodeLabel';
    }
    return '$prefix · $fileName';
  }
}

/// 单集 Bangumi 自动点格子状态机的显式阶段。
enum EpisodeSyncPhase {
  /// 尚未达到点格子条件，或尚未触发过同步。
  idle,

  /// 正在请求 Bangumi 接口（并发互斥锁，防止多触发源重入）。
  syncing,

  /// 本集已在远端成功点亮（终态）。
  synced,

  /// 因网络离线或瞬时故障已落盘 `sync_queue` 等待重放（终态）。
  queuedOffline,

  /// 远端/本地已点亮，无需重复同步（终态）。
  skippedTerminal,

  /// 因映射尚未落库、未登录、未到阈值或当时非「在看」而跳过；
  /// 不再被高频 `positionStream` 重试，但允许在映射补齐、播完或离场等低频离散节点重试一次。
  skippedRetryable,
}

/// 驱动单集自动点格子状态机的显式触发源。
enum EpisodeSyncTrigger {
  /// 正常播放期间跨越进度阈值（高频流，仅在 `idle` 阶段响应）。
  threshold,

  /// 后台异步 Bangumi 映射补齐落库后回写触发（低频离散节点）。
  mappingReady,

  /// 播放到达结尾 `completed` 事件（低频离散节点，绕过防误触稳态门禁）。
  completed,

  /// 切集或离开播放页时的收尾结算（低频离散节点）。
  leave,
}

/// 绑定到单次 `(session, filePath)` 播放实例的独立点格子状态追踪器。
///
/// 切集后旧集 tracker 与新集完全物理隔离，避免切集竞态与旧集回包覆盖新集状态；
/// 同时基于同步播放位置增量实现防误拖进度条稳态校验（无异步墙钟 Timer，测试完全确定性）。
class EpisodeSyncTracker {
  EpisodeSyncTracker({
    required this.session,
    required this.filePath,
    Duration? initialPosition,
  })  : _lastObservedPosition = initialPosition ?? Duration.zero,
        _pendingPostJumpSettle =
            initialPosition != null && initialPosition > Duration.zero;

  static const int maxContinuousDeltaMs = 5000;
  static const int postJumpSettleMs = 3000;

  final int session;
  final String filePath;

  EpisodeSyncPhase _phase = EpisodeSyncPhase.idle;
  Duration _lastObservedPosition;
  bool _pendingPostJumpSettle;
  int _postJumpForwardMs = 0;
  bool _completedTriggered = false;

  EpisodeSyncPhase get phase => _phase;
  bool get isPendingPostJumpSettle => _pendingPostJumpSettle;

  bool get isTerminal =>
      _phase == EpisodeSyncPhase.synced ||
      _phase == EpisodeSyncPhase.queuedOffline ||
      _phase == EpisodeSyncPhase.skippedTerminal;

  /// 根据当前阶段与触发源判断是否允许发起一次同步请求。
  bool canAttempt(EpisodeSyncTrigger trigger) {
    if (_phase == EpisodeSyncPhase.syncing || isTerminal) {
      return false;
    }
    if (trigger == EpisodeSyncTrigger.threshold) {
      return _phase == EpisodeSyncPhase.idle;
    }
    if (trigger == EpisodeSyncTrigger.leave && _completedTriggered) {
      return false;
    }
    return _phase == EpisodeSyncPhase.idle ||
        _phase == EpisodeSyncPhase.skippedRetryable;
  }

  /// 同步记录一次播放位置并判断是否达到安全阈值触发条件。
  ///
  /// 连续正向播放跨越阈值时立即放行；仅在发生超过 5 秒跳变（拖进度条/跳 OP）
  /// 或从高进度续播打开时，要求继续正向播放累计满 3 秒后再允许触发，防止误拖/截图误点格子。
  bool recordPositionAndCheckThreshold({
    required Duration position,
    required Duration duration,
    required double threshold,
  }) {
    if (duration <= Duration.zero) return false;

    final deltaMs =
        position.inMilliseconds - _lastObservedPosition.inMilliseconds;
    _lastObservedPosition = position;

    if (deltaMs < 0 || deltaMs > maxContinuousDeltaMs) {
      _pendingPostJumpSettle = true;
      _postJumpForwardMs = 0;
    } else if (deltaMs > 0 && _pendingPostJumpSettle) {
      _postJumpForwardMs += deltaMs;
      if (_postJumpForwardMs >= postJumpSettleMs) {
        _pendingPostJumpSettle = false;
      }
    }

    if (!canAttempt(EpisodeSyncTrigger.threshold)) return false;
    if (_pendingPostJumpSettle) return false;

    final ratio = position.inMilliseconds / duration.inMilliseconds;
    return ratio >= threshold;
  }

  /// 离场收尾 (`leave`) 触发前校验：必须达到阈值且已通过跳变后的 3 秒连续播放稳态校验。
  bool canAttemptLeave({
    required Duration position,
    required Duration duration,
    required double threshold,
  }) {
    if (!canAttempt(EpisodeSyncTrigger.leave)) return false;
    if (duration <= Duration.zero) return false;
    if (_pendingPostJumpSettle) return false;
    final ratio = position.inMilliseconds / duration.inMilliseconds;
    return ratio >= threshold;
  }

  void markSyncing(EpisodeSyncTrigger trigger) {
    _phase = EpisodeSyncPhase.syncing;
    if (trigger == EpisodeSyncTrigger.completed) {
      _completedTriggered = true;
    }
  }

  void applyOutcome(BangumiSyncOutcome outcome) {
    _phase = switch (outcome) {
      BangumiSyncOutcome.synced => EpisodeSyncPhase.synced,
      BangumiSyncOutcome.queuedOffline => EpisodeSyncPhase.queuedOffline,
      BangumiSyncOutcome.skippedAlreadySynced =>
        EpisodeSyncPhase.skippedTerminal,
      BangumiSyncOutcome.skippedNoMapping ||
      BangumiSyncOutcome.skippedNotWatching ||
      BangumiSyncOutcome.skippedNoToken ||
      BangumiSyncOutcome.skippedBelowThreshold =>
        EpisodeSyncPhase.skippedRetryable,
    };
  }

  void markRetryableAfterError() {
    if (_phase == EpisodeSyncPhase.syncing) {
      _phase = EpisodeSyncPhase.skippedRetryable;
    }
  }
}

class PlayerViewState {
  const PlayerViewState({
    this.filePath,
    this.fileName,
    this.subjectTitle,
    this.bgmSubjectId,
    this.bgmEpisodeId,
    this.parsedEpisode,
    this.fileHash16mb,
    this.isHashing = false,
    this.isPreparing = false,
    this.mediaReady = false,
    this.enhancementReady = false,
    this.danmakuReady = false,
    this.prepStatusText,
    this.shaderPreset = ShaderPreset.off,
    this.interpolationMode = InterpolationMode.off,
    this.hardwareDecodeMode = HardwareDecodeMode.autoSafe,
    this.vapourSynthScriptPath = '',
    this.playlist = const [],
    this.subtitleTracks = const [PlayerSubtitleOption.off],
    this.activeSubtitleId = 'auto',
    this.isFullscreen = false,
    this.autoPlayNextEpisode = true,
    this.showMiniProgressBar = true,
    this.smallSeekSeconds = PlaybackPreferencesConfig.defaultSmallSeekSeconds,
    this.largeSeekSeconds = PlaybackPreferencesConfig.defaultLargeSeekSeconds,
    this.holdSpeedRate = PlaybackPreferencesConfig.defaultHoldSpeedRate,
    this.showUpNextPrompt = false,
    this.upNextRemainingSeconds,
    this.autoNextCanceledForCurrent = false,
    this.episodeSwitchNotice,
    this.syncStatusMessage,
    this.errorMessage,
  });

  final String? filePath;
  final String? fileName;
  final String? subjectTitle;
  final int? bgmSubjectId;
  final int? bgmEpisodeId;
  final double? parsedEpisode;
  final String? fileHash16mb;
  final bool isHashing;

  /// 起播前统一初始化门禁状态：全部就绪（或用户点跳过/超时）后才自动触发 `play()`。
  final bool isPreparing;
  final bool mediaReady;
  final bool enhancementReady;
  final bool danmakuReady;
  final String? prepStatusText;

  final ShaderPreset shaderPreset;
  final InterpolationMode interpolationMode;
  final HardwareDecodeMode hardwareDecodeMode;
  final String vapourSynthScriptPath;
  final List<LocalMediaFile> playlist;
  final List<PlayerSubtitleOption> subtitleTracks;
  final String activeSubtitleId;

  final bool isFullscreen;
  final bool autoPlayNextEpisode;
  final bool showMiniProgressBar;
  final int smallSeekSeconds;
  final int largeSeekSeconds;
  final double holdSpeedRate;
  final bool showUpNextPrompt;
  final int? upNextRemainingSeconds;
  final bool autoNextCanceledForCurrent;
  final EpisodeSwitchNotice? episodeSwitchNotice;
  final String? syncStatusMessage;
  final String? errorMessage;

  bool get hasActiveEnhancement =>
      shaderPreset != ShaderPreset.off ||
      interpolationMode != InterpolationMode.off;

  String? get enhancementBadgeLabel {
    final s = shaderPreset.shortBadge;
    final i = interpolationMode.shortBadge;
    if (s != null && i != null) return '$s+$i';
    return s ?? i;
  }

  int get currentPlaylistIndex {
    if (filePath == null || playlist.isEmpty) return -1;
    return playlist.indexWhere((f) => f.filePath == filePath);
  }

  bool get hasPreviousEpisode => currentPlaylistIndex > 0;
  bool get hasNextEpisode {
    final idx = currentPlaylistIndex;
    return idx >= 0 && idx < playlist.length - 1;
  }

  LocalMediaFile? get nextEpisode =>
      hasNextEpisode ? playlist[currentPlaylistIndex + 1] : null;

  static String? formatEpisodeSort(double? ep) {
    if (ep == null || !ep.isFinite || ep <= 0) return null;
    final text = ep.truncateToDouble() == ep
        ? ep.toInt().toString().padLeft(2, '0')
        : ep.toString();
    return '第 $text 话';
  }

  String? get formattedEpisodeLabel => formatEpisodeSort(parsedEpisode);

  String? get nextEpisodeLabel {
    final next = nextEpisode;
    if (next == null) return null;
    return formatEpisodeSort(
      next.episodeSort ?? EpisodeParser.parse(next.fileName),
    );
  }

  PlayerViewState copyWith({
    String? filePath,
    String? fileName,
    String? subjectTitle,
    bool clearSubjectTitle = false,
    int? bgmSubjectId,
    bool clearBgmSubjectId = false,
    int? bgmEpisodeId,
    bool clearBgmEpisodeId = false,
    double? parsedEpisode,
    bool clearParsedEpisode = false,
    String? fileHash16mb,
    bool clearFileHash = false,
    bool? isHashing,
    bool? isPreparing,
    bool? mediaReady,
    bool? enhancementReady,
    bool? danmakuReady,
    String? prepStatusText,
    bool clearPrepStatus = false,
    ShaderPreset? shaderPreset,
    InterpolationMode? interpolationMode,
    HardwareDecodeMode? hardwareDecodeMode,
    String? vapourSynthScriptPath,
    List<LocalMediaFile>? playlist,
    List<PlayerSubtitleOption>? subtitleTracks,
    String? activeSubtitleId,
    bool? isFullscreen,
    bool? autoPlayNextEpisode,
    bool? showMiniProgressBar,
    int? smallSeekSeconds,
    int? largeSeekSeconds,
    double? holdSpeedRate,
    bool? showUpNextPrompt,
    int? upNextRemainingSeconds,
    bool clearUpNextRemaining = false,
    bool? autoNextCanceledForCurrent,
    EpisodeSwitchNotice? episodeSwitchNotice,
    String? syncStatusMessage,
    bool clearSyncStatus = false,
    String? errorMessage,
    bool clearError = false,
  }) {
    return PlayerViewState(
      filePath: filePath ?? this.filePath,
      fileName: fileName ?? this.fileName,
      subjectTitle:
          clearSubjectTitle ? null : (subjectTitle ?? this.subjectTitle),
      bgmSubjectId:
          clearBgmSubjectId ? null : (bgmSubjectId ?? this.bgmSubjectId),
      bgmEpisodeId:
          clearBgmEpisodeId ? null : (bgmEpisodeId ?? this.bgmEpisodeId),
      parsedEpisode:
          clearParsedEpisode ? null : (parsedEpisode ?? this.parsedEpisode),
      fileHash16mb:
          clearFileHash ? null : (fileHash16mb ?? this.fileHash16mb),
      isHashing: isHashing ?? this.isHashing,
      isPreparing: isPreparing ?? this.isPreparing,
      mediaReady: mediaReady ?? this.mediaReady,
      enhancementReady: enhancementReady ?? this.enhancementReady,
      danmakuReady: danmakuReady ?? this.danmakuReady,
      prepStatusText:
          clearPrepStatus ? null : (prepStatusText ?? this.prepStatusText),
      shaderPreset: shaderPreset ?? this.shaderPreset,
      interpolationMode: interpolationMode ?? this.interpolationMode,
      hardwareDecodeMode: hardwareDecodeMode ?? this.hardwareDecodeMode,
      vapourSynthScriptPath:
          vapourSynthScriptPath ?? this.vapourSynthScriptPath,
      playlist: playlist ?? this.playlist,
      subtitleTracks: subtitleTracks ?? this.subtitleTracks,
      activeSubtitleId: activeSubtitleId ?? this.activeSubtitleId,
      isFullscreen: isFullscreen ?? this.isFullscreen,
      autoPlayNextEpisode: autoPlayNextEpisode ?? this.autoPlayNextEpisode,
      showMiniProgressBar: showMiniProgressBar ?? this.showMiniProgressBar,
      smallSeekSeconds: smallSeekSeconds ?? this.smallSeekSeconds,
      largeSeekSeconds: largeSeekSeconds ?? this.largeSeekSeconds,
      holdSpeedRate: holdSpeedRate ?? this.holdSpeedRate,
      showUpNextPrompt: showUpNextPrompt ?? this.showUpNextPrompt,
      upNextRemainingSeconds: clearUpNextRemaining
          ? null
          : (upNextRemainingSeconds ?? this.upNextRemainingSeconds),
      autoNextCanceledForCurrent:
          autoNextCanceledForCurrent ?? this.autoNextCanceledForCurrent,
      episodeSwitchNotice: episodeSwitchNotice ?? this.episodeSwitchNotice,
      syncStatusMessage: clearSyncStatus
          ? null
          : (syncStatusMessage ?? this.syncStatusMessage),
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

final playerEngineProvider = Provider<MpvPlayerEngine>((ref) {
  final engine = MpvPlayerEngine();
  ref.onDispose(engine.dispose);
  return engine;
});

final playerControllerProvider =
    NotifierProvider<PlayerController, PlayerViewState>(PlayerController.new);

class PlayerController extends Notifier<PlayerViewState> {
  PlayerEngine get _engine => ref.read(playerEngineProvider);

  StreamSubscription<Duration>? _positionSub;
  StreamSubscription<bool>? _playingSub;
  StreamSubscription<bool>? _completedSub;
  StreamSubscription<List<PlayerSubtitleOption>>? _subtitleTracksSub;
  StreamSubscription<String>? _activeSubtitleSub;
  ListenerId? _windowFullscreenListenerId;
  DateTime _lastProgressSave = DateTime.fromMillisecondsSinceEpoch(0);
  EpisodeSyncTracker? _activeSyncTracker;
  double _syncThresholdForCurrentFile = AppConstants.defaultSyncThreshold;
  bool _autoNextTriggeredForCurrentFile = false;
  int _openSessionId = 0;
  int _episodeSwitchSeq = 0;
  bool _userSkippedPrep = false;
  bool _pausedByExit = false;
  bool _enhancementPrefsLoaded = false;
  bool _playbackPrefsLoaded = false;
  bool _disposed = false;
  double _lastAudibleVolume = 100.0;

  /// 播放期间续播进度兜底写盘间隔（暂停、切集、返回、播完及退出应用均会立即落盘，此间隔仅作异常崩溃兜底）。
  static const Duration progressSaveInterval = Duration(seconds: 10);

  @visibleForTesting
  EpisodeSyncTracker? get activeSyncTrackerForTesting => _activeSyncTracker;

  /// 计算临近播完弹出「下一集提示」的提前量窗口（标准番剧为最后 15 秒，极短视频自适应为 20% 时长）。
  static Duration computeUpNextLeadWindow(Duration duration) {
    if (duration <= Duration.zero) return Duration.zero;
    if (duration >= const Duration(seconds: 60)) {
      return const Duration(seconds: 15);
    }
    final ms = (duration.inMilliseconds * 0.2).round().clamp(3000, 15000);
    return Duration(milliseconds: ms);
  }

  @override
  PlayerViewState build() {
    _disposed = false;
    final wakelock = ref.read(playbackWakelockProvider);
    _attachPlayingWakelockWatcher(wakelock);
    _attachNativeFullscreenWatcher();
    ref.onDispose(() {
      _disposed = true;
      _positionSub?.cancel();
      _playingSub?.cancel();
      _completedSub?.cancel();
      _subtitleTracksSub?.cancel();
      _activeSubtitleSub?.cancel();
      _detachNativeFullscreenWatcher();
      unawaited(wakelock.setPlaying(false));
    });
    unawaited(_ensureEnhancementPrefsLoaded());
    unawaited(_ensurePlaybackPrefsLoaded());
    return const PlayerViewState();
  }

  void _attachPlayingWakelockWatcher(PlaybackWakelockManager wakelock) {
    _playingSub?.cancel();
    try {
      var wasPlaying = _engine.isPlaying;
      if (wasPlaying) {
        unawaited(wakelock.setPlaying(true));
      }
      _playingSub = _engine.playingStream.listen((playing) {
        if (_disposed) return;
        unawaited(wakelock.setPlaying(playing));
        // 播放暂停瞬间立即落盘续播进度，保证暂停后关闭窗口或切换页面零秒误差
        if (wasPlaying && !playing && !state.isPreparing && state.filePath != null) {
          _lastProgressSave = DateTime.now();
          unawaited(saveCurrentPlaybackPosition());
        }
        wasPlaying = playing;
      });
    } catch (_) {}
  }

  void _attachNativeFullscreenWatcher() {
    if (kIsWeb ||
        !(Platform.isMacOS || Platform.isWindows || Platform.isLinux) ||
        Platform.environment.containsKey('FLUTTER_TEST')) {
      return;
    }
    try {
      final window = WindowManager.instance.getCurrent();
      if (window == null) return;
      _windowFullscreenListenerId = window.addListener((event) {
        if (_disposed) return;
        if (event is WindowEnteredFullScreenEvent && !state.isFullscreen) {
          state = state.copyWith(isFullscreen: true);
        } else if (event is WindowExitedFullScreenEvent &&
            state.isFullscreen) {
          state = state.copyWith(isFullscreen: false);
        }
      });
    } catch (_) {}
  }

  void _detachNativeFullscreenWatcher() {
    final id = _windowFullscreenListenerId;
    if (id == null) return;
    _windowFullscreenListenerId = null;
    try {
      WindowManager.instance.getCurrent()?.removeListener(id);
    } catch (_) {}
  }

  Future<void> _ensureEnhancementPrefsLoaded() async {
    if (_enhancementPrefsLoaded || _disposed) return;
    try {
      final cfg = await ref
          .read(settingsRepositoryProvider)
          .loadVideoEnhancementConfig();
      if (_disposed || _enhancementPrefsLoaded) return;
      _enhancementPrefsLoaded = true;
      if (cfg.shaderPreset != state.shaderPreset ||
          cfg.interpolationMode != state.interpolationMode ||
          cfg.hardwareDecodeMode != state.hardwareDecodeMode ||
          cfg.vapourSynthScriptPath != state.vapourSynthScriptPath) {
        state = state.copyWith(
          shaderPreset: cfg.shaderPreset,
          interpolationMode: cfg.interpolationMode,
          hardwareDecodeMode: cfg.hardwareDecodeMode,
          vapourSynthScriptPath: cfg.vapourSynthScriptPath,
        );
      }
    } catch (_) {
      _enhancementPrefsLoaded = true;
    }
  }

  Future<void> _ensurePlaybackPrefsLoaded() async {
    if (_playbackPrefsLoaded || _disposed) return;
    try {
      final prefs = await ref
          .read(settingsRepositoryProvider)
          .loadPlaybackPreferences();
      if (_disposed || _playbackPrefsLoaded) return;
      _playbackPrefsLoaded = true;
      applyPlaybackPreferences(prefs);
    } catch (_) {
      _playbackPrefsLoaded = true;
    }
  }

  void applyPlaybackPreferences(PlaybackPreferencesConfig prefs) {
    _playbackPrefsLoaded = true;
    final nextSmall =
        PlaybackPreferencesConfig.clampSmallSeek(prefs.smallSeekSeconds);
    final nextLarge =
        PlaybackPreferencesConfig.clampLargeSeek(prefs.largeSeekSeconds);
    final nextHold =
        PlaybackPreferencesConfig.clampHoldSpeedRate(prefs.holdSpeedRate);
    if (prefs.autoPlayNextEpisode == state.autoPlayNextEpisode &&
        prefs.showMiniProgressBar == state.showMiniProgressBar &&
        nextSmall == state.smallSeekSeconds &&
        nextLarge == state.largeSeekSeconds &&
        nextHold == state.holdSpeedRate) {
      return;
    }
    state = state.copyWith(
      autoPlayNextEpisode: prefs.autoPlayNextEpisode,
      showMiniProgressBar: prefs.showMiniProgressBar,
      smallSeekSeconds: nextSmall,
      largeSeekSeconds: nextLarge,
      holdSpeedRate: nextHold,
    );
  }

  void setAutoPlayNextEpisode(bool enabled) {
    _playbackPrefsLoaded = true;
    if (state.autoPlayNextEpisode == enabled) return;
    state = state.copyWith(autoPlayNextEpisode: enabled);
  }

  /// 取消当前集的自动连播下一集并隐藏临近提示浮层。
  void cancelAutoNextForCurrentEpisode() {
    state = state.copyWith(
      autoNextCanceledForCurrent: true,
      showUpNextPrompt: false,
      clearUpNextRemaining: true,
    );
  }

  static bool isSupportedVideoFile(String filePath) {
    final ext = p.extension(filePath).toLowerCase();
    return AppConstants.supportedVideoExtensions.contains(ext);
  }

  static bool isSupportedSubtitleFile(String filePath) {
    return LocalSidecarScanner.isSupportedSubtitleFile(filePath);
  }

  /// 确保刚打开的本地视频立即在数据库中建档，即使未配置弹幕源或处于离线状态也能保存续播进度。
  Future<void> _ensureMediaRecordExists(
    String filePath,
    String fileName,
    double? parsedEpisode,
  ) async {
    try {
      final db = ref.read(appDatabaseProvider);
      final existing = await (db.select(db.localMediaFiles)
            ..where((t) => t.filePath.equals(filePath)))
          .getSingleOrNull();
      if (existing != null) return;
      final file = File(filePath);
      final fileSize = file.existsSync() ? file.lengthSync() : 0;
      await db.into(db.localMediaFiles).insert(
            LocalMediaFilesCompanion.insert(
              filePath: filePath,
              fileName: fileName,
              fileSize: fileSize,
              fileHash16mb: '',
              episodeSort: Value(parsedEpisode),
              lastPlayedAt: Value(DateTime.now()),
            ),
            mode: InsertMode.insertOrIgnore,
          );
    } catch (_) {
      // 忽略只读或异常环境下的预建档错误，不影响视频播放。
    }
  }

  /// 等待播放内核解复用出真实视频时长（流关闭时立即释放定时器，兼容测试环境）。
  Future<Duration> _waitForKnownDuration({int? cachedDurationMs}) async {
    if (_engine.currentDuration > Duration.zero) {
      return _engine.currentDuration;
    }
    if (cachedDurationMs != null && cachedDurationMs > 0) {
      return Duration(milliseconds: cachedDurationMs);
    }
    final completer = Completer<Duration>();
    StreamSubscription<Duration>? sub;
    Timer? timer;
    void finish(Duration value) {
      timer?.cancel();
      sub?.cancel();
      if (!completer.isCompleted) {
        completer.complete(value);
      }
    }

    timer = Timer(
      const Duration(milliseconds: 1200),
      () => finish(_engine.currentDuration),
    );
    sub = _engine.durationStream.listen(
      (d) {
        if (d > Duration.zero) finish(d);
      },
      onError: (_) => finish(_engine.currentDuration),
      onDone: () => finish(_engine.currentDuration),
    );
    return completer.future;
  }

  /// 查询当前视频所属番剧的标题与同番剧/同目录选集列表，用于播放页右侧「选集」工作台。
  Future<
      ({
        String? subjectTitle,
        int? bgmSubjectId,
        int? bgmEpisodeId,
        double? episodeSort,
        List<LocalMediaFile> playlist,
      })> _loadContextAndPlaylist(
    String filePath,
    double? fallbackEpisode,
  ) async {
    try {
      final db = ref.read(appDatabaseProvider);
      final current = await (db.select(db.localMediaFiles)
            ..where((t) => t.filePath.equals(filePath)))
          .getSingleOrNull();

      String? subjectTitle;
      final bgmSubjectId = current?.bgmSubjectId;
      List<LocalMediaFile> siblings = const [];

      if (bgmSubjectId != null) {
        final subject = await (db.select(db.animeSubjects)
              ..where((t) => t.bgmSubjectId.equals(bgmSubjectId)))
            .getSingleOrNull();
        if (subject != null) {
          subjectTitle =
              (subject.titleCn != null && subject.titleCn!.trim().isNotEmpty)
                  ? subject.titleCn!.trim()
                  : subject.title;
        }
        siblings = await (db.select(db.localMediaFiles)
              ..where((t) => t.bgmSubjectId.equals(bgmSubjectId)))
            .get();
      } else {
        final dirPrefix = '${p.dirname(filePath)}${p.separator}';
        final allFiles = await db.select(db.localMediaFiles).get();
        siblings = allFiles
            .where((f) => p.dirname(f.filePath) == p.dirname(filePath) || f.filePath.startsWith(dirPrefix))
            .toList();
      }

      siblings.sort(LocalEpisodeCounts.compareEpisodes);

      return (
        subjectTitle: subjectTitle,
        bgmSubjectId: bgmSubjectId,
        bgmEpisodeId: current?.bgmEpisodeId,
        episodeSort: current?.episodeSort ?? fallbackEpisode,
        playlist: List<LocalMediaFile>.unmodifiable(siblings),
      );
    } catch (_) {
      return (
        subjectTitle: null,
        bgmSubjectId: null,
        bgmEpisodeId: null,
        episodeSort: fallbackEpisode,
        playlist: const <LocalMediaFile>[],
      );
    }
  }

  Future<void> openFile(
    String filePath, {
    Duration? startPosition,
    bool notifyNextEpisodeSwitch = false,
    bool switchedByAutoNext = false,
  }) async {
    // 切集前先完整快照旧集独立 tracker 与播放进度，再递増 session 并立即摘除旧集监听
    final outgoingTracker = _activeSyncTracker;
    final outgoingPos = _engine.currentPosition;
    final outgoingDur = _engine.currentDuration;
    final outgoingSubjectId = state.bgmSubjectId;
    final outgoingThreshold = _syncThresholdForCurrentFile;
    final outgoingWasPreparing = state.isPreparing;

    final session = ++_openSessionId;
    _activeSyncTracker = null;
    _userSkippedPrep = false;
    _pausedByExit = false;
    _autoNextTriggeredForCurrentFile = false;

    _positionSub?.cancel();
    _positionSub = null;
    _completedSub?.cancel();
    _completedSub = null;

    if (!outgoingWasPreparing &&
        outgoingTracker != null &&
        outgoingTracker.filePath != filePath &&
        outgoingTracker.canAttemptLeave(
          position: outgoingPos,
          duration: outgoingDur,
          threshold: outgoingThreshold,
        )) {
      final outgoingRatio =
          outgoingPos.inMilliseconds / outgoingDur.inMilliseconds;
      unawaited(
        _requestEpisodeSync(
          tracker: outgoingTracker,
          ratio: outgoingRatio,
          trigger: EpisodeSyncTrigger.leave,
          bgmSubjectIdHint: outgoingSubjectId,
        ),
      );
    }

    await saveCurrentPlaybackPosition();
    if (session != _openSessionId) return;

    await _ensureEnhancementPrefsLoaded();
    await _ensurePlaybackPrefsLoaded();
    if (session != _openSessionId) return;

    try {
      _syncThresholdForCurrentFile =
          (await ref.read(settingsRepositoryProvider).loadBangumiConfig())
              .syncThreshold;
    } catch (_) {
      _syncThresholdForCurrentFile = AppConstants.defaultSyncThreshold;
    }
    if (session != _openSessionId) return;

    final fileName = p.basename(filePath);
    final rawParsedEpisode = EpisodeParser.parse(fileName);

    ref.read(danmakuControllerProvider.notifier).resetForNewFile();

    var resumePosition = startPosition;
    int? cachedDurationMs;
    {
      final db = ref.read(appDatabaseProvider);
      final cached = await (db.select(db.localMediaFiles)
            ..where((t) => t.filePath.equals(filePath)))
          .getSingleOrNull();
      cachedDurationMs = cached?.durationMs;
      if (resumePosition == null &&
          cached != null &&
          cached.lastPositionMs > 3000) {
        resumePosition = Duration(milliseconds: cached.lastPositionMs);
      }
    }

    final contextInfo = await _loadContextAndPlaylist(
      filePath,
      rawParsedEpisode,
    );
    if (session != _openSessionId) return;

    final effectiveEpisode = contextInfo.episodeSort;
    final switchNotice = notifyNextEpisodeSwitch
        ? EpisodeSwitchNotice(
            seq: ++_episodeSwitchSeq,
            fileName: fileName,
            isAutoNext: switchedByAutoNext,
            episodeLabel: PlayerViewState.formatEpisodeSort(effectiveEpisode),
          )
        : null;

    state = state.copyWith(
      filePath: filePath,
      fileName: fileName,
      subjectTitle: contextInfo.subjectTitle,
      clearSubjectTitle: contextInfo.subjectTitle == null,
      bgmSubjectId: contextInfo.bgmSubjectId,
      clearBgmSubjectId: contextInfo.bgmSubjectId == null,
      bgmEpisodeId: contextInfo.bgmEpisodeId,
      clearBgmEpisodeId: contextInfo.bgmEpisodeId == null,
      parsedEpisode: effectiveEpisode,
      clearParsedEpisode: effectiveEpisode == null,
      playlist: contextInfo.playlist,
      clearFileHash: true,
      isHashing: true,
      isPreparing: true,
      mediaReady: false,
      enhancementReady: false,
      danmakuReady: false,
      prepStatusText: '正在加载本地视频流与定位续播进度…',
      showUpNextPrompt: false,
      clearUpNextRemaining: true,
      autoNextCanceledForCurrent: false,
      episodeSwitchNotice: switchNotice,
      clearSyncStatus: true,
      clearError: true,
    );

    // 阶段 1：预先同步画质增强与该目录记住的字幕偏好至引擎，再以暂停模式打开媒体流定位至续播位置
    try {
      final dirPath = p.dirname(filePath);
      final persistedSubPref = await ref
          .read(settingsRepositoryProvider)
          .loadSubtitlePreferenceForDirectory(dirPath);
      if (session != _openSessionId) return;
      if (persistedSubPref != null) {
        _engine.setPreferredSubtitleForDirectory(dirPath, persistedSubPref);
      }
    } catch (_) {}

    try {
      await _engine.applyHardwareDecode(state.hardwareDecodeMode);
      await _engine.applyShaderPreset(state.shaderPreset);
      await _engine.applyInterpolation(
        state.interpolationMode,
        customVfScript: state.vapourSynthScriptPath.trim().isEmpty
            ? null
            : state.vapourSynthScriptPath.trim(),
      );
    } catch (_) {}

    try {
      await _engine.open(
        filePath,
        startPosition: resumePosition,
        autoPlay: false,
      );
    } catch (e, st) {
      AppLogger.e(
        'player.open',
        () => '打开本地视频失败: $filePath',
        error: e,
        stackTrace: st,
      );
      if (session != _openSessionId) return;
      state = state.copyWith(
        isHashing: false,
        isPreparing: false,
        clearPrepStatus: true,
        errorMessage: '无法打开视频文件: $e',
      );
      return;
    }

    await _ensureMediaRecordExists(filePath, fileName, effectiveEpisode);
    if (session != _openSessionId) return;

    // 刷新一次选集列表（刚拖入的新单集在预建档后即可出现在列表中）
    if (state.playlist.isEmpty) {
      final refreshed = await _loadContextAndPlaylist(
        filePath,
        effectiveEpisode,
      );
      if (session != _openSessionId) return;
      state = state.copyWith(playlist: refreshed.playlist);
    }

    final tracker = EpisodeSyncTracker(
      session: session,
      filePath: filePath,
      initialPosition: resumePosition,
    );
    _activeSyncTracker = tracker;
    _attachProgressWatcher(tracker);
    _attachCompletedWatcher(tracker);
    _attachSubtitleWatcher();
    final resolvedDuration = await _waitForKnownDuration(
      cachedDurationMs: cachedDurationMs,
    );
    if (session != _openSessionId) return;

    state = state.copyWith(
      mediaReady: true,
      enhancementReady: true,
      prepStatusText: '正在匹配并装载多源弹幕池…',
    );

    // 阶段 3：后台 Isolate 计算 16MB 指纹 + 多源弹幕拉取合并（带 12s 超时自动放行兜底）
    try {
      final hash = await FileHashUtil.computeFirst16MbMd5(filePath);
      if (session != _openSessionId) return;
      state = state.copyWith(fileHash16mb: hash, isHashing: false);

      final danmakuFuture = ref
          .read(danmakuControllerProvider.notifier)
          .loadForFile(
            filePath: filePath,
            fileHash16mb: hash,
            durationSeconds: resolvedDuration.inSeconds,
            parsedEpisode: effectiveEpisode,
          );

      await _awaitWithCancelableGate(
        danmakuFuture,
        const Duration(seconds: 12),
      );
      if (session != _openSessionId) return;

      // 弹幕加载完后异步补充 Bangumi 映射（仅针对未走媒体库目录绑定的独立文件）
      unawaited(_syncBangumiMappingIfNeeded(tracker, effectiveEpisode));
    } catch (_) {
      if (session == _openSessionId) {
        state = state.copyWith(isHashing: false);
      }
    }

    if (session != _openSessionId) return;
    state = state.copyWith(
      danmakuReady: true,
      isPreparing: false,
      clearPrepStatus: true,
    );

    // 所有初始化阶段就绪：若用户未离开播放页且未提前手动接管，正式同步起播！
    if (!_pausedByExit && !_userSkippedPrep) {
      await _engine.play();
    }
  }

  Future<void> _awaitWithCancelableGate(
    Future<void> work,
    Duration maxWait,
  ) async {
    final completer = Completer<void>();
    final timer = Timer(maxWait, () {
      if (!completer.isCompleted) completer.complete();
    });
    work.whenComplete(() {
      timer.cancel();
      if (!completer.isCompleted) completer.complete();
    });
    await completer.future;
    timer.cancel();
  }

  Future<void> _syncBangumiMappingIfNeeded(
    EpisodeSyncTracker tracker,
    double? parsedEpisode,
  ) async {
    final dandanAnimeId = ref.read(danmakuControllerProvider).dandanAnimeId;
    if (dandanAnimeId == null ||
        _disposed ||
        _openSessionId != tracker.session) {
      return;
    }
    try {
      await ref.read(bangumiRepositoryProvider).resolveAndCacheMapping(
            filePath: tracker.filePath,
            dandanAnimeId: dandanAnimeId,
            episodeSort: parsedEpisode,
          );
    } catch (_) {
      return;
    }

    if (_disposed) return;

    int? updatedSubjectId;
    int? updatedEpisodeId;
    try {
      final db = ref.read(appDatabaseProvider);
      final updated = await (db.select(db.localMediaFiles)
            ..where((t) => t.filePath.equals(tracker.filePath)))
          .getSingleOrNull();
      updatedSubjectId = updated?.bgmSubjectId;
      updatedEpisodeId = updated?.bgmEpisodeId;
    } catch (_) {}

    if (_disposed ||
        _openSessionId != tracker.session ||
        state.filePath != tracker.filePath) {
      return;
    }

    if (updatedSubjectId != state.bgmSubjectId ||
        updatedEpisodeId != state.bgmEpisodeId) {
      state = state.copyWith(
        bgmSubjectId: updatedSubjectId,
        bgmEpisodeId: updatedEpisodeId,
      );
    }

    if (updatedSubjectId != null &&
        updatedEpisodeId != null &&
        !state.isPreparing &&
        !tracker.isPendingPostJumpSettle) {
      final duration = _engine.currentDuration;
      if (duration > Duration.zero) {
        final ratio =
            _engine.currentPosition.inMilliseconds / duration.inMilliseconds;
        if (ratio >= _syncThresholdForCurrentFile) {
          unawaited(
            _requestEpisodeSync(
              tracker: tracker,
              ratio: ratio,
              trigger: EpisodeSyncTrigger.mappingReady,
              bgmSubjectIdHint: updatedSubjectId,
            ),
          );
        }
      }
    }
  }

  /// 用户在预加载遮罩上点击「立即开始播放」时，跳过等待立即起播，弹幕在后台继续挂载。
  Future<void> skipPreparationAndPlay() async {
    _userSkippedPrep = true;
    state = state.copyWith(isPreparing: false, clearPrepStatus: true);
    await _engine.play();
  }

  /// 离开播放页（点返回或切换到左侧导航其它栏目）时显式暂停、保存进度、收尾点格子并休眠释放 GPU 视频显存。
  Future<void> pauseForNavigationExit() async {
    _pausedByExit = true;
    final outgoingTracker = _activeSyncTracker;
    final outgoingPos = _engine.currentPosition;
    final outgoingDur = _engine.currentDuration;
    final outgoingSubjectId = state.bgmSubjectId;
    final outgoingThreshold = _syncThresholdForCurrentFile;
    final wasPreparing = state.isPreparing;

    if (wasPreparing) {
      state = state.copyWith(isPreparing: false, clearPrepStatus: true);
    }
    if (_engine.isPlaying) {
      await _engine.pause();
    }
    await ref.read(playbackWakelockProvider).setPlaying(false);
    await saveCurrentPlaybackPosition();

    if (!wasPreparing &&
        outgoingTracker != null &&
        outgoingTracker.canAttemptLeave(
          position: outgoingPos,
          duration: outgoingDur,
          threshold: outgoingThreshold,
        )) {
      final outgoingRatio =
          outgoingPos.inMilliseconds / outgoingDur.inMilliseconds;
      unawaited(
        _requestEpisodeSync(
          tracker: outgoingTracker,
          ratio: outgoingRatio,
          trigger: EpisodeSyncTrigger.leave,
          bgmSubjectIdHint: outgoingSubjectId,
        ),
      );
    }

    try {
      await _engine.hibernate();
    } on UnimplementedError catch (_) {
      // 兼容单元测试中的轻量 FakeEngine 替身
    }
    await exitFullscreen();
  }

  VideoEnhancementConfig _currentEnhancementConfig() {
    return VideoEnhancementConfig(
      shaderPreset: state.shaderPreset,
      interpolationMode: state.interpolationMode,
      hardwareDecodeMode: state.hardwareDecodeMode,
      vapourSynthScriptPath: state.vapourSynthScriptPath,
    );
  }

  Future<void> setShaderPreset(
    ShaderPreset preset, {
    bool persist = true,
  }) async {
    _enhancementPrefsLoaded = true;
    state = state.copyWith(shaderPreset: preset);
    try {
      await _engine.applyShaderPreset(preset);
    } catch (_) {}
    if (persist) {
      try {
        await ref
            .read(videoEnhancementConfigProvider.notifier)
            .save(_currentEnhancementConfig());
      } catch (_) {}
    }
  }

  Future<void> setInterpolationMode(
    InterpolationMode mode, {
    bool persist = true,
  }) async {
    _enhancementPrefsLoaded = true;
    state = state.copyWith(interpolationMode: mode);
    try {
      await _engine.applyInterpolation(
        mode,
        customVfScript: state.vapourSynthScriptPath.trim().isEmpty
            ? null
            : state.vapourSynthScriptPath.trim(),
      );
    } catch (_) {}
    if (persist) {
      try {
        await ref
            .read(videoEnhancementConfigProvider.notifier)
            .save(_currentEnhancementConfig());
      } catch (_) {}
    }
  }

  Future<void> applyVideoEnhancementConfig(
    VideoEnhancementConfig config,
  ) async {
    _enhancementPrefsLoaded = true;
    final prevHwdec = state.hardwareDecodeMode;
    final prevShader = state.shaderPreset;
    final prevInterp = state.interpolationMode;
    final prevVpy = state.vapourSynthScriptPath;

    state = state.copyWith(
      shaderPreset: config.shaderPreset,
      interpolationMode: config.interpolationMode,
      hardwareDecodeMode: config.hardwareDecodeMode,
      vapourSynthScriptPath: config.vapourSynthScriptPath,
    );

    try {
      if (prevHwdec != config.hardwareDecodeMode) {
        await _engine.applyHardwareDecode(config.hardwareDecodeMode);
      }
      if (prevShader != config.shaderPreset) {
        await _engine.applyShaderPreset(config.shaderPreset);
      }
      if (prevInterp != config.interpolationMode ||
          prevVpy != config.vapourSynthScriptPath) {
        await _engine.applyInterpolation(
          config.interpolationMode,
          customVfScript: config.vapourSynthScriptPath.trim().isEmpty
              ? null
              : config.vapourSynthScriptPath.trim(),
        );
      }
    } catch (_) {}
  }

  Future<void> playPreviousEpisode() async {
    final idx = state.currentPlaylistIndex;
    if (idx > 0) {
      await openFile(state.playlist[idx - 1].filePath);
    }
  }

  Future<void> playNextEpisode({bool isAutoNext = false}) async {
    final idx = state.currentPlaylistIndex;
    if (idx >= 0 && idx < state.playlist.length - 1) {
      await openFile(
        state.playlist[idx + 1].filePath,
        notifyNextEpisodeSwitch: true,
        switchedByAutoNext: isAutoNext,
      );
    }
  }

  /// 从右侧「选集」列表点击切换剧集；若恰好点击紧邻的下一集，同样触发「已切换到下一集」播报。
  Future<void> openEpisodeFromPlaylist(LocalMediaFile target) async {
    final isImmediateNext = state.nextEpisode?.filePath == target.filePath;
    await openFile(
      target.filePath,
      notifyNextEpisodeSwitch: isImmediateNext,
      switchedByAutoNext: false,
    );
  }

  Future<void> seekSmallBackward() =>
      seekRelative(Duration(seconds: -state.smallSeekSeconds));

  Future<void> seekSmallForward() =>
      seekRelative(Duration(seconds: state.smallSeekSeconds));

  Future<void> seekLargeBackward() =>
      seekRelative(Duration(seconds: -state.largeSeekSeconds));

  Future<void> seekLargeForward() =>
      seekRelative(Duration(seconds: state.largeSeekSeconds));

  Future<void> skipIntro85s() => seekLargeForward();

  void _attachSubtitleWatcher() {
    _subtitleTracksSub?.cancel();
    _activeSubtitleSub?.cancel();
    try {
      state = state.copyWith(
        subtitleTracks: _engine.currentSubtitleTracks,
        activeSubtitleId: _engine.activeSubtitleId,
      );
      _subtitleTracksSub = _engine.subtitleTracksStream.listen((tracks) {
        state = state.copyWith(subtitleTracks: tracks);
      });
      _activeSubtitleSub = _engine.activeSubtitleIdStream.listen((id) {
        state = state.copyWith(activeSubtitleId: id);
      });
    } catch (_) {
      // 测试环境中未实现字幕流的轻量 FakeEngine 安全跳过
    }
  }

  Future<void> selectSubtitleTrack(String trackId) async {
    await _engine.selectSubtitleTrack(trackId);
    state = state.copyWith(
      subtitleTracks: _engine.currentSubtitleTracks,
      activeSubtitleId: _engine.activeSubtitleId,
    );
    _persistCurrentDirectorySubtitlePreference();
  }

  Future<PlayerSubtitleOption?> loadExternalSubtitleFile(
    String subtitlePath,
  ) async {
    final added = await _engine.loadExternalSubtitleFile(subtitlePath);
    state = state.copyWith(
      subtitleTracks: _engine.currentSubtitleTracks,
      activeSubtitleId: _engine.activeSubtitleId,
    );
    if (added != null) {
      _persistCurrentDirectorySubtitlePreference();
    }
    return added;
  }

  void _persistCurrentDirectorySubtitlePreference() {
    final activePath = state.filePath;
    if (activePath == null || activePath.isEmpty) return;
    final dirPath = p.dirname(activePath);
    try {
      final pref = _engine.preferredSubtitleForDirectory(dirPath);
      if (pref == null) return;
      unawaited(
        ref
            .read(settingsRepositoryProvider)
            .saveSubtitlePreferenceForDirectory(dirPath, pref),
      );
    } catch (_) {}
  }

  void _attachCompletedWatcher(EpisodeSyncTracker tracker) {
    _completedSub?.cancel();
    try {
      _completedSub = _engine.completedStream.listen((completed) {
        if (!completed ||
            _disposed ||
            _openSessionId != tracker.session ||
            !identical(_activeSyncTracker, tracker)) {
          return;
        }
        unawaited(_handlePlaybackCompleted(tracker));
      });
    } catch (_) {
      // 兼容单元测试中未实现 completedStream 的轻量 FakeEngine
    }
  }

  Future<void> _handlePlaybackCompleted(EpisodeSyncTracker tracker) async {
    if (_disposed ||
        _openSessionId != tracker.session ||
        state.filePath != tracker.filePath ||
        _pausedByExit ||
        _autoNextTriggeredForCurrentFile) {
      return;
    }
    final duration = _engine.currentDuration;
    if (duration > Duration.zero) {
      await _persistPosition(tracker.filePath, duration, duration);
      await _requestEpisodeSync(
        tracker: tracker,
        ratio: 1.0,
        trigger: EpisodeSyncTrigger.completed,
        bgmSubjectIdHint: state.bgmSubjectId,
      );
    }
    if (_disposed ||
        _openSessionId != tracker.session ||
        state.filePath != tracker.filePath ||
        _pausedByExit) {
      return;
    }
    if (state.hasNextEpisode &&
        state.autoPlayNextEpisode &&
        !state.autoNextCanceledForCurrent) {
      _autoNextTriggeredForCurrentFile = true;
      await playNextEpisode(isAutoNext: true);
    }
  }

  void _attachProgressWatcher(EpisodeSyncTracker tracker) {
    _positionSub?.cancel();
    _positionSub = _engine.positionStream.listen((position) async {
      if (_disposed ||
          _openSessionId != tracker.session ||
          state.filePath != tracker.filePath ||
          !identical(_activeSyncTracker, tracker)) {
        return;
      }
      final duration = _engine.currentDuration;
      if (duration <= Duration.zero) return;

      // 临近当前集结尾时展示「即将播放下一集」提示卡片（往回 Seek 离开窗口后自动收起）
      if (state.hasNextEpisode && !state.isPreparing) {
        final remaining = duration - position;
        final leadWindow = computeUpNextLeadWindow(duration);
        final inWindow = remaining > Duration.zero &&
            remaining <= leadWindow &&
            position.inMilliseconds >= (duration.inMilliseconds * 0.5);
        if (inWindow && !state.autoNextCanceledForCurrent) {
          final remSec = (remaining.inMilliseconds / 1000.0).ceil().clamp(1, 99);
          if (!state.showUpNextPrompt || state.upNextRemainingSeconds != remSec) {
            state = state.copyWith(
              showUpNextPrompt: true,
              upNextRemainingSeconds: remSec,
            );
          }
        } else if (state.showUpNextPrompt &&
            remaining > leadWindow + const Duration(seconds: 3)) {
          state = state.copyWith(
            showUpNextPrompt: false,
            clearUpNextRemaining: true,
          );
        }
      }

      // 起播准备门禁未放行前不计入进度稳态，放行后通过单集状态机同步校验并触发点格子
      if (!state.isPreparing &&
          tracker.recordPositionAndCheckThreshold(
            position: position,
            duration: duration,
            threshold: _syncThresholdForCurrentFile,
          )) {
        final ratio = position.inMilliseconds / duration.inMilliseconds;
        unawaited(
          _requestEpisodeSync(
            tracker: tracker,
            ratio: ratio,
            trigger: EpisodeSyncTrigger.threshold,
            bgmSubjectIdHint: state.bgmSubjectId,
          ),
        );
      }

      final now = DateTime.now();
      if (now.difference(_lastProgressSave) >= progressSaveInterval) {
        _lastProgressSave = now;
        await _persistPosition(tracker.filePath, position, duration);
      }
    });
  }

  /// 全控制器唯一的自动点格子状态机调度入口。
  ///
  /// - 同步进入 `syncing` 互斥态，避免并发重入与 `completed` + `leave` 双发；
  /// - 切集后的旧集回包依然完成数据库落盘、上游 Provider 刷新与离线队列顺带重放；
  /// - 仅在仍停留在当前 `(session, filePath)` 时更新播放器顶部状态提示文案。
  Future<void> _requestEpisodeSync({
    required EpisodeSyncTracker tracker,
    required double ratio,
    required EpisodeSyncTrigger trigger,
    int? bgmSubjectIdHint,
  }) async {
    if (_disposed || !tracker.canAttempt(trigger)) return;
    tracker.markSyncing(trigger);

    BangumiSyncOutcome outcome;
    try {
      outcome = await ref
          .read(bangumiRepositoryProvider)
          .trySyncEpisodeWatched(
            filePath: tracker.filePath,
            progressRatio: ratio,
          );
      tracker.applyOutcome(outcome);
    } catch (_) {
      tracker.markRetryableAfterError();
      return;
    }

    if (outcome == BangumiSyncOutcome.synced && !_disposed) {
      await _notifySyncSucceeded(
        filePath: tracker.filePath,
        subjectIdHint: bgmSubjectIdHint,
      );
    }

    if (_disposed ||
        _openSessionId != tracker.session ||
        state.filePath != tracker.filePath) {
      return;
    }

    final msg = switch (outcome) {
      BangumiSyncOutcome.synced => '已自动在 Bangumi 点亮本集（看过）',
      BangumiSyncOutcome.queuedOffline => '网络异常，本集已加入离线点格子队列',
      BangumiSyncOutcome.skippedNotWatching =>
        '该番剧在 Bangumi 非「在看」状态，已跳过点格子',
      _ => null,
    };
    if (msg != null) {
      state = state.copyWith(syncStatusMessage: msg);
    }
  }

  Future<void> _notifySyncSucceeded({
    required String filePath,
    int? subjectIdHint,
  }) async {
    var subjectId = subjectIdHint;
    if (subjectId == null) {
      try {
        final db = ref.read(appDatabaseProvider);
        final media = await (db.select(db.localMediaFiles)
              ..where((t) => t.filePath.equals(filePath)))
            .getSingleOrNull();
        subjectId = media?.bgmSubjectId;
      } catch (_) {}
    }
    if (_disposed) return;

    if (subjectId != null) {
      try {
        ref.invalidate(subjectDetailProvider(subjectId));
      } catch (_) {}
    }

    try {
      ref.invalidate(collectionsProvider(BangumiCollectionType.doing));
    } catch (_) {}

    try {
      if (ref.read(libraryControllerProvider.exists)) {
        unawaited(
          ref
              .read(libraryControllerProvider.notifier)
              .reload()
              .catchError((_) {}),
        );
      }
    } catch (_) {}

    try {
      unawaited(
        ref
            .read(bangumiRepositoryProvider)
            .replaySyncQueue()
            .catchError((_) => 0),
      );
    } catch (_) {}
  }

  Future<void> saveCurrentPlaybackPosition() async {
    final filePath = state.filePath;
    if (filePath == null) return;
    await _persistPosition(
      filePath,
      _engine.currentPosition,
      _engine.currentDuration,
    );
  }

  Future<void> _persistPosition(
    String filePath,
    Duration position,
    Duration duration,
  ) async {
    try {
      final db = ref.read(appDatabaseProvider);
      await (db.update(db.localMediaFiles)
            ..where((t) => t.filePath.equals(filePath)))
          .write(
        LocalMediaFilesCompanion(
          lastPositionMs: Value(position.inMilliseconds),
          durationMs: duration.inMilliseconds > 0
              ? Value(duration.inMilliseconds)
              : const Value.absent(),
          lastPlayedAt: Value(DateTime.now()),
        ),
      );
    } catch (_) {}
  }

  Future<void> togglePlayOrPause() async {
    if (state.isPreparing) {
      await skipPreparationAndPlay();
      return;
    }
    await _engine.playOrPause();
  }

  Future<void> seekRelative(Duration delta) async {
    final target = _engine.currentPosition + delta;
    final duration = _engine.currentDuration;
    if (target.isNegative) {
      await _engine.seek(Duration.zero);
    } else if (duration > Duration.zero && target > duration) {
      await _engine.seek(duration);
    } else {
      await _engine.seek(target);
    }
  }

  Future<void> adjustVolume(double delta) =>
      setVolume(_engine.currentVolume + delta);

  Future<void> setVolume(double volume) {
    final clamped = volume.clamp(0.0, 100.0).toDouble();
    if (clamped > 0) {
      _lastAudibleVolume = clamped;
    }
    return _engine.setVolume(clamped);
  }

  /// 一键静音切换：静音前记住非零音量，取消静音时恢复原音量（若此前过小或为 0 则恢复至 50%）。
  Future<double> toggleMute() async {
    final current = _engine.currentVolume;
    if (current > 0) {
      if (current >= 5) {
        _lastAudibleVolume = current;
      }
      await _engine.setVolume(0);
      return 0;
    }
    final restored = _lastAudibleVolume >= 5 ? _lastAudibleVolume : 50.0;
    await _engine.setVolume(restored);
    return restored;
  }

  Future<void> setRate(double rate) => _engine.setRate(rate);

  Future<void> toggleFullscreen() async {
    if (!kIsWeb && (Platform.isMacOS || Platform.isWindows || Platform.isLinux)) {
      final window = WindowManager.instance.getCurrent();
      final next = !state.isFullscreen;
      if (window != null) {
        window.isFullScreen = next;
      }
      state = state.copyWith(isFullscreen: next);
    }
  }

  Future<void> exitFullscreen() async {
    if (state.isFullscreen &&
        !kIsWeb &&
        (Platform.isMacOS || Platform.isWindows || Platform.isLinux)) {
      final window = WindowManager.instance.getCurrent();
      if (window != null) {
        window.isFullScreen = false;
      }
      state = state.copyWith(isFullscreen: false);
    }
  }
}
