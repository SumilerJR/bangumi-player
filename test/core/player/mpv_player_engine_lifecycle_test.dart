import 'dart:async';
import 'dart:io';

import 'package:bangumi_player/core/player/mpv_player_engine.dart';
import 'package:bangumi_player/core/player/player_engine.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';

class _FakePlayerStream extends Fake implements PlayerStream {
  final positionCtrl = StreamController<Duration>.broadcast();
  final durationCtrl = StreamController<Duration>.broadcast();
  final playingCtrl = StreamController<bool>.broadcast();
  final rateCtrl = StreamController<double>.broadcast();
  final volumeCtrl = StreamController<double>.broadcast();
  final tracksCtrl = StreamController<Tracks>.broadcast();
  final trackCtrl = StreamController<Track>.broadcast();
  final videoParamsCtrl = StreamController<VideoParams>.broadcast();

  @override
  Stream<Duration> get position => positionCtrl.stream;
  @override
  Stream<Duration> get duration => durationCtrl.stream;
  @override
  Stream<bool> get playing => playingCtrl.stream;
  @override
  Stream<double> get rate => rateCtrl.stream;
  @override
  Stream<double> get volume => volumeCtrl.stream;
  @override
  Stream<Tracks> get tracks => tracksCtrl.stream;
  @override
  Stream<Track> get track => trackCtrl.stream;
  @override
  Stream<VideoParams> get videoParams => videoParamsCtrl.stream;

  Future<void> closeAll() async {
    await positionCtrl.close();
    await durationCtrl.close();
    await playingCtrl.close();
    await rateCtrl.close();
    await volumeCtrl.close();
    await tracksCtrl.close();
    await trackCtrl.close();
    await videoParamsCtrl.close();
  }
}

class _FakePlayer extends Fake implements Player {
  final _FakePlayerStream fakeStream = _FakePlayerStream();
  PlayerState _state = const PlayerState();
  bool disposed = false;
  Media? lastOpenedMedia;
  bool? lastAutoPlay;

  @override
  PlayerStream get stream => fakeStream;

  @override
  PlayerState get state => _state;

  @override
  PlatformPlayer? get platform => null;

  @override
  Future<void> open(Playable playable, {bool play = true}) async {
    final media = playable as Media;
    lastOpenedMedia = media;
    lastAutoPlay = play;
    _state = _state.copyWith(
      playing: play,
      position: media.start ?? Duration.zero,
      duration: const Duration(minutes: 24),
    );
    fakeStream.playingCtrl.add(play);
    fakeStream.durationCtrl.add(_state.duration);
    fakeStream.positionCtrl.add(_state.position);
  }

  @override
  Future<void> play() async {
    _state = _state.copyWith(playing: true);
    fakeStream.playingCtrl.add(true);
  }

  @override
  Future<void> pause() async {
    _state = _state.copyWith(playing: false);
    fakeStream.playingCtrl.add(false);
  }

  @override
  Future<void> playOrPause() async {
    if (_state.playing) {
      await pause();
    } else {
      await play();
    }
  }

  @override
  Future<void> seek(Duration duration) async {
    _state = _state.copyWith(position: duration);
    fakeStream.positionCtrl.add(duration);
  }

  @override
  Future<void> setVolume(double volume) async {
    _state = _state.copyWith(volume: volume);
    fakeStream.volumeCtrl.add(volume);
  }

  @override
  Future<void> setRate(double rate) async {
    _state = _state.copyWith(rate: rate);
    fakeStream.rateCtrl.add(rate);
  }

  @override
  Future<void> setSubtitleTrack(SubtitleTrack track) async {}

  @override
  Future<void> dispose() async {
    disposed = true;
    await fakeStream.closeAll();
  }
}

void main() {
  test('MpvPlayerEngine 按需懒加载、切集销毁旧实例、离开休眠释放显存并在重播时按原时间点无缝唤醒',
      () async {
    final created = <_FakePlayer>[];
    final engine = MpvPlayerEngine(
      playerFactory: () {
        final p = _FakePlayer();
        created.add(p);
        return p;
      },
      createVideoOutput: false,
    );
    addTearDown(engine.dispose);

    // 1. 构造后空闲态零实例创建
    expect(created, isEmpty);
    expect(engine.isHibernated, isFalse);

    // 2. 打开第 1 集：创建第 1 个 Player 实例
    await engine.open('/anime/ep01.mkv', autoPlay: true);
    expect(created, hasLength(1));
    expect(created[0].disposed, isFalse);
    await engine.seek(const Duration(minutes: 8, seconds: 24));
    await engine.setVolume(75);
    await engine.setRate(1.25);

    // 3. 切换到第 2 集：必须先 dispose 第 1 个实例（触发纹理缓存释放），再创建第 2 个实例
    await engine.open('/anime/ep02.mkv', autoPlay: false);
    expect(created, hasLength(2));
    expect(created[0].disposed, isTrue);
    expect(created[1].disposed, isFalse);
    await engine.seek(const Duration(minutes: 5, seconds: 10));

    // 4. 离开播放页执行 hibernate()：销毁第 2 个实例释放 GPU 显存，同时保留续播位置与音量倍速
    await engine.hibernate();
    expect(created[1].disposed, isTrue);
    expect(engine.isHibernated, isTrue);
    expect(engine.isPlaying, isFalse);
    expect(engine.currentPosition, const Duration(minutes: 5, seconds: 10));
    expect(engine.currentVolume, 75);
    expect(engine.currentRate, 1.25);

    // 5. 返回播放页点击播放：自动创建第 3 个实例并定位至 05:10 无缝续播
    await engine.play();
    expect(created, hasLength(3));
    expect(engine.isHibernated, isFalse);
    expect(engine.isPlaying, isTrue);
    expect(created[2].lastOpenedMedia?.uri, '/anime/ep02.mkv');
    expect(
      created[2].lastOpenedMedia?.start,
      const Duration(minutes: 5, seconds: 10),
    );
    expect(created[2].state.volume, 75);
    expect(created[2].state.rate, 1.25);
  });

  if (Platform.isMacOS) {
    test('macOS 上在已渲染画面后开关 2x 4K 超分会自动重建实例以清空 4K IOSurface 缓存',
        () async {
      final created = <_FakePlayer>[];
      final engine = MpvPlayerEngine(
        playerFactory: () {
          final p = _FakePlayer();
          created.add(p);
          return p;
        },
        createVideoOutput: false,
      );
      addTearDown(engine.dispose);

      await engine.applyShaderPreset(ShaderPreset.anime4kFast);
      await engine.open('/anime/ep01.mkv', autoPlay: true);
      expect(created, hasLength(1));

      // 模拟首帧 1920x1080 视频参数到达
      created[0].fakeStream.videoParamsCtrl.add(
        const VideoParams(w: 1920, h: 1080, dw: 1920, dh: 1080),
      );
      await Future<void>.delayed(Duration.zero);
      await engine.seek(const Duration(minutes: 3));

      // 从 2x 4K 超分关闭回原画 1x：主动销毁旧实例并重建以释放滞留的 3840x2160 纹理池
      await engine.applyShaderPreset(ShaderPreset.off);
      expect(created, hasLength(2));
      expect(created[0].disposed, isTrue);
      expect(created[1].disposed, isFalse);
      expect(
        created[1].lastOpenedMedia?.start,
        const Duration(minutes: 3),
      );
    });
  }
}
