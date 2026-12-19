import 'dart:async';
import 'dart:io';

import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:path/path.dart' as p;

import 'local_sidecar_scanner.dart';
import 'player_engine.dart';
import 'shader_preset.dart';

/// `media_kit` (`libmpv`) implementation of [PlayerEngine].
class MpvPlayerEngine implements PlayerEngine {
  MpvPlayerEngine()
      : _player = Player(
          configuration: const PlayerConfiguration(
            title: 'Bangumi Player',
            // 开启原生 libass 渲染，完整支持字幕组 ASS/SSA 特效排版、矢量绘图与内封字体
            libass: true,
          ),
        ) {
    _videoController = VideoController(_player);
    _tracksSub = _player.stream.tracks.listen((_) => _rebuildSubtitleOptions());
    _trackSub = _player.stream.track.listen((_) => _syncActiveSubtitleId());
  }

  final Player _player;
  late final VideoController _videoController;
  StreamSubscription<Tracks>? _tracksSub;
  StreamSubscription<Track>? _trackSub;

  bool _mpvDefaultsConfigured = false;
  bool _autoSelectedForCurrentFile = false;

  /// 记录当前视频通过 `LocalSidecarScanner` 或拖放显式挂载的外挂字幕轨道。
  final Map<String, DiscoveredSubtitleFile> _externalSubtitlesByPath = {};
  final Map<String, SubtitleTrack> _mpvTracksById = {};

  final StreamController<List<PlayerSubtitleOption>> _subtitleTracksController =
      StreamController<List<PlayerSubtitleOption>>.broadcast();
  final StreamController<String> _activeSubtitleController =
      StreamController<String>.broadcast();

  List<PlayerSubtitleOption> _subtitleOptions = const [
    PlayerSubtitleOption.off,
  ];
  String _activeSubtitleId = 'auto';

  VideoController get videoController => _videoController;

  @override
  Stream<Duration> get positionStream => _player.stream.position;

  @override
  Stream<Duration> get durationStream => _player.stream.duration;

  @override
  Stream<bool> get playingStream => _player.stream.playing;

  @override
  Stream<double> get rateStream => _player.stream.rate;

  @override
  Stream<double> get volumeStream => _player.stream.volume;

  @override
  Stream<List<PlayerSubtitleOption>> get subtitleTracksStream =>
      _subtitleTracksController.stream;

  @override
  Stream<String> get activeSubtitleIdStream => _activeSubtitleController.stream;

  @override
  Duration get currentPosition => _player.state.position;

  @override
  Duration get currentDuration => _player.state.duration;

  @override
  bool get isPlaying => _player.state.playing;

  @override
  double get currentVolume => _player.state.volume;

  @override
  double get currentRate => _player.state.rate;

  @override
  List<PlayerSubtitleOption> get currentSubtitleTracks => _subtitleOptions;

  @override
  String get activeSubtitleId => _activeSubtitleId;

  Future<void> _ensureMpvSubtitleDefaults({String? fontsDirPath}) async {
    final platform = _player.platform;
    if (platform is! NativePlayer) return;

    if (!_mpvDefaultsConfigured) {
      _mpvDefaultsConfigured = true;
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
    _externalSubtitlesByPath.clear();
    _mpvTracksById.clear();
    _autoSelectedForCurrentFile = false;

    final sidecars = LocalSidecarScanner.scan(filePath);
    await _ensureMpvSubtitleDefaults(fontsDirPath: sidecars.fontsDirPath);

    final effectiveStart =
        (startPosition != null && startPosition > Duration.zero)
            ? startPosition
            : null;
    await _player.open(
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
      await _player.setSubtitleTrack(
        SubtitleTrack.uri(
          preferred.filePath,
          title: preferred.displayLabel,
          language: preferred.languageCode,
        ),
      );
    }

    _rebuildSubtitleOptions();
  }

  void _rebuildSubtitleOptions() {
    _mpvTracksById.clear();
    final options = <PlayerSubtitleOption>[PlayerSubtitleOption.off];
    final seenExternalPaths = <String>{};

    final rawTracks = _player.state.tracks.subtitle;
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
          _player.state.track.subtitle.id != bestEmbedded.id) {
        unawaited(_player.setSubtitleTrack(bestEmbedded));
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
    final active = _player.state.track.subtitle;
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
    if (trackId == PlayerSubtitleOption.off.id || trackId == 'no') {
      await _player.setSubtitleTrack(SubtitleTrack.no());
      _syncActiveSubtitleId();
      return;
    }

    if (trackId.startsWith('ext:')) {
      final path = trackId.substring(4);
      final meta = _externalSubtitlesByPath[path];
      await _player.setSubtitleTrack(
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
        await _player.setSubtitleTrack(mpvTrack);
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
    await _player.setSubtitleTrack(
      SubtitleTrack.uri(
        subtitlePath,
        title: discovered.displayLabel,
        language: discovered.languageCode,
      ),
    );
    _rebuildSubtitleOptions();
    return PlayerSubtitleOption(
      id: 'ext:$subtitlePath',
      label: discovered.displayLabel,
      language: discovered.languageCode,
      isExternal: true,
      externalPath: subtitlePath,
    );
  }

  @override
  Future<void> play() => _player.play();

  @override
  Future<void> pause() => _player.pause();

  @override
  Future<void> playOrPause() => _player.playOrPause();

  @override
  Future<void> seek(Duration position) {
    final clamped = position.isNegative ? Duration.zero : position;
    return _player.seek(clamped);
  }

  @override
  Future<void> setVolume(double volume) {
    return _player.setVolume(volume.clamp(0.0, 100.0));
  }

  @override
  Future<void> setRate(double rate) {
    return _player.setRate(rate.clamp(0.25, 4.0));
  }

  @override
  Future<void> applyShaderPreset(ShaderPreset preset) async {
    final platform = _player.platform;
    if (platform is! NativePlayer) {
      return;
    }
    final shaderPaths = await ShaderPresetManager.resolveShaderPaths(preset);
    await platform.setProperty('glsl-shaders', shaderPaths);
  }

  @override
  Future<void> applyInterpolation(
    InterpolationMode mode, {
    String? customVfScript,
  }) async {
    final platform = _player.platform;
    if (platform is! NativePlayer) {
      return;
    }

    switch (mode) {
      case InterpolationMode.off:
        await platform.setProperty('video-sync', 'audio');
        await platform.setProperty('interpolation', 'no');
        await platform.setProperty('vf', '');
      case InterpolationMode.mpvSmooth:
        await platform.setProperty('vf', '');
        await platform.setProperty('video-sync', 'display-resample');
        await platform.setProperty('interpolation', 'yes');
        await platform.setProperty('tscale', 'oversample');
      case InterpolationMode.vapourSynthRife:
        if (Platform.isWindows &&
            customVfScript != null &&
            customVfScript.trim().isNotEmpty) {
          await platform.setProperty('interpolation', 'no');
          await platform.setProperty(
            'vf',
            'vapoursynth=$customVfScript:buffered-frames=4:concurrent-frames=4',
          );
        }
    }
  }

  @override
  Future<void> dispose() async {
    await _tracksSub?.cancel();
    await _trackSub?.cancel();
    await _subtitleTracksController.close();
    await _activeSubtitleController.close();
    await _player.dispose();
  }
}
