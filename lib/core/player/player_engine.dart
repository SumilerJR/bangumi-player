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

abstract class PlayerEngine {
  Stream<Duration> get positionStream;
  Stream<Duration> get durationStream;
  Stream<bool> get playingStream;
  Stream<double> get rateStream;
  Stream<double> get volumeStream;

  Duration get currentPosition;
  Duration get currentDuration;
  bool get isPlaying;
  double get currentVolume;
  double get currentRate;

  Future<void> open(String filePath, {Duration? startPosition});
  Future<void> playOrPause();
  Future<void> seek(Duration position);
  Future<void> setVolume(double volume);
  Future<void> setRate(double rate);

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
