import 'dart:io';

import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import 'player_engine.dart';
import 'shader_preset.dart';

/// `media_kit` (`libmpv`) implementation of [PlayerEngine].
class MpvPlayerEngine implements PlayerEngine {
  MpvPlayerEngine()
      : _player = Player(
          configuration: const PlayerConfiguration(
            title: 'Bangumi Player',
          ),
        ) {
    _videoController = VideoController(_player);
  }

  final Player _player;
  late final VideoController _videoController;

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
  Future<void> open(String filePath, {Duration? startPosition}) async {
    await _player.open(Media(filePath), play: true);
    if (startPosition != null && startPosition > Duration.zero) {
      await _player.seek(startPosition);
    }
  }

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
  Future<void> dispose() => _player.dispose();
}
