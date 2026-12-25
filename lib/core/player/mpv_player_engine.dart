import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'local_sidecar_scanner.dart';
import 'player_engine.dart';
import 'shader_preset.dart';
import 'vapoursynth_manager.dart';

/// `media_kit` (`libmpv`) implementation of [PlayerEngine].
///
/// 显存与统一内存治理策略（针对 macOS `CVOpenGLTextureCache` 历史 `IOSurface` 滞留问题）：
/// 1. **按需懒加载**：未打开视频文件前不创建原生 `mpv_handle` 与 OpenGL `TextureHW`，空闲态显存 0 占用；
/// 2. **切集与超分倍率变更自动重建实例**：由于 `media_kit_video` 在 macOS 上仅在 `Player.dispose()` 时
///    调用 `CVOpenGLTextureCacheFlush` 释放旧尺寸 `IOSurface`，在切换视频或开关 `2x` 4K 超分时主动回收旧实例，
///    防止 `3840×2160` 帧缓冲无限叠加泄漏；
/// 3. **离开播放页自动休眠（`hibernate`）**：退出播放页时记录续播时间轴与偏好并彻底释放 `libmpv` 与 GPU 帧缓冲，
///    用户再次点击播放时自动在原进度无缝唤醒；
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
  File? _resolvedLogFile;
  Future<void> _logWriteChain = Future<void>.value();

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

  ShaderPreset _activeShaderPreset = ShaderPreset.off;
  InterpolationMode _activeInterpolationMode = InterpolationMode.off;
  String? _activeCustomVfScript;
  HardwareDecodeMode _activeHardwareDecodeMode = HardwareDecodeMode.autoSafe;

  int? _sourceVideoWidth;
  int? _sourceVideoHeight;
  (int, int)? _appliedFboSize;

  bool _mpvDefaultsConfigured = false;
  bool _autoSelectedForCurrentFile = false;

  /// 记录当前视频通过 `LocalSidecarScanner` 或拖放显式挂载的外挂字幕轨道。
  final Map<String, DiscoveredSubtitleFile> _externalSubtitlesByPath = {};
  final Map<String, SubtitleTrack> _mpvTracksById = {};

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
              // 开启 info 级日志流，用于采集 vo/libmpv、cplayer、音画同步与丢帧诊断信息
              logLevel: MPVLogLevel.info,
            ),
          );
    _player = created;
    _mpvDefaultsConfigured = false;
    _sourceVideoWidth = null;
    _sourceVideoHeight = null;
    _appliedFboSize = null;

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
  Future<void> _teardownActivePlayer() async {
    final oldPlayer = _player;
    _player = null;
    _videoControllerNotifier.value = null;
    _mpvDefaultsConfigured = false;
    _sourceVideoWidth = null;
    _sourceVideoHeight = null;
    _appliedFboSize = null;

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
      await oldPlayer.dispose();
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
      // 对齐 mpv / IINA / Nipaplay 字幕组最佳实践：开启模糊匹配、常用子目录搜索及内封字体加载
      await platform.setProperty('sub-auto', 'fuzzy');
      await platform.setProperty(
        'sub-file-paths',
        'sub:subs:subtitles:Sub:Subs:Subtitles:ass:ASS:srt:SRT:字幕:外挂字幕',
      );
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
  }) async {
    if (_isDisposed) return;

    // 若此前已挂载过旧视频实例，先销毁旧实例以触发 macOS CVOpenGLTextureCacheFlush 清空历史 4K IOSurface
    if (_player != null) {
      await _teardownActivePlayer();
    }

    _currentFilePath = filePath;
    _isHibernated = false;
    _cachedPosition = startPosition ?? Duration.zero;
    _cachedDuration = Duration.zero;
    _externalSubtitlesByPath.clear();
    _mpvTracksById.clear();
    _autoSelectedForCurrentFile = false;

    final player = _ensureActivePlayer();
    final sidecars = LocalSidecarScanner.scan(filePath);
    await _ensureMpvSubtitleAndMemoryDefaults(
      player,
      fontsDirPath: sidecars.fontsDirPath,
    );

    // 在媒体流首帧解码前预先挂载硬解、着色器与补帧设定，避免先分配 1080p 纹理再扩容 4K 造成双份缓冲
    if (_activeHardwareDecodeMode != HardwareDecodeMode.autoSafe) {
      await applyHardwareDecode(_activeHardwareDecodeMode);
    }
    if (_activeShaderPreset != ShaderPreset.off) {
      await _applyShaderToCurrentPlayer(_activeShaderPreset);
    }
    if (_activeInterpolationMode != InterpolationMode.off) {
      await applyInterpolation(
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

    final effectiveStart =
        (startPosition != null && startPosition > Duration.zero)
            ? startPosition
            : null;
    await player.open(
      Media(filePath, start: effectiveStart),
      play: autoPlay,
    );

    // 自动挂载扫描到的同目录 / Subs 子目录外挂字幕，并优先激活最高优中文字幕（简中优先）
    if (sidecars.subtitles.isNotEmpty) {
      for (final sub in sidecars.subtitles) {
        _externalSubtitlesByPath[sub.filePath] = sub;
      }
      final preferred = sidecars.subtitles.first;
      _autoSelectedForCurrentFile = true;
      await player.setSubtitleTrack(
        SubtitleTrack.uri(
          preferred.filePath,
          title: preferred.displayLabel,
          language: preferred.languageCode,
        ),
      );
    }

    _rebuildSubtitleOptions();
  }

  /// 从休眠态按原文件路径、原时间点与原画质/字幕设定无缝恢复原生管线。
  Future<Player?> _wakeFromHibernationIfNeeded({required bool autoPlay}) async {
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
      await applyHardwareDecode(_activeHardwareDecodeMode);
    }
    if (_activeShaderPreset != ShaderPreset.off) {
      await _applyShaderToCurrentPlayer(_activeShaderPreset);
    }
    if (_activeInterpolationMode != InterpolationMode.off) {
      await applyInterpolation(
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
    if (savedActiveSubId.startsWith('ext:') ||
        savedActiveSubId == PlayerSubtitleOption.off.id) {
      await selectSubtitleTrack(savedActiveSubId);
    } else if (sidecars.subtitles.isNotEmpty) {
      for (final sub in sidecars.subtitles) {
        _externalSubtitlesByPath.putIfAbsent(sub.filePath, () => sub);
      }
      final preferred = sidecars.subtitles.first;
      _autoSelectedForCurrentFile = true;
      await player.setSubtitleTrack(
        SubtitleTrack.uri(
          preferred.filePath,
          title: preferred.displayLabel,
          language: preferred.languageCode,
        ),
      );
    }
    _rebuildSubtitleOptions();
    return player;
  }

  @override
  Future<void> hibernate() async {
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
    await _teardownActivePlayer();
  }

  void _rebuildSubtitleOptions() {
    final player = _player;
    if (player == null) return;
    _mpvTracksById.clear();
    final options = <PlayerSubtitleOption>[PlayerSubtitleOption.off];
    final seenExternalPaths = <String>{};

    final rawTracks = player.state.tracks.subtitle;
    for (final track in rawTracks) {
      if (track.id == 'auto' || track.id == 'no') continue;
      _mpvTracksById[track.id] = track;

      if (track.uri) {
        seenExternalPaths.add(track.id);
        final meta = _externalSubtitlesByPath[track.id];
        options.add(
          PlayerSubtitleOption(
            id: 'ext:${track.id}',
            label: meta?.displayLabel ??
                track.title ??
                '外挂 · ${p.basename(track.id)}',
            language: meta?.languageCode ?? track.language,
            isExternal: true,
            externalPath: track.id,
          ),
        );
      } else {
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
    }

    // 把已扫描到但尚未作为当前 URI 选中的其余外挂字幕也放入候选菜单，方便用户一键切换繁中/日文等其它外挂轨
    for (final entry in _externalSubtitlesByPath.entries) {
      if (seenExternalPaths.contains(entry.key)) continue;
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

    // 若无外挂字幕、但视频内封了多条字幕轨，首次解复用出轨道表时自动优先选中简中/中文字幕
    if (!_autoSelectedForCurrentFile &&
        _externalSubtitlesByPath.isEmpty &&
        _mpvTracksById.isNotEmpty) {
      _autoSelectedForCurrentFile = true;
      final bestEmbedded = _pickBestEmbeddedChineseTrack(rawTracks);
      if (bestEmbedded != null &&
          player.state.track.subtitle.id != bestEmbedded.id) {
        unawaited(player.setSubtitleTrack(bestEmbedded));
      }
    }

    _syncActiveSubtitleId();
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
      resolvedId = 'ext:${active.id}';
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
      await player.setSubtitleTrack(SubtitleTrack.no());
      _syncActiveSubtitleId();
      return;
    }

    if (trackId.startsWith('ext:')) {
      final path = trackId.substring(4);
      final meta = _externalSubtitlesByPath[path];
      await player.setSubtitleTrack(
        SubtitleTrack.uri(
          path,
          title: meta?.displayLabel ?? p.basename(path),
          language: meta?.languageCode,
        ),
      );
      _rebuildSubtitleOptions();
      return;
    }

    if (trackId.startsWith('mpv:')) {
      final rawId = trackId.substring(4);
      final mpvTrack = _mpvTracksById[rawId];
      if (mpvTrack != null) {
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
    final file = File(subtitlePath);
    if (!await file.exists()) return null;
    final ext = p.extension(subtitlePath).toLowerCase();
    final fileName = p.basename(subtitlePath);
    final langMeta = LocalSidecarScanner.classifySubtitleLanguage(
      fileName: fileName,
      extension: ext,
    );
    final discovered = DiscoveredSubtitleFile(
      filePath: subtitlePath,
      fileName: fileName,
      displayLabel: langMeta.label,
      languageCode: langMeta.code,
      priority: langMeta.priority,
      exactStemMatch: true,
    );
    _externalSubtitlesByPath[subtitlePath] = discovered;
    _autoSelectedForCurrentFile = true;

    final player =
        _player ?? await _wakeFromHibernationIfNeeded(autoPlay: false);
    if (player != null) {
      await player.setSubtitleTrack(
        SubtitleTrack.uri(
          subtitlePath,
          title: discovered.displayLabel,
          language: discovered.languageCode,
        ),
      );
      _rebuildSubtitleOptions();
    } else {
      _activeSubtitleId = 'ext:$subtitlePath';
    }
    return PlayerSubtitleOption(
      id: 'ext:$subtitlePath',
      label: discovered.displayLabel,
      language: discovered.languageCode,
      isExternal: true,
      externalPath: subtitlePath,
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
    final clamped = rate.clamp(0.25, 4.0);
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

  Future<void> _applyShaderToCurrentPlayer(ShaderPreset preset) async {
    final platform = _player?.platform;
    if (platform is! NativePlayer) return;
    final highFps = _isHighFrameRateActive;
    final shaderPaths = await ShaderPresetManager.resolveShaderPaths(
      preset,
      highFrameRateActive: highFps,
    );
    await platform.setProperty('glsl-shaders', shaderPaths);
    await _syncUpscaleFboSize();
    _appendDiagnosticLog(
      'SWITCH_SHADER',
      'preset=${preset.name} highFpsOpt=$highFps fbo=${_appliedFboSize != null ? '${_appliedFboSize!.$1}x${_appliedFboSize!.$2}' : 'native'}',
    );
    _syncPeriodicTelemetryTimer();
  }

  @override
  Future<void> applyShaderPreset(ShaderPreset preset) async {
    final prevPreset = _activeShaderPreset;
    _activeShaderPreset = preset;

    final player = _player;
    if (player == null) return;
    if (prevPreset == preset && _appliedFboSize != null) return;

    // 当已经渲染过画面且 2x 4K FBO 倍率发生切换（如 4K 超分 ⇄ 关闭/1x 复原）时，
    // 在 macOS 上主动重建播放与纹理会话，立即释放 CVOpenGLTextureCache 滞留的 3 张 3840×2160 IOSurface (~100MB+)。
    final fboScaleChanged = prevPreset.requires2xFbo != preset.requires2xFbo;
    final hasRenderedVideo =
        _sourceVideoWidth != null && _currentFilePath != null;

    if (Platform.isMacOS &&
        fboScaleChanged &&
        hasRenderedVideo &&
        !_recylingInProgress) {
      _recylingInProgress = true;
      try {
        final wasPlaying = player.state.playing || _cachedPlaying;
        await hibernate();
        await _wakeFromHibernationIfNeeded(autoPlay: wasPlaying);
        return;
      } finally {
        _recylingInProgress = false;
      }
    }

    await _applyShaderToCurrentPlayer(preset);
  }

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
  }) async {
    final wasHighFps = _isHighFrameRateActive;
    _activeInterpolationMode = mode;
    _activeCustomVfScript = customVfScript;

    final platform = _player?.platform;
    if (platform is! NativePlayer) {
      return;
    }

    Future<void> trySet(String key, String value) async {
      try {
        await platform.setProperty(key, value);
      } catch (_) {}
    }

    _appendDiagnosticLog(
      'SWITCH_INTERPOLATION',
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
        _appendDiagnosticLog(
          'SWITCH_INTERPOLATION',
          'skip vf=vapoursynth because embedded libmpv lacks VapourSynth support',
        );
        await trySet('vf', '');
        await trySet('hwdec', _activeHardwareDecodeMode.mpvValue);
        await trySet('framedrop', 'vo');
        if (wasHighFps != _isHighFrameRateActive &&
            _activeShaderPreset != ShaderPreset.off) {
          await _applyShaderToCurrentPlayer(_activeShaderPreset);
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
      await _applyShaderToCurrentPlayer(_activeShaderPreset);
    }

    _syncPeriodicTelemetryTimer();
    _schedulePostSwitchAvSyncGuard(mode);
  }

  void _onMpvLogEvent(PlayerLog log) {
    final text = log.text.trim();
    if (text.isEmpty) return;
    _appendDiagnosticLog('mpv/${log.level}:${log.prefix}', text);
    if (text.contains("vapoursynth doesn't exist") &&
        !_vapourSynthFilterUnsupported) {
      _vapourSynthFilterUnsupported = true;
      final platform = _player?.platform;
      if (platform is NativePlayer) {
        unawaited(platform.setProperty('hwdec', _activeHardwareDecodeMode.mpvValue));
        if (_activeShaderPreset != ShaderPreset.off) {
          unawaited(_applyShaderToCurrentPlayer(_activeShaderPreset));
        }
      }
    }
  }

  void _appendDiagnosticLog(String tag, String message) {
    if (kIsWeb || Platform.environment.containsKey('FLUTTER_TEST')) return;
    final ts = DateTime.now().toIso8601String();
    final line = '[$ts] [$tag] $message\n';
    if (kDebugMode &&
        (tag.startsWith('SWITCH_') ||
            tag.startsWith('SYNC_') ||
            tag.startsWith('TELEMETRY') ||
            message.contains('swap') ||
            message.contains('drop') ||
            message.contains('underrun'))) {
      debugPrint(line.trimRight());
    }
    _logWriteChain = _logWriteChain.then((_) async {
      try {
        var file = _resolvedLogFile;
        if (file == null) {
          final supportDir = await getApplicationSupportDirectory();
          final logDir = Directory(p.join(supportDir.path, 'logs'));
          if (!logDir.existsSync()) {
            await logDir.create(recursive: true);
          }
          file = File(p.join(logDir.path, 'mpv_playback.log'));
          if (file.existsSync() && file.lengthSync() > 512 * 1024) {
            await file.writeAsString('', flush: true);
          }
          _resolvedLogFile = file;
        }
        await file.writeAsString(line, mode: FileMode.append);
      } catch (_) {}
    });
  }

  void _syncPeriodicTelemetryTimer() {
    if (kIsWeb || Platform.environment.containsKey('FLUTTER_TEST')) return;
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
        _appendDiagnosticLog(
          'TELEMETRY',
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
      _appendDiagnosticLog(
        'SYNC_PROBE',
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
        _appendDiagnosticLog(
          'SYNC_CORRECT',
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
      logFilePath: _resolvedLogFile?.path,
    );
  }

  @override
  Future<void> applyHardwareDecode(HardwareDecodeMode mode) async {
    _activeHardwareDecodeMode = mode;
    final platform = _player?.platform;
    if (platform is! NativePlayer) {
      return;
    }
    await platform.setProperty('hwdec', _effectiveHwdecValue());
  }

  @override
  Future<void> dispose() async {
    _isDisposed = true;
    await _teardownActivePlayer();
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
