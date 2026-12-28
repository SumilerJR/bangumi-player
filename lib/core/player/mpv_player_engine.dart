import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:path/path.dart' as p;

import '../logging/app_logger.dart';
import 'local_sidecar_scanner.dart';
import 'player_engine.dart';
import 'shader_preset.dart';
import 'vapoursynth_manager.dart';

/// `media_kit` (`libmpv`) implementation of [PlayerEngine].
///
/// 显存治理与 macOS 稳定性策略（针对 `media_kit_video` `TextureHW` 与 `CVOpenGLTextureCache`）：
/// 1. **按需懒加载**：未打开视频文件前不创建原生 `mpv_handle` 与 OpenGL `TextureHW`，空闲态显存 0 占用；
/// 2. **切集复用原生实例**：同一会话内切换剧集时直接复用当前 `Player` / `VideoController` / `TextureHW`
///    （3 槽环形缓冲原地复用，零泄漏且秒切），避免高频触发 `media_kit_video` macOS `TextureHW.deinit` 竞态；
/// 3. **安全静默销毁与生命周期串行锁**：在离开播放页 `hibernate()`、macOS 4K↔1x 超分倍率切换或 `dispose()`
///    需要销毁 `Player` 时，通过异步串行锁确保绝不并发存在多个 `mpv` core，且销毁前先 `vid=no` + `stop()`
///    并等待主线程排空已入队的 `TextureHW.updateCallback` 回调，防止释放后主线程访问空指针（`SIGSEGV`）；
/// 4. **本地文件解复用缓存收敛**：将 `libmpv` 默认面向网络流的 `150MB + 50MB` 包缓存收敛至 `32MB + 16MB`。
class MpvPlayerEngine implements PlayerEngine {
  MpvPlayerEngine({Player Function()? playerFactory, bool createVideoOutput = true})
      : _playerFactory = playerFactory,
        _createVideoOutput = createVideoOutput;

  final Player Function()? _playerFactory;
  final bool _createVideoOutput;

  Player? _player;
  final ValueNotifier<VideoController?> _videoControllerNotifier =
      ValueNotifier<VideoController?>(null);

  StreamSubscription<Duration>? _posForwardSub;
  StreamSubscription<Duration>? _durForwardSub;
  StreamSubscription<bool>? _playingForwardSub;
  StreamSubscription<bool>? _completedForwardSub;
  StreamSubscription<double>? _rateForwardSub;
  StreamSubscription<double>? _volForwardSub;
  StreamSubscription<Tracks>? _tracksSub;
  StreamSubscription<Track>? _trackSub;
  StreamSubscription<VideoParams>? _videoParamsSub;
  StreamSubscription<PlayerLog>? _logSub;
  Timer? _postSwitchSyncTimer;
  Timer? _telemetryLogTimer;
  int? _lastTelemetryVoDrops;
  DateTime? _lastTelemetryAt;

  final StreamController<Duration> _positionController =
      StreamController<Duration>.broadcast();
  final StreamController<Duration> _durationController =
      StreamController<Duration>.broadcast();
  final StreamController<bool> _playingController =
      StreamController<bool>.broadcast();
  final StreamController<bool> _completedController =
      StreamController<bool>.broadcast();
  final StreamController<double> _rateController =
      StreamController<double>.broadcast();
  final StreamController<double> _volumeController =
      StreamController<double>.broadcast();
  final StreamController<List<PlayerSubtitleOption>> _subtitleTracksController =
      StreamController<List<PlayerSubtitleOption>>.broadcast();
  final StreamController<String> _activeSubtitleController =
      StreamController<String>.broadcast();

  Duration _cachedPosition = Duration.zero;
  Duration _cachedDuration = Duration.zero;
  bool _cachedPlaying = false;
  double _cachedVolume = 100.0;
  double _cachedRate = 1.0;

  String? _currentFilePath;
  bool _isHibernated = false;
  bool _isDisposed = false;
  bool _recylingInProgress = false;
  Future<void> _lifecycleTail = Future<void>.value();

  ShaderPreset _activeShaderPreset = ShaderPreset.off;
  InterpolationMode _activeInterpolationMode = InterpolationMode.off;
  String? _activeCustomVfScript;
  HardwareDecodeMode _activeHardwareDecodeMode = HardwareDecodeMode.autoSafe;

  int? _sourceVideoWidth;
  int? _sourceVideoHeight;
  (int, int)? _appliedFboSize;

  bool _mpvDefaultsConfigured = false;
  bool _hwdecAppliedOnCurrentPlayer = false;
  bool _shaderAppliedOnCurrentPlayer = false;
  bool _interpolationAppliedOnCurrentPlayer = false;
  bool _autoSelectedForCurrentFile = false;

  /// 记录当前视频通过 `LocalSidecarScanner` 或拖放显式挂载的外挂字幕轨道（key 为规范化绝对路径）。
  final Map<String, DiscoveredSubtitleFile> _externalSubtitlesByPath = {};
  final Map<String, SubtitleTrack> _mpvTracksById = {};

  /// 记录已通过 `sub-add` 注入当前 mpv 实例的外挂字幕路径 ↔ mpv 数字轨道 ID（`sid`）双向映射，
  /// 避免反复切换或重选同一外挂字幕时重复执行 `sub-add` 导致轨道无限叠加。
  final Map<String, String> _externalPathToMpvTrackId = {};
  final Map<String, String> _mpvTrackIdToExternalPath = {};
  final List<String> _pendingExternalLoadPaths = <String>[];
  final Set<String> _seenRawMpvTrackIds = <String>{};

  /// 按规范化目录路径缓存用户的字幕开关与轨道选择偏好（切集自动延续）。
  final Map<String, SubtitleTrackPreference> _preferredSubtitleByDir = {};
  SubtitleTrackPreference? _activeDirPreference;

  List<PlayerSubtitleOption> _subtitleOptions = const [
    PlayerSubtitleOption.off,
  ];
  String _activeSubtitleId = 'auto';

  ValueListenable<VideoController?> get videoControllerListenable =>
      _videoControllerNotifier;

  VideoController? get activeVideoController => _videoControllerNotifier.value;

  bool get isHibernated => _isHibernated;

  @override
  Stream<Duration> get positionStream => _positionController.stream;

  @override
  Stream<Duration> get durationStream => _durationController.stream;

  @override
  Stream<bool> get playingStream => _playingController.stream;

  @override
  Stream<bool> get completedStream => _completedController.stream;

  @override
  Stream<double> get rateStream => _rateController.stream;

  @override
  Stream<double> get volumeStream => _volumeController.stream;

  @override
  Stream<List<PlayerSubtitleOption>> get subtitleTracksStream =>
      _subtitleTracksController.stream;

  @override
  Stream<String> get activeSubtitleIdStream => _activeSubtitleController.stream;

  @override
  Duration get currentPosition => _player?.state.position ?? _cachedPosition;

  @override
  Duration get currentDuration => _player?.state.duration ?? _cachedDuration;

  @override
  bool get isPlaying => _player?.state.playing ?? false;

  @override
  double get currentVolume => _player?.state.volume ?? _cachedVolume;

  @override
  double get currentRate => _player?.state.rate ?? _cachedRate;

  @override
  List<PlayerSubtitleOption> get currentSubtitleTracks => _subtitleOptions;

  @override
  String get activeSubtitleId => _activeSubtitleId;

  @override
  Size? get sourceVideoSize {
    final w = _sourceVideoWidth;
    final h = _sourceVideoHeight;
    if (w == null || h == null || w <= 0 || h <= 0) return null;
    return Size(w.toDouble(), h.toDouble());
  }

  @override
  Size? get currentRenderOutputSize {
    final fbo = _appliedFboSize;
    if (fbo != null && fbo.$1 > 0 && fbo.$2 > 0) {
      return Size(fbo.$1.toDouble(), fbo.$2.toDouble());
    }
    return sourceVideoSize;
  }

  @override
  ShaderPreset get activeShaderPreset => _activeShaderPreset;

  @override
  void setPreferredSubtitleForDirectory(
    String directoryPath,
    SubtitleTrackPreference? preference,
  ) {
    final normDir = p.normalize(directoryPath);
    if (preference == null) {
      _preferredSubtitleByDir.remove(normDir);
    } else {
      _preferredSubtitleByDir[normDir] = preference;
    }
  }

  @override
  SubtitleTrackPreference? preferredSubtitleForDirectory(String directoryPath) {
    return _preferredSubtitleByDir[p.normalize(directoryPath)];
  }

  void _recordCurrentDirectorySubtitlePreference(
    SubtitleTrackPreference preference,
  ) {
    final filePath = _currentFilePath;
    if (filePath == null || filePath.isEmpty) return;
    final normDir = p.normalize(p.dirname(filePath));
    _preferredSubtitleByDir[normDir] = preference;
    _activeDirPreference = preference;
  }

  @override
  Future<Uint8List?> captureNativeRawScreenshot({
    bool includeSubtitles = true,
  }) async {
    final player = _player;
    if (player == null || _isDisposed) return null;
    try {
      return await player.screenshot(
        format: 'image/png',
        includeLibassSubtitles: includeSubtitles,
      );
    } catch (_) {
      return null;
    }
  }

  /// 串行化所有涉及原生 mpv / TextureHW 生命周期变更的操作（打开、切集、休眠、唤醒、4K 重建、销毁），
  /// 确保绝不出现并发销毁/重建或同时残留两个活跃 mpv core 实例。
  Future<T> _runLifecycle<T>(Future<T> Function() action) {
    final prev = _lifecycleTail;
    final done = Completer<void>();
    _lifecycleTail = done.future;

    Future<T> run() async {
      try {
        await prev;
      } catch (_) {}
      try {
        return await action();
      } finally {
        if (!done.isCompleted) done.complete();
      }
    }

    return run();
  }

  Player _ensureActivePlayer() {
    final existing = _player;
    if (existing != null) return existing;

    final created = _playerFactory != null
        ? _playerFactory()
        : Player(
            configuration: const PlayerConfiguration(
              title: 'Bangumi Player',
              // 开启原生 libass 渲染，完整支持字幕组 ASS/SSA 特效排版、矢量绘图与内封字体
              libass: true,
              // 开发模式采集 info 级诊断日志，发行版收敛至 warn 级，避免无用日志跨 FFI 推送与写盘
              logLevel: kDebugMode ? MPVLogLevel.info : MPVLogLevel.warn,
            ),
          );
    _player = created;
    _mpvDefaultsConfigured = false;
    _hwdecAppliedOnCurrentPlayer = false;
    _shaderAppliedOnCurrentPlayer = false;
    _interpolationAppliedOnCurrentPlayer = false;
    _sourceVideoWidth = null;
    _sourceVideoHeight = null;
    _appliedFboSize = null;
    _mpvTracksById.clear();
    _externalPathToMpvTrackId.clear();
    _mpvTrackIdToExternalPath.clear();
    _pendingExternalLoadPaths.clear();
    _seenRawMpvTrackIds.clear();

    if (_createVideoOutput) {
      _videoControllerNotifier.value = VideoController(created);
    }

    _posForwardSub = created.stream.position.listen((pos) {
      _cachedPosition = pos;
      if (!_positionController.isClosed) _positionController.add(pos);
    });
    _durForwardSub = created.stream.duration.listen((dur) {
      if (dur > Duration.zero) _cachedDuration = dur;
      if (!_durationController.isClosed) _durationController.add(dur);
    });
    _playingForwardSub = created.stream.playing.listen((playing) {
      _cachedPlaying = playing;
      if (!_playingController.isClosed) _playingController.add(playing);
    });
    try {
      _completedForwardSub = created.stream.completed.listen((completed) {
        if (!_completedController.isClosed) {
          _completedController.add(completed);
        }
      });
    } catch (_) {}
    _rateForwardSub = created.stream.rate.listen((rate) {
      _cachedRate = rate;
      if (!_rateController.isClosed) _rateController.add(rate);
    });
    _volForwardSub = created.stream.volume.listen((vol) {
      _cachedVolume = vol;
      if (!_volumeController.isClosed) _volumeController.add(vol);
    });
    _tracksSub = created.stream.tracks.listen((_) => _rebuildSubtitleOptions());
    _trackSub = created.stream.track.listen((_) => _syncActiveSubtitleId());
    _videoParamsSub = created.stream.videoParams.listen(_onVideoParamsChanged);
    try {
      _logSub = created.stream.log.listen(_onMpvLogEvent);
    } catch (_) {}

    return created;
  }

  /// 彻底销毁当前 `Player` 与绑定的 `VideoController` / `CVOpenGLTextureCache`，将 GPU 显存归还操作系统。
  /// 销毁前先停止视频渲染管线并排空主线程帧回调队列，规避 macOS `TextureHW.deinit` UAF 闪退。
  Future<void> _teardownActivePlayerLocked() async {
    final oldPlayer = _player;
    _player = null;
    _videoControllerNotifier.value = null;
    _mpvDefaultsConfigured = false;
    _hwdecAppliedOnCurrentPlayer = false;
    _shaderAppliedOnCurrentPlayer = false;
    _interpolationAppliedOnCurrentPlayer = false;
    _sourceVideoWidth = null;
    _sourceVideoHeight = null;
    _appliedFboSize = null;
    _mpvTracksById.clear();
    _externalPathToMpvTrackId.clear();
    _mpvTrackIdToExternalPath.clear();
    _pendingExternalLoadPaths.clear();
    _seenRawMpvTrackIds.clear();

    _postSwitchSyncTimer?.cancel();
    _postSwitchSyncTimer = null;
    _telemetryLogTimer?.cancel();
    _telemetryLogTimer = null;
    _lastTelemetryVoDrops = null;
    _lastTelemetryAt = null;
    await _posForwardSub?.cancel();
    await _durForwardSub?.cancel();
    await _playingForwardSub?.cancel();
    await _completedForwardSub?.cancel();
    await _rateForwardSub?.cancel();
    await _volForwardSub?.cancel();
    await _tracksSub?.cancel();
    await _trackSub?.cancel();
    await _videoParamsSub?.cancel();
    await _logSub?.cancel();
    _posForwardSub = null;
    _durForwardSub = null;
    _playingForwardSub = null;
    _completedForwardSub = null;
    _rateForwardSub = null;
    _volForwardSub = null;
    _tracksSub = null;
    _trackSub = null;
    _videoParamsSub = null;
    _logSub = null;

    if (oldPlayer != null) {
      // 规避 media_kit_video macOS TextureHW.initMPV 的 UAF 竞态：
      // 先切断视频渲染并停止 mpv 输出，待已入队的主线程 updateCallback 排空后再 dispose。
      final platform = oldPlayer.platform;
      if (platform is NativePlayer) {
        try {
          await platform.setProperty('vid', 'no');
        } catch (_) {}
      }
      try {
        await oldPlayer.stop();
      } catch (_) {
        try {
          await oldPlayer.pause();
        } catch (_) {}
      }
      if (!kIsWeb &&
          Platform.isMacOS &&
          _createVideoOutput &&
          !Platform.environment.containsKey('FLUTTER_TEST')) {
        await Future<void>.delayed(const Duration(milliseconds: 120));
      }
      await oldPlayer.dispose();
      if (!kIsWeb &&
          Platform.isMacOS &&
          _createVideoOutput &&
          !Platform.environment.containsKey('FLUTTER_TEST')) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
    }
  }

  Future<void> _ensureMpvSubtitleAndMemoryDefaults(
    Player player, {
    String? fontsDirPath,
  }) async {
    final platform = player.platform;
    if (platform is! NativePlayer) return;

    if (!_mpvDefaultsConfigured) {
      _mpvDefaultsConfigured = true;
      // 本地磁盘文件禁用网络流文件缓存，避免 mpv 报错 Failed to create file cache，并将解复用包缓冲收敛至 32MiB+16MiB
      try {
        await platform.setProperty('cache', 'no');
      } catch (_) {}
      await platform.setProperty('demuxer-max-bytes', '33554432');
      await platform.setProperty('demuxer-max-back-bytes', '16777216');
      // 外挂字幕由 LocalSidecarScanner 统一精准同集匹配与去重挂载，关闭 mpv 内置 sub-auto 避免重复自动注入
      await platform.setProperty('sub-auto', 'no');
      await platform.setProperty('embeddedfonts', 'yes');
      await platform.setProperty('sub-ass-override', 'no');
      await platform.setProperty('slang', 'chs,sc,zh-CN,zh-Hans,zh,chi,cht,tc');
    }

    await platform.setProperty('sub-fonts-dir', fontsDirPath ?? '');
  }

  @override
  Future<void> open(
    String filePath, {
    Duration? startPosition,
    bool autoPlay = true,
  }) =>
      _runLifecycle(
        () => _openLocked(
          filePath,
          startPosition: startPosition,
          autoPlay: autoPlay,
        ),
      );

  Future<void> _openLocked(
    String filePath, {
    Duration? startPosition,
    bool autoPlay = true,
  }) async {
    if (_isDisposed) return;

    // 切集时复用现有 Player / VideoController / TextureHW：
    // 1. 彻底避免切集销毁 OpenGL TextureHW 时撞上 media_kit_video macOS 帧回调 UAF 闪退；
    // 2. 同画质档位下 3 槽环形缓冲原地复用，不额外叠加 4K IOSurface，切集速度更快。
    if (_player != null) {
      try {
        await _player!.pause();
      } catch (_) {}
      _postSwitchSyncTimer?.cancel();
      _postSwitchSyncTimer = null;
    }

    _currentFilePath = filePath;
    _isHibernated = false;
    _cachedPosition = startPosition ?? Duration.zero;
    _cachedDuration = Duration.zero;
    _sourceVideoWidth = null;
    _sourceVideoHeight = null;
    _externalSubtitlesByPath.clear();
    _mpvTracksById.clear();
    _externalPathToMpvTrackId.clear();
    _mpvTrackIdToExternalPath.clear();
    _pendingExternalLoadPaths.clear();
    _seenRawMpvTrackIds.clear();
    _autoSelectedForCurrentFile = false;

    final player = _ensureActivePlayer();
    final sidecars = LocalSidecarScanner.scan(filePath);
    final dirPref = _preferredSubtitleByDir[p.normalize(p.dirname(filePath))];
    _activeDirPreference = dirPref;
    await _ensureMpvSubtitleAndMemoryDefaults(
      player,
      fontsDirPath: sidecars.fontsDirPath,
    );

    // 若用户在该番剧目录显式关闭过字幕，在打开媒体前预设 sid=no，避免首帧闪现字幕后再隐藏
    final platform = player.platform;
    if (platform is NativePlayer) {
      try {
        await platform.setProperty(
          'sid',
          dirPref?.mode == SubtitlePreferenceMode.off ? 'no' : 'auto',
        );
      } catch (_) {}
    }

    // 在媒体流首帧解码前预先挂载硬解、着色器与补帧设定；复用既有实例时若配置未变则直接跳过避免重建滤镜栈
    if (!_hwdecAppliedOnCurrentPlayer &&
        _activeHardwareDecodeMode != HardwareDecodeMode.autoSafe) {
      await _applyHardwareDecodeLocked(_activeHardwareDecodeMode);
    }
    if (!_shaderAppliedOnCurrentPlayer &&
        _activeShaderPreset != ShaderPreset.off) {
      await _applyShaderToCurrentPlayerLocked(_activeShaderPreset);
    }
    if (!_interpolationAppliedOnCurrentPlayer &&
        _activeInterpolationMode != InterpolationMode.off) {
      await _applyInterpolationLocked(
        _activeInterpolationMode,
        customVfScript: _activeCustomVfScript,
      );
    }
    if ((player.state.volume - _cachedVolume).abs() > 0.01) {
      await player.setVolume(_cachedVolume);
    }
    if ((player.state.rate - _cachedRate).abs() > 0.001) {
      await player.setRate(_cachedRate);
    }

    final effectiveStart =
        (startPosition != null && startPosition > Duration.zero)
            ? startPosition
            : null;
    await player.open(
      Media(filePath, start: effectiveStart),
      play: autoPlay,
    );

    // 登记扫描到的同目录 / 子目录外挂字幕，并按该目录记忆的字幕偏好自动选择（或保持关闭）
    final normalizedSidecars = <DiscoveredSubtitleFile>[];
    for (final sub in sidecars.subtitles) {
      final norm = p.normalize(sub.filePath);
      final normalized = DiscoveredSubtitleFile(
        filePath: norm,
        fileName: sub.fileName,
        displayLabel: sub.displayLabel,
        languageCode: sub.languageCode,
        priority: sub.priority,
        exactStemMatch: sub.exactStemMatch,
      );
      _externalSubtitlesByPath[norm] = normalized;
      normalizedSidecars.add(normalized);
    }

    if (dirPref?.mode == SubtitlePreferenceMode.off) {
      _autoSelectedForCurrentFile = true;
      await player.setSubtitleTrack(SubtitleTrack.no());
    } else if (dirPref?.mode == SubtitlePreferenceMode.embedded) {
      // 用户在该目录偏好内封字幕：保留外挂候选项于菜单中，等待解复用出内封轨道表后按偏好自动选中
      _autoSelectedForCurrentFile = false;
    } else if (normalizedSidecars.isNotEmpty) {
      final chosen = _pickPreferredExternalSubtitle(
        normalizedSidecars,
        dirPref,
      );
      _autoSelectedForCurrentFile = true;
      await _activateExternalSubtitle(player, chosen.filePath);
    }

    _rebuildSubtitleOptions();
  }

  /// 从休眠态按原文件路径、原时间点与原画质/字幕设定无缝恢复原生管线。
  Future<Player?> _wakeFromHibernationIfNeeded({required bool autoPlay}) =>
      _runLifecycle(() => _wakeFromHibernationLocked(autoPlay: autoPlay));

  Future<Player?> _wakeFromHibernationLocked({required bool autoPlay}) async {
    if (_isDisposed) return null;
    if (_player != null) return _player;
    final path = _currentFilePath;
    if (path == null || path.isEmpty) return null;

    final resumePos = _cachedPosition;
    final savedExternalSubs =
        Map<String, DiscoveredSubtitleFile>.of(_externalSubtitlesByPath);
    final savedActiveSubId = _activeSubtitleId;

    _isHibernated = false;
    final player = _ensureActivePlayer();
    final sidecars = LocalSidecarScanner.scan(path);
    await _ensureMpvSubtitleAndMemoryDefaults(
      player,
      fontsDirPath: sidecars.fontsDirPath,
    );

    if (_activeHardwareDecodeMode != HardwareDecodeMode.autoSafe) {
      await _applyHardwareDecodeLocked(_activeHardwareDecodeMode);
    }
    if (_activeShaderPreset != ShaderPreset.off) {
      await _applyShaderToCurrentPlayerLocked(_activeShaderPreset);
    }
    if (_activeInterpolationMode != InterpolationMode.off) {
      await _applyInterpolationLocked(
        _activeInterpolationMode,
        customVfScript: _activeCustomVfScript,
      );
    }
    if (_cachedVolume != 100.0) {
      await player.setVolume(_cachedVolume);
    }
    if (_cachedRate != 1.0) {
      await player.setRate(_cachedRate);
    }

    await player.open(
      Media(
        path,
        start: resumePos > Duration.zero ? resumePos : null,
      ),
      play: autoPlay,
    );

    _externalSubtitlesByPath
      ..clear()
      ..addAll(savedExternalSubs);
    for (final sub in sidecars.subtitles) {
      final norm = p.normalize(sub.filePath);
      _externalSubtitlesByPath.putIfAbsent(
        norm,
        () => DiscoveredSubtitleFile(
          filePath: norm,
          fileName: sub.fileName,
          displayLabel: sub.displayLabel,
          languageCode: sub.languageCode,
          priority: sub.priority,
          exactStemMatch: sub.exactStemMatch,
        ),
      );
    }
    if (savedActiveSubId.startsWith('ext:') ||
        savedActiveSubId == PlayerSubtitleOption.off.id) {
      await selectSubtitleTrack(savedActiveSubId);
    } else if (sidecars.subtitles.isNotEmpty) {
      _autoSelectedForCurrentFile = true;
      await _activateExternalSubtitle(
        player,
        p.normalize(sidecars.subtitles.first.filePath),
      );
    }
    _rebuildSubtitleOptions();
    return player;
  }

  @override
  Future<void> hibernate() => _runLifecycle(_hibernateLocked);

  Future<void> _hibernateLocked() async {
    if (_isDisposed || _player == null) return;
    _cachedPosition = _player!.state.position;
    if (_player!.state.duration > Duration.zero) {
      _cachedDuration = _player!.state.duration;
    }
    _cachedVolume = _player!.state.volume;
    _cachedRate = _player!.state.rate;
    _cachedPlaying = false;
    _isHibernated = _currentFilePath != null;

    if (!_playingController.isClosed) {
      _playingController.add(false);
    }
    await _teardownActivePlayerLocked();
  }

  /// 激活某条外挂字幕：若已在当前 mpv 实例中加载过则直接按 `sid` 切换，绝不重复调用 `sub-add`。
  Future<void> _activateExternalSubtitle(
    Player player,
    String rawPath,
  ) async {
    final normalizedPath = p.normalize(rawPath);
    final existingMpvId = _externalPathToMpvTrackId[normalizedPath];
    if (existingMpvId != null) {
      final existingTrack = _mpvTracksById[existingMpvId];
      if (existingTrack != null) {
        await player.setSubtitleTrack(existingTrack);
        _syncActiveSubtitleId();
        return;
      }
    }

    final meta = _externalSubtitlesByPath[normalizedPath];
    final label = meta?.displayLabel ?? '外挂 · ${p.basename(normalizedPath)}';
    final lang = meta?.languageCode;

    if (!_pendingExternalLoadPaths.contains(normalizedPath)) {
      _pendingExternalLoadPaths.add(normalizedPath);
    }
    await player.setSubtitleTrack(
      SubtitleTrack.uri(
        normalizedPath,
        title: label,
        language: lang,
      ),
    );
    _reconcileExternalTrackMappings(player.state.tracks.subtitle);
    _syncActiveSubtitleId();
  }

  void _reconcileExternalTrackMappings(List<SubtitleTrack> rawTracks) {
    final currentNumericIds = <String>{};
    final unmappedTracks = <SubtitleTrack>[];

    for (final track in rawTracks) {
      if (track.id == 'auto' || track.id == 'no' || track.uri) continue;
      currentNumericIds.add(track.id);
      if (!_mpvTrackIdToExternalPath.containsKey(track.id)) {
        unmappedTracks.add(track);
      }
    }

    // 1. 优先按标题精确匹配正在等待挂载回调的外挂字幕
    for (final track in unmappedTracks) {
      if (_pendingExternalLoadPaths.isEmpty) break;
      final trackTitle = track.title?.trim();
      if (trackTitle == null || trackTitle.isEmpty) continue;
      final matchIdx = _pendingExternalLoadPaths.indexWhere((path) {
        final expected = _externalSubtitlesByPath[path]?.displayLabel ??
            '外挂 · ${p.basename(path)}';
        return expected == trackTitle;
      });
      if (matchIdx != -1) {
        final matchedPath = _pendingExternalLoadPaths.removeAt(matchIdx);
        _externalPathToMpvTrackId[matchedPath] = track.id;
        _mpvTrackIdToExternalPath[track.id] = matchedPath;
      }
    }

    // 2. 兜底按新出现的 mpv track ID 顺序绑定剩余待挂载外挂字幕（防止某些版本 libmpv 改写 title）
    for (final track in unmappedTracks) {
      if (_pendingExternalLoadPaths.isEmpty) break;
      if (_mpvTrackIdToExternalPath.containsKey(track.id)) continue;
      if (_seenRawMpvTrackIds.contains(track.id)) continue;
      final matchedPath = _pendingExternalLoadPaths.removeAt(0);
      _externalPathToMpvTrackId[matchedPath] = track.id;
      _mpvTrackIdToExternalPath[track.id] = matchedPath;
    }

    // 3. 防御性去重：若 mpv 中出现了标题与已登记外挂字幕完全一致的轨道，归并到该外挂路径避免重复展示
    for (final track in unmappedTracks) {
      if (_mpvTrackIdToExternalPath.containsKey(track.id)) continue;
      final trackTitle = track.title?.trim();
      if (trackTitle == null || trackTitle.isEmpty) continue;
      for (final entry in _externalSubtitlesByPath.entries) {
        if (entry.value.displayLabel == trackTitle ||
            entry.value.fileName == trackTitle) {
          _mpvTrackIdToExternalPath[track.id] = entry.key;
          _externalPathToMpvTrackId.putIfAbsent(entry.key, () => track.id);
          break;
        }
      }
    }

    _seenRawMpvTrackIds
      ..clear()
      ..addAll(currentNumericIds);
  }

  void _rebuildSubtitleOptions() {
    final player = _player;
    if (player == null) return;
    _mpvTracksById.clear();
    final rawTracks = player.state.tracks.subtitle;
    _reconcileExternalTrackMappings(rawTracks);

    final options = <PlayerSubtitleOption>[PlayerSubtitleOption.off];
    final seenExternalPaths = <String>{};

    for (final track in rawTracks) {
      if (track.id == 'auto' || track.id == 'no') continue;
      _mpvTracksById[track.id] = track;

      if (track.uri) {
        final norm = p.normalize(track.id);
        if (!seenExternalPaths.add(norm)) continue;
        final meta = _externalSubtitlesByPath[norm];
        options.add(
          PlayerSubtitleOption(
            id: 'ext:$norm',
            label: meta?.displayLabel ??
                track.title ??
                '外挂 · ${p.basename(norm)}',
            language: meta?.languageCode ?? track.language,
            isExternal: true,
            externalPath: norm,
          ),
        );
        continue;
      }

      // 若该 mpv 轨道来自已挂载的外挂字幕，统一由下方 canonical `ext:<path>` 项呈现，不重复生成 `mpv:<id>`
      if (_mpvTrackIdToExternalPath.containsKey(track.id)) {
        continue;
      }

      final parts = <String>[
        if (track.title != null && track.title!.trim().isNotEmpty)
          track.title!.trim()
        else
          '内封字幕 #${track.id}',
        if (track.language != null &&
            track.language!.trim().isNotEmpty &&
            track.language != 'null')
          '[${track.language}]',
      ];
      options.add(
        PlayerSubtitleOption(
          id: 'mpv:${track.id}',
          label: parts.join(' '),
          language: track.language,
        ),
      );
    }

    // 统一追加已扫描或拖入的全部外挂字幕（严格按规范化路径去重，每条外挂字幕只出现一次）
    for (final entry in _externalSubtitlesByPath.entries) {
      if (!seenExternalPaths.add(entry.key)) continue;
      options.add(
        PlayerSubtitleOption(
          id: 'ext:${entry.key}',
          label: entry.value.displayLabel,
          language: entry.value.languageCode,
          isExternal: true,
          externalPath: entry.key,
        ),
      );
    }

    _subtitleOptions = List<PlayerSubtitleOption>.unmodifiable(options);
    if (!_subtitleTracksController.isClosed) {
      _subtitleTracksController.add(_subtitleOptions);
    }

    // 首次解复用出内封字幕轨道时，按目录偏好（或默认简中优先）选中对应内封轨道
    final embeddedTracks = [
      for (final t in rawTracks)
        if (t.id != 'auto' &&
            t.id != 'no' &&
            !t.uri &&
            !_mpvTrackIdToExternalPath.containsKey(t.id))
          t,
    ];
    if (!_autoSelectedForCurrentFile &&
        embeddedTracks.isNotEmpty &&
        (_externalSubtitlesByPath.isEmpty ||
            _activeDirPreference?.mode == SubtitlePreferenceMode.embedded)) {
      _autoSelectedForCurrentFile = true;
      final preferredEmbedded = _pickPreferredEmbeddedTrack(
        embeddedTracks,
        _activeDirPreference,
      );
      if (preferredEmbedded != null &&
          player.state.track.subtitle.id != preferredEmbedded.id) {
        unawaited(player.setSubtitleTrack(preferredEmbedded));
      }
    }

    _syncActiveSubtitleId();
  }

  DiscoveredSubtitleFile _pickPreferredExternalSubtitle(
    List<DiscoveredSubtitleFile> candidates,
    SubtitleTrackPreference? pref,
  ) {
    if (pref != null && pref.mode == SubtitlePreferenceMode.external) {
      final prefLang = pref.language?.trim();
      if (prefLang != null && prefLang.isNotEmpty && prefLang != 'und') {
        for (final c in candidates) {
          if (c.languageCode == prefLang) return c;
        }
      }
      final idx = pref.trackIndex;
      if (idx != null && idx >= 0 && idx < candidates.length) {
        return candidates[idx];
      }
    }
    return candidates.first;
  }

  SubtitleTrack? _pickPreferredEmbeddedTrack(
    List<SubtitleTrack> embeddedTracks,
    SubtitleTrackPreference? pref,
  ) {
    if (pref != null && pref.mode == SubtitlePreferenceMode.embedded) {
      final wantedTitle = pref.title?.trim().toLowerCase();
      if (wantedTitle != null && wantedTitle.isNotEmpty) {
        for (final t in embeddedTracks) {
          final tt = t.title?.trim().toLowerCase();
          if (tt != null && tt == wantedTitle) return t;
        }
      }
      final wantedLang = pref.language?.trim().toLowerCase();
      if (wantedLang != null &&
          wantedLang.isNotEmpty &&
          wantedLang != 'null' &&
          wantedLang != 'und') {
        for (final t in embeddedTracks) {
          final tl = t.language?.trim().toLowerCase();
          if (tl != null && tl == wantedLang) return t;
        }
      }
      final idx = pref.trackIndex;
      if (idx != null && idx >= 0 && idx < embeddedTracks.length) {
        return embeddedTracks[idx];
      }
    }
    return _pickBestEmbeddedChineseTrack(embeddedTracks);
  }

  SubtitleTrack? _pickBestEmbeddedChineseTrack(List<SubtitleTrack> tracks) {
    SubtitleTrack? best;
    var bestScore = -1;
    for (final t in tracks) {
      if (t.id == 'auto' || t.id == 'no') continue;
      final probe = '${t.title ?? ''} ${t.language ?? ''}'.toLowerCase();
      var score = 0;
      if (RegExp(r'chs|sc|hans|zh-cn|简体|简中|简日').hasMatch(probe)) {
        score = 100;
      } else if (RegExp(r'zh|chi|zho|中文|中字').hasMatch(probe)) {
        score = 80;
      } else if (RegExp(r'cht|tc|hant|zh-tw|zh-hk|繁体|繁中|繁日').hasMatch(probe)) {
        score = 60;
      } else if (best == null) {
        score = 10;
      }
      if (score > bestScore) {
        bestScore = score;
        best = t;
      }
    }
    return best;
  }

  void _syncActiveSubtitleId() {
    final player = _player;
    if (player == null) return;
    final active = player.state.track.subtitle;
    final String resolvedId;
    if (active.id == 'no') {
      resolvedId = PlayerSubtitleOption.off.id;
    } else if (active.uri) {
      resolvedId = 'ext:${p.normalize(active.id)}';
    } else if (_mpvTrackIdToExternalPath.containsKey(active.id)) {
      resolvedId = 'ext:${_mpvTrackIdToExternalPath[active.id]}';
    } else if (_mpvTracksById.containsKey(active.id)) {
      resolvedId = 'mpv:${active.id}';
    } else {
      resolvedId = active.id;
    }

    if (_activeSubtitleId != resolvedId) {
      _activeSubtitleId = resolvedId;
      if (!_activeSubtitleController.isClosed) {
        _activeSubtitleController.add(resolvedId);
      }
    }
  }

  @override
  Future<void> selectSubtitleTrack(String trackId) async {
    final player =
        _player ?? await _wakeFromHibernationIfNeeded(autoPlay: false);
    if (player == null) {
      _activeSubtitleId = trackId;
      return;
    }
    if (trackId == PlayerSubtitleOption.off.id || trackId == 'no') {
      _autoSelectedForCurrentFile = true;
      _recordCurrentDirectorySubtitlePreference(
        const SubtitleTrackPreference.off(),
      );
      await player.setSubtitleTrack(SubtitleTrack.no());
      _syncActiveSubtitleId();
      return;
    }

    if (trackId.startsWith('ext:')) {
      final path = p.normalize(trackId.substring(4));
      final extKeys = _externalSubtitlesByPath.keys.toList(growable: false);
      final extIdx = extKeys.indexOf(path);
      final meta = _externalSubtitlesByPath[path];
      _autoSelectedForCurrentFile = true;
      _recordCurrentDirectorySubtitlePreference(
        SubtitleTrackPreference(
          mode: SubtitlePreferenceMode.external,
          language: meta?.languageCode,
          title: meta?.displayLabel,
          trackIndex: extIdx >= 0 ? extIdx : 0,
        ),
      );
      await _activateExternalSubtitle(player, path);
      _rebuildSubtitleOptions();
      return;
    }

    if (trackId.startsWith('mpv:')) {
      final rawId = trackId.substring(4);
      final mpvTrack = _mpvTracksById[rawId];
      if (mpvTrack != null) {
        final embeddedIds = _mpvTracksById.keys
            .where((id) => !_mpvTrackIdToExternalPath.containsKey(id))
            .toList(growable: false);
        final embIdx = embeddedIds.indexOf(rawId);
        _autoSelectedForCurrentFile = true;
        _recordCurrentDirectorySubtitlePreference(
          SubtitleTrackPreference(
            mode: SubtitlePreferenceMode.embedded,
            language: mpvTrack.language,
            title: mpvTrack.title,
            trackIndex: embIdx >= 0 ? embIdx : null,
          ),
        );
        await player.setSubtitleTrack(mpvTrack);
        _syncActiveSubtitleId();
      }
      return;
    }
  }

  @override
  Future<PlayerSubtitleOption?> loadExternalSubtitleFile(
    String subtitlePath,
  ) async {
    final normalizedPath = p.normalize(subtitlePath);
    final file = File(normalizedPath);
    if (!await file.exists()) return null;
    final ext = p.extension(normalizedPath).toLowerCase();
    final fileName = p.basename(normalizedPath);
    final langMeta = LocalSidecarScanner.classifySubtitleLanguage(
      fileName: fileName,
      extension: ext,
    );
    final discovered = _externalSubtitlesByPath.putIfAbsent(
      normalizedPath,
      () => DiscoveredSubtitleFile(
        filePath: normalizedPath,
        fileName: fileName,
        displayLabel: langMeta.label,
        languageCode: langMeta.code,
        priority: langMeta.priority,
        exactStemMatch: true,
      ),
    );
    _autoSelectedForCurrentFile = true;
    final extKeys = _externalSubtitlesByPath.keys.toList(growable: false);
    final extIdx = extKeys.indexOf(normalizedPath);
    _recordCurrentDirectorySubtitlePreference(
      SubtitleTrackPreference(
        mode: SubtitlePreferenceMode.external,
        language: discovered.languageCode,
        title: discovered.displayLabel,
        trackIndex: extIdx >= 0 ? extIdx : 0,
      ),
    );

    final player =
        _player ?? await _wakeFromHibernationIfNeeded(autoPlay: false);
    if (player != null) {
      await _activateExternalSubtitle(player, normalizedPath);
      _rebuildSubtitleOptions();
    } else {
      _activeSubtitleId = 'ext:$normalizedPath';
    }
    return PlayerSubtitleOption(
      id: 'ext:$normalizedPath',
      label: discovered.displayLabel,
      language: discovered.languageCode,
      isExternal: true,
      externalPath: normalizedPath,
    );
  }

  @override
  Future<void> play() async {
    final player =
        _player ?? await _wakeFromHibernationIfNeeded(autoPlay: true);
    if (player != null && !player.state.playing) {
      await player.play();
    }
  }

  @override
  Future<void> pause() async {
    final player = _player;
    if (player != null) {
      await player.pause();
    }
  }

  @override
  Future<void> playOrPause() async {
    if (_player == null) {
      await _wakeFromHibernationIfNeeded(autoPlay: true);
      return;
    }
    await _player!.playOrPause();
  }

  @override
  Future<void> seek(Duration position) async {
    final clamped = position.isNegative ? Duration.zero : position;
    _cachedPosition = clamped;
    if (_player == null) {
      if (!_positionController.isClosed) _positionController.add(clamped);
      return;
    }
    await _player!.seek(clamped);
  }

  @override
  Future<void> setVolume(double volume) async {
    final clamped = volume.clamp(0.0, 100.0);
    _cachedVolume = clamped;
    if (_player == null) {
      if (!_volumeController.isClosed) _volumeController.add(clamped);
      return;
    }
    await _player!.setVolume(clamped);
  }

  @override
  Future<void> setRate(double rate) async {
    final clamped = rate.clamp(0.25, 5.0);
    _cachedRate = clamped;
    if (_player == null) {
      if (!_rateController.isClosed) _rateController.add(clamped);
      return;
    }
    await _player!.setRate(clamped);
  }

  void _onVideoParamsChanged(VideoParams params) {
    final dw = params.dw ?? params.w;
    final dh = params.dh ?? params.h;
    if (dw == null || dh == null || dw <= 0 || dh <= 0) return;

    final rotated = params.rotate == 90 || params.rotate == 270;
    final nextW = rotated ? dh : dw;
    final nextH = rotated ? dw : dh;
    if (_sourceVideoWidth == nextW && _sourceVideoHeight == nextH) return;
    _sourceVideoWidth = nextW;
    _sourceVideoHeight = nextH;
    unawaited(_syncUpscaleFboSize());
  }

  bool _vapourSynthFilterUnsupported = false;

  bool get _isHighFrameRateActive =>
      _activeInterpolationMode != InterpolationMode.off &&
      !_vapourSynthFilterUnsupported;

  Future<void> _syncUpscaleFboSize() async {
    final vc = _videoControllerNotifier.value;
    if (vc == null) return;
    final target = ShaderPresetManager.computeTargetFboSize(
      preset: _activeShaderPreset,
      sourceWidth: _sourceVideoWidth,
      sourceHeight: _sourceVideoHeight,
      highFrameRateActive: _isHighFrameRateActive,
    );
    if (_appliedFboSize == target) return;
    _appliedFboSize = target;
    try {
      await vc.setSize(
        width: target?.$1,
        height: target?.$2,
      );
    } catch (_) {
      // 离屏纹理尚未初始化或已销毁时安全忽略。
    }
  }

  /// 读取当前物理屏幕刷新率（如 60Hz / ProMotion 120Hz / 144Hz）。
  static double resolveDisplayRefreshRate() {
    try {
      final views = WidgetsBinding.instance.platformDispatcher.views;
      var maxFps = 0.0;
      for (final view in views) {
        final rate = view.display.refreshRate;
        if (rate.isFinite && rate > maxFps) {
          maxFps = rate;
        }
      }
      if (maxFps >= 48.0 && maxFps <= 360.0) {
        return maxFps;
      }
    } catch (_) {}
    return 60.0;
  }

  static double computeEffectiveInterpolationFps(double rawDisplayHz) {
    if (!rawDisplayHz.isFinite || rawDisplayHz < 48.0) {
      return 60.0;
    }
    if (rawDisplayHz <= 75.0) {
      return rawDisplayHz;
    }
    final divisor = (rawDisplayHz / 60.0).round().clamp(2, 8);
    final harmonic = rawDisplayHz / divisor;
    if (harmonic >= 58.0 && harmonic <= 75.0) {
      return harmonic;
    }
    return 60.0;
  }

  Future<void> _applyShaderToCurrentPlayerLocked(ShaderPreset preset) async {
    _shaderAppliedOnCurrentPlayer = true;
    final platform = _player?.platform;
    if (platform is! NativePlayer) return;
    final highFps = _isHighFrameRateActive;
    final shaderPaths = await ShaderPresetManager.resolveShaderPaths(
      preset,
      highFrameRateActive: highFps,
    );
    await platform.setProperty('glsl-shaders', shaderPaths);
    await _syncUpscaleFboSize();
    AppLogger.i(
      'mpv.shader',
      () =>
          'preset=${preset.name} highFpsOpt=$highFps fbo=${_appliedFboSize != null ? '${_appliedFboSize!.$1}x${_appliedFboSize!.$2}' : 'native'}',
    );
    _syncPeriodicTelemetryTimer();
  }

  @override
  Future<void> applyShaderPreset(ShaderPreset preset) => _runLifecycle(() async {
        final prevPreset = _activeShaderPreset;
        _activeShaderPreset = preset;

        final player = _player;
        if (player == null) return;
        if (_shaderAppliedOnCurrentPlayer && prevPreset == preset) return;

        // 当已经渲染过画面且 2x 4K FBO 倍率发生切换（如 4K 超分 ⇄ 关闭/1x 复原）时，
        // 在 macOS 上先安全静默销毁旧实例再重建，立即释放 CVOpenGLTextureCache 滞留的 3 张 3840×2160 IOSurface (~100MB+)。
        final fboScaleChanged =
            prevPreset.requires2xFbo != preset.requires2xFbo;
        final hasRenderedVideo =
            _sourceVideoWidth != null && _currentFilePath != null;

        if (Platform.isMacOS &&
            fboScaleChanged &&
            hasRenderedVideo &&
            !_recylingInProgress) {
          _recylingInProgress = true;
          try {
            final wasPlaying = player.state.playing || _cachedPlaying;
            await _hibernateLocked();
            await _wakeFromHibernationLocked(autoPlay: wasPlaying);
            return;
          } finally {
            _recylingInProgress = false;
          }
        }

        await _applyShaderToCurrentPlayerLocked(preset);
      });

  String _effectiveHwdecValue() {
    if (!_isHighFrameRateActive) {
      return _activeHardwareDecodeMode.mpvValue;
    }
    // 开启 VapourSynth 滤镜补帧时，需将不透明 GPU 表面（如 videotoolbox[p010] / d3d11va）自动切为 auto-copy，
    // 保留显卡硬件解码加速的同时将平面帧拷入内存供光流/RIFE 滤镜读取；关闭补帧后自动恢复零拷贝 auto-safe。
    return _activeHardwareDecodeMode == HardwareDecodeMode.software
        ? HardwareDecodeMode.software.mpvValue
        : HardwareDecodeMode.autoCopy.mpvValue;
  }

  @override
  Future<void> applyInterpolation(
    InterpolationMode mode, {
    String? customVfScript,
  }) =>
      _runLifecycle(
        () => _applyInterpolationLocked(mode, customVfScript: customVfScript),
      );

  Future<void> _applyInterpolationLocked(
    InterpolationMode mode, {
    String? customVfScript,
  }) async {
    final prevMode = _activeInterpolationMode;
    final prevCustomScript = _activeCustomVfScript;
    final wasHighFps = _isHighFrameRateActive;
    _activeInterpolationMode = mode;
    _activeCustomVfScript = customVfScript;

    final platform = _player?.platform;
    if (platform is! NativePlayer) {
      return;
    }
    if (_interpolationAppliedOnCurrentPlayer &&
        prevMode == mode &&
        prevCustomScript == customVfScript) {
      return;
    }
    _interpolationAppliedOnCurrentPlayer = true;

    Future<void> trySet(String key, String value) async {
      try {
        await platform.setProperty(key, value);
      } catch (_) {}
    }

    AppLogger.i(
      'mpv.interp',
      () =>
          'mode=${mode.name} shader=${_activeShaderPreset.name} playing=${_player?.state.playing} pos=${currentPosition.inMilliseconds}ms',
    );

    // 路线 1 跨平台统一原则：全程锁定硬件音频主时钟 (video-sync=audio)，禁用易失步的 vo_libmpv display-* 模式，
    // 所有 24->60fps 真运动造帧统一在 vf=vapoursynth 滤镜层生成真实 60fps PTS 帧（在 libass 字幕渲染之前执行，字幕零果冻伪影）。
    await trySet('interpolation', 'no');
    await trySet('video-latency-hacks', 'no');
    await trySet('mc', '2.0');
    await trySet('video-sync', 'audio');

    VapourSynthEnvironment? env;
    if (mode != InterpolationMode.off) {
      env = await VapourSynthManager.detectEnvironment();
      _vapourSynthFilterUnsupported = !env.libmpvSupportsVapourSynth;
      if (_vapourSynthFilterUnsupported) {
        AppLogger.w(
          'mpv.interp',
          () =>
              'skip vf=vapoursynth because embedded libmpv lacks VapourSynth support',
        );
        await trySet('vf', '');
        await trySet('hwdec', _activeHardwareDecodeMode.mpvValue);
        await trySet('framedrop', 'vo');
        if (wasHighFps != _isHighFrameRateActive &&
            _activeShaderPreset != ShaderPreset.off) {
          await _applyShaderToCurrentPlayerLocked(_activeShaderPreset);
        }
        _syncPeriodicTelemetryTimer();
        return;
      }
      // 在加载 vf=vapoursynth 之前动态注入 VSSCRIPT_PATH，避免受制于不同 macOS 的 Python 版本路径
      VapourSynthManager.applyMacVsScriptEnv(env.vsScriptLibraryPath);
    } else {
      _vapourSynthFilterUnsupported = false;
    }

    final isHighFps = _isHighFrameRateActive;

    switch (mode) {
      case InterpolationMode.off:
        await trySet('vf', '');
        await trySet('hwdec', _effectiveHwdecValue());
        await trySet('framedrop', 'vo');
      case InterpolationMode.mvtoolsOpticalFlow:
        await trySet('hwdec', _effectiveHwdecValue());
        await trySet('framedrop', 'decoder+vo');
        final scriptPath = await VapourSynthManager.materializeBuiltInScript(
          useRifeAi: false,
          environment: env,
        );
        await trySet(
          'vf',
          VapourSynthManager.formatMpvVapourSynthFilter(
            scriptPath,
            bufferedFrames: 8,
            concurrentFrames: 8,
          ),
        );
      case InterpolationMode.rifeVulkanAi:
        await trySet('hwdec', _effectiveHwdecValue());
        await trySet('framedrop', 'decoder+vo');
        final scriptPath = await VapourSynthManager.materializeBuiltInScript(
          useRifeAi: true,
          environment: env,
        );
        await trySet(
          'vf',
          VapourSynthManager.formatMpvVapourSynthFilter(
            scriptPath,
            bufferedFrames: 3,
            concurrentFrames: 2,
          ),
        );
      case InterpolationMode.vapourSynthRife:
        final script = customVfScript?.trim() ?? '';
        if (script.isNotEmpty && File(script).existsSync()) {
          await trySet('hwdec', _effectiveHwdecValue());
          await trySet('framedrop', 'decoder+vo');
          await trySet(
            'vf',
            VapourSynthManager.formatMpvVapourSynthFilter(script),
          );
        } else {
          await trySet('vf', '');
          await trySet('hwdec', _activeHardwareDecodeMode.mpvValue);
          await trySet('framedrop', 'vo');
        }
    }

    // 60fps 补帧状态变化时，同步切换 Anime4K 高帧协同着色器栈与 FBO 目标尺寸
    if (wasHighFps != isHighFps && _activeShaderPreset != ShaderPreset.off) {
      await _applyShaderToCurrentPlayerLocked(_activeShaderPreset);
    }

    _syncPeriodicTelemetryTimer();
    _schedulePostSwitchAvSyncGuard(mode);
  }

  void _onMpvLogEvent(PlayerLog log) {
    final text = log.text.trim();
    if (text.isEmpty) return;
    final level = log.level.toLowerCase();
    final tag = 'mpv.${log.prefix}';
    if (level == 'fatal' || level == 'error') {
      AppLogger.e(tag, () => text);
    } else if (level == 'warn') {
      AppLogger.w(tag, () => text);
    } else {
      AppLogger.d(tag, () => '[$level] $text');
    }
    if (text.contains("vapoursynth doesn't exist") &&
        !_vapourSynthFilterUnsupported) {
      _vapourSynthFilterUnsupported = true;
      final platform = _player?.platform;
      if (platform is NativePlayer) {
        unawaited(
          platform.setProperty('hwdec', _activeHardwareDecodeMode.mpvValue),
        );
        if (_activeShaderPreset != ShaderPreset.off) {
          unawaited(
            _runLifecycle(
              () => _applyShaderToCurrentPlayerLocked(_activeShaderPreset),
            ),
          );
        }
      }
    }
  }

  void _syncPeriodicTelemetryTimer() {
    // 5 秒周期遥测仅用于开发期性能排障，发行版编译期直接裁剪、不启动后台定时器也不写盘
    if (!kDebugMode ||
        kIsWeb ||
        Platform.environment.containsKey('FLUTTER_TEST')) {
      return;
    }
    final needTelemetry = _player != null &&
        (_activeShaderPreset != ShaderPreset.off ||
            _activeInterpolationMode != InterpolationMode.off);
    if (!needTelemetry) {
      _telemetryLogTimer?.cancel();
      _telemetryLogTimer = null;
      _lastTelemetryVoDrops = null;
      _lastTelemetryAt = null;
      return;
    }
    if (_telemetryLogTimer != null) return;
    _lastTelemetryVoDrops = null;
    _lastTelemetryAt = null;
    _telemetryLogTimer = Timer.periodic(
      const Duration(seconds: 5),
      (_) async {
        if (_isDisposed) return;
        final player = _player;
        if (player == null || !player.state.playing) return;
        final stats = await readDiagnosticStats();
        if (stats == null) return;
        final now = DateTime.now();
        var dropRate = 0.0;
        final prevDrops = _lastTelemetryVoDrops;
        final prevAt = _lastTelemetryAt;
        if (prevDrops != null &&
            prevAt != null &&
            stats.voDropCount >= prevDrops) {
          final dtSec = now.difference(prevAt).inMilliseconds / 1000.0;
          if (dtSec > 0.2) {
            dropRate = (stats.voDropCount - prevDrops) / dtSec;
          }
        }
        _lastTelemetryVoDrops = stats.voDropCount;
        _lastTelemetryAt = now;
        final fboText = (stats.outputWidth != null && stats.outputHeight != null)
            ? '${stats.outputWidth}x${stats.outputHeight}'
            : 'unknown';
        AppLogger.d(
          'mpv.telemetry',
          () =>
              'shader=${_activeShaderPreset.name}${_isHighFrameRateActive ? '(60fps)' : ''} '
              'interp=${_activeInterpolationMode.name} fbo=$fboText '
              'srcFps=${stats.containerFps?.toStringAsFixed(2)} '
              'vfFps=${stats.estimatedVfFps?.toStringAsFixed(2)} '
              'avsync=${stats.avSyncMs}ms '
              'voDrop=${stats.voDropCount} (+${dropRate.toStringAsFixed(1)}/s) '
              'decDrop=${stats.decoderDropCount} voDelayed=${stats.voDelayedCount}',
        );
      },
    );
  }

  void _schedulePostSwitchAvSyncGuard(InterpolationMode mode) {
    _postSwitchSyncTimer?.cancel();
    if (kIsWeb || Platform.environment.containsKey('FLUTTER_TEST')) return;
    _postSwitchSyncTimer = Timer(const Duration(milliseconds: 220), () async {
      if (_isDisposed) return;
      final stats = await readDiagnosticStats();
      if (stats == null) return;
      AppLogger.d(
        'mpv.sync',
        () =>
            'mode=${mode.name} shader=${_activeShaderPreset.name} sync=${stats.videoSync} '
            'fbo=${stats.outputWidth ?? 0}x${stats.outputHeight ?? 0} '
            'srcFps=${stats.containerFps?.toStringAsFixed(2)} '
            'vfFps=${stats.estimatedVfFps?.toStringAsFixed(2)} '
            'avsync=${stats.avSyncMs}ms voDrop=${stats.voDropCount} '
            'decDrop=${stats.decoderDropCount} voDelayed=${stats.voDelayedCount}',
      );
      final player = _player;
      final avSec = stats.avSyncSeconds;
      // 若实时切换同步时钟中途产生了 > 45ms 的瞬态音画偏移，立即在当前时间点执行微对齐重锁
      if (player != null &&
          player.state.playing &&
          avSec != null &&
          avSec.abs() > 0.045) {
        final anchor = player.state.position;
        AppLogger.w(
          'mpv.sync',
          () =>
              'avsync=${stats.avSyncMs}ms exceeded 45ms -> micro-resync at ${anchor.inMilliseconds}ms',
        );
        try {
          await player.seek(anchor);
        } catch (_) {}
      }
    });
  }

  /// 读取当前 `libmpv` 底层同步时钟、帧率、FBO 分辨率与毫秒级音画差，供画质面板与诊断日志实时展示。
  Future<PlayerDiagnosticStats?> readDiagnosticStats() async {
    final platform = _player?.platform;
    if (platform is! NativePlayer) return null;

    Future<String?> prop(String name) async {
      try {
        final v = (await platform.getProperty(name)).trim();
        return v.isEmpty ? null : v;
      } catch (_) {
        return null;
      }
    }

    final videoSync = await prop('video-sync') ?? 'audio';
    final interpRaw = await prop('interpolation');
    final tscale = await prop('tscale') ?? 'oversample';
    final containerFps = double.tryParse(await prop('container-fps') ?? '');
    final vfFps = double.tryParse(await prop('estimated-vf-fps') ?? '');
    final dispFps = double.tryParse(
      (await prop('display-fps-override')) ??
          (await prop('estimated-display-fps')) ??
          '',
    );
    final avSync = double.tryParse(await prop('avsync') ?? '');
    final voDrops = int.tryParse(await prop('frame-drop-count') ?? '') ?? 0;
    final decoderDrops =
        int.tryParse(await prop('decoder-frame-drop-count') ?? '') ?? 0;
    final voDelayed =
        int.tryParse(await prop('vo-delayed-frame-count') ?? '') ?? 0;
    final osdW = int.tryParse(await prop('osd-width') ?? '');
    final osdH = int.tryParse(await prop('osd-height') ?? '');

    return PlayerDiagnosticStats(
      videoSync: videoSync,
      interpolation: interpRaw == 'yes' || interpRaw == 'true',
      tscale: tscale,
      containerFps: containerFps,
      estimatedVfFps: vfFps,
      displayFps: dispFps,
      avSyncSeconds: avSync,
      voDropCount: voDrops,
      decoderDropCount: decoderDrops,
      voDelayedCount: voDelayed,
      outputWidth: osdW ?? _appliedFboSize?.$1 ?? _sourceVideoWidth,
      outputHeight: osdH ?? _appliedFboSize?.$2 ?? _sourceVideoHeight,
      logFilePath: AppLogger.currentLogFilePath,
    );
  }

  @override
  Future<void> applyHardwareDecode(HardwareDecodeMode mode) =>
      _runLifecycle(() => _applyHardwareDecodeLocked(mode));

  Future<void> _applyHardwareDecodeLocked(HardwareDecodeMode mode) async {
    final prevMode = _activeHardwareDecodeMode;
    _activeHardwareDecodeMode = mode;
    final platform = _player?.platform;
    if (platform is! NativePlayer) {
      return;
    }
    if (_hwdecAppliedOnCurrentPlayer && prevMode == mode) {
      return;
    }
    _hwdecAppliedOnCurrentPlayer = true;
    await platform.setProperty('hwdec', _effectiveHwdecValue());
  }

  @override
  Future<void> dispose() async {
    _isDisposed = true;
    await _runLifecycle(_teardownActivePlayerLocked);
    _videoControllerNotifier.dispose();
    await _positionController.close();
    await _durationController.close();
    await _playingController.close();
    await _completedController.close();
    await _rateController.close();
    await _volumeController.close();
    await _subtitleTracksController.close();
    await _activeSubtitleController.close();
  }
}
