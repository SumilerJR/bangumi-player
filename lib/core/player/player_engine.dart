enum ShaderPreset {
  off,
  anime4kFast,
  anime4kQuality,
}

enum InterpolationMode {
  off,
  mpvSmooth,
  vapourSynthRife,
}

class PlayerSubtitleOption {
  const PlayerSubtitleOption({
    required this.id,
    required this.label,
    this.language,
    this.isExternal = false,
    this.externalPath,
    this.isOff = false,
  });

  static const PlayerSubtitleOption off = PlayerSubtitleOption(
    id: 'no',
    label: '关闭字幕',
    isOff: true,
  );

  final String id;
  final String label;
  final String? language;
  final bool isExternal;
  final String? externalPath;
  final bool isOff;
}

abstract class PlayerEngine {
  Stream<Duration> get positionStream;
  Stream<Duration> get durationStream;
  Stream<bool> get playingStream;
  Stream<double> get rateStream;
  Stream<double> get volumeStream;
  Stream<List<PlayerSubtitleOption>> get subtitleTracksStream;
  Stream<String> get activeSubtitleIdStream;

  Duration get currentPosition;
  Duration get currentDuration;
  bool get isPlaying;
  double get currentVolume;
  double get currentRate;
  List<PlayerSubtitleOption> get currentSubtitleTracks;
  String get activeSubtitleId;

  Future<void> open(
    String filePath, {
    Duration? startPosition,
    bool autoPlay = true,
  });
  Future<void> play();
  Future<void> pause();
  Future<void> playOrPause();
  Future<void> seek(Duration position);
  Future<void> setVolume(double volume);
  Future<void> setRate(double rate);

  /// 选择内封或已挂载的外挂字幕轨道（传 `'no'` 可关闭字幕）。
  Future<void> selectSubtitleTrack(String trackId);

  /// 手动拖入或追加挂载外部 `.ass / .ssa / .srt / .vtt` 字幕文件并立即激活。
  Future<PlayerSubtitleOption?> loadExternalSubtitleFile(String subtitlePath);

  /// Extracts bundled `assets/shaders/*.glsl` into application support storage
  /// and dynamically updates mpv's `glsl-shaders` property.
  Future<void> applyShaderPreset(ShaderPreset preset);

  /// Switches smooth playback / frame interpolation mode.
  Future<void> applyInterpolation(
    InterpolationMode mode, {
    String? customVfScript,
  });

  Future<void> dispose();
}
