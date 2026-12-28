import 'dart:async';
import 'dart:io';

import 'package:bangumi_player/core/player/mpv_player_engine.dart';
import 'package:bangumi_player/core/player/player_engine.dart';
import 'package:bangumi_player/features/settings/data/settings_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:path/path.dart' as p;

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
  final List<String> lifecycleEvents = <String>[];
  Media? lastOpenedMedia;
  bool? lastAutoPlay;
  int subAddCount = 0;
  int _nextMpvSubId = 1;
  Duration openDelay = Duration.zero;

  @override
  PlayerStream get stream => fakeStream;

  @override
  PlayerState get state => _state;

  @override
  PlatformPlayer? get platform => null;

  @override
  Future<void> open(Playable playable, {bool play = true}) async {
    final media = playable as Media;
    lifecycleEvents.add('open:${media.uri}');
    if (openDelay > Duration.zero) {
      await Future<void>.delayed(openDelay);
    }
    lastOpenedMedia = media;
    lastAutoPlay = play;
    // 模拟真实 libmpv loadfile replace 行为：切集清空旧文件的轨道表与选中轨道
    _nextMpvSubId = 1;
    _state = _state.copyWith(
      playing: play,
      position: media.start ?? Duration.zero,
      duration: const Duration(minutes: 24),
      tracks: const Tracks(),
      track: const Track(),
    );
    fakeStream.tracksCtrl.add(_state.tracks);
    fakeStream.trackCtrl.add(_state.track);
    fakeStream.playingCtrl.add(play);
    fakeStream.durationCtrl.add(_state.duration);
    fakeStream.positionCtrl.add(_state.position);
  }

  @override
  Future<void> stop() async {
    lifecycleEvents.add('stop');
    _state = _state.copyWith(playing: false);
    fakeStream.playingCtrl.add(false);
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
  Future<void> setSubtitleTrack(SubtitleTrack track) async {
    if (track.uri) {
      // 模拟真实 media_kit + libmpv 行为：每次 SubtitleTrack.uri 都执行 sub-add 追加新数字 sid 轨道
      subAddCount += 1;
      final assigned = SubtitleTrack(
        '${_nextMpvSubId++}',
        track.title,
        track.language,
      );
      final updatedList = <SubtitleTrack>[
        ..._state.tracks.subtitle,
        assigned,
      ];
      _state = _state.copyWith(
        tracks: Tracks(
          video: _state.tracks.video,
          audio: _state.tracks.audio,
          subtitle: updatedList,
        ),
        track: _state.track.copyWith(subtitle: track),
      );
      fakeStream.tracksCtrl.add(_state.tracks);
      fakeStream.trackCtrl.add(_state.track);
      // 模拟随后 libmpv 将当前 sid 回传为数字轨道 ID
      _state = _state.copyWith(
        track: _state.track.copyWith(subtitle: assigned),
      );
      fakeStream.trackCtrl.add(_state.track);
    } else {
      _state = _state.copyWith(
        track: _state.track.copyWith(subtitle: track),
      );
      fakeStream.trackCtrl.add(_state.track);
    }
  }

  @override
  Future<void> dispose() async {
    lifecycleEvents.add('dispose');
    disposed = true;
    await fakeStream.closeAll();
  }
}

void main() {
  test('MpvPlayerEngine 按需懒加载、切集复用原生实例、离开休眠先静默停播再销毁并在重播时无缝唤醒',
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

    // 3. 切换到第 2 集：复用同一 Player/TextureHW（避免触发 macOS TextureHW.deinit UAF 闪退）
    await engine.open('/anime/ep02.mkv', autoPlay: false);
    expect(created, hasLength(1));
    expect(created[0].disposed, isFalse);
    expect(created[0].lastOpenedMedia?.uri, '/anime/ep02.mkv');
    await engine.seek(const Duration(minutes: 5, seconds: 10));

    // 4. 离开播放页执行 hibernate()：必须先 stop 静默管线，再 dispose 销毁实例释放 GPU 显存
    await engine.hibernate();
    expect(created[0].disposed, isTrue);
    final stopIdx = created[0].lifecycleEvents.lastIndexOf('stop');
    final disposeIdx = created[0].lifecycleEvents.lastIndexOf('dispose');
    expect(stopIdx, greaterThanOrEqualTo(0));
    expect(disposeIdx, greaterThan(stopIdx));
    expect(engine.isHibernated, isTrue);
    expect(engine.isPlaying, isFalse);
    expect(engine.currentPosition, const Duration(minutes: 5, seconds: 10));
    expect(engine.currentVolume, 75);
    expect(engine.currentRate, 1.25);

    // 5. 返回播放页点击播放：自动创建第 2 个实例并定位至 05:10 无缝续播
    await engine.play();
    expect(created, hasLength(2));
    expect(engine.isHibernated, isFalse);
    expect(engine.isPlaying, isTrue);
    expect(created[1].lastOpenedMedia?.uri, '/anime/ep02.mkv');
    expect(
      created[1].lastOpenedMedia?.start,
      const Duration(minutes: 5, seconds: 10),
    );
    expect(created[1].state.volume, 75);
    expect(created[1].state.rate, 1.25);
  });

  test('并发快速切集严格串行化，绝不生成多个并发 Player 实例且最终停留在最后一集', () async {
    final created = <_FakePlayer>[];
    final engine = MpvPlayerEngine(
      playerFactory: () {
        final p = _FakePlayer()..openDelay = const Duration(milliseconds: 15);
        created.add(p);
        return p;
      },
      createVideoOutput: false,
    );
    addTearDown(engine.dispose);

    await Future.wait([
      engine.open('/anime/ep01.mkv', autoPlay: true),
      engine.open('/anime/ep02.mkv', autoPlay: true),
      engine.open('/anime/ep03.mkv', autoPlay: true),
    ]);

    expect(created, hasLength(1));
    expect(created.single.disposed, isFalse);
    expect(created.single.lastOpenedMedia?.uri, '/anime/ep03.mkv');
    expect(
      created.single.lifecycleEvents,
      equals([
        'open:/anime/ep01.mkv',
        'open:/anime/ep02.mkv',
        'open:/anime/ep03.mkv',
      ]),
    );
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

      // 从 2x 4K 超分关闭回原画 1x：先 stop 静默管线，再销毁旧实例并重建以释放滞留的 3840x2160 纹理池
      await engine.applyShaderPreset(ShaderPreset.off);
      expect(created, hasLength(2));
      expect(created[0].disposed, isTrue);
      expect(
        created[0].lifecycleEvents.lastIndexOf('stop'),
        lessThan(created[0].lifecycleEvents.lastIndexOf('dispose')),
      );
      expect(created[1].disposed, isFalse);
      expect(
        created[1].lastOpenedMedia?.start,
        const Duration(minutes: 3),
      );
    });
  }

  test('反复切换或重复拖入同一外挂字幕时绝不重复调用 sub-add，轨道列表严格去重不叠加', () async {
    final tempDir = await Directory.systemTemp.createTemp('mpv_sub_dedup_');
    addTearDown(() => tempDir.deleteSync(recursive: true));

    final showDir = Directory(p.join(tempDir.path, 'FX战士久留美 [1080p]'))
      ..createSync();
    final subDir = Directory(p.join(showDir.path, '字幕'))..createSync();
    final video = File(
      p.join(
        showDir.path,
        '[Studio GreenTea] FX Senshi Kurumi-chan [01v2][WebRip][1080p].mp4',
      ),
    )..writeAsBytesSync([0, 1, 2]);
    final assFile = File(
      p.join(
        subDir.path,
        '[Studio GreenTea] FX Senshi Kurumi-chan [01v2][WebRip][1080p ASSx2].ass',
      ),
    )..writeAsStringSync('[Script Info]');

    final created = <_FakePlayer>[];
    final engine = MpvPlayerEngine(
      playerFactory: () {
        final player = _FakePlayer();
        created.add(player);
        return player;
      },
      createVideoOutput: false,
    );
    addTearDown(engine.dispose);

    await engine.open(video.path, autoPlay: true);
    await Future<void>.delayed(Duration.zero);

    final extId = 'ext:${p.normalize(assFile.path)}';
    expect(created.single.subAddCount, 1);
    expect(engine.currentSubtitleTracks.length, 2);
    expect(engine.currentSubtitleTracks.last.id, extId);
    expect(engine.activeSubtitleId, extId);

    // 反复「关闭字幕 -> 重选外挂字幕」以及重复拖入同一字幕文件，必须复用原 sid，不叠加轨道
    for (var i = 0; i < 4; i++) {
      await engine.selectSubtitleTrack(PlayerSubtitleOption.off.id);
      expect(engine.activeSubtitleId, PlayerSubtitleOption.off.id);
      await engine.selectSubtitleTrack(extId);
      expect(engine.activeSubtitleId, extId);
    }
    await engine.loadExternalSubtitleFile(assFile.path);
    await engine.loadExternalSubtitleFile(assFile.path);
    await Future<void>.delayed(Duration.zero);

    expect(created.single.subAddCount, 1);
    expect(engine.currentSubtitleTracks.length, 2);
    expect(engine.activeSubtitleId, extId);
  });

  test('按番剧目录记忆「关闭字幕」与「外挂语言」偏好：同目录切集自动延续，切换其他番剧互不干扰', () async {
    final tempDir = await Directory.systemTemp.createTemp('mpv_sub_mem_');
    addTearDown(() => tempDir.deleteSync(recursive: true));

    // 番剧 A（同目录两集，每集有简/繁两个外挂字幕）
    final dirA = Directory(p.join(tempDir.path, 'AnimeA'))..createSync();
    final epA1 = File(p.join(dirA.path, 'AnimeA - 01.mp4'))
      ..writeAsBytesSync([1]);
    final epA2 = File(p.join(dirA.path, 'AnimeA - 02.mp4'))
      ..writeAsBytesSync([2]);
    final subA1Sc = File(p.join(dirA.path, 'AnimeA - 01.sc.ass'))
      ..writeAsStringSync('[Script Info]');
    final subA1Tc = File(p.join(dirA.path, 'AnimeA - 01.tc.ass'))
      ..writeAsStringSync('[Script Info]');
    File(p.join(dirA.path, 'AnimeA - 02.sc.ass'))
        .writeAsStringSync('[Script Info]');
    final subA2Tc = File(p.join(dirA.path, 'AnimeA - 02.tc.ass'))
      ..writeAsStringSync('[Script Info]');

    // 番剧 B（另一目录）
    final dirB = Directory(p.join(tempDir.path, 'AnimeB'))..createSync();
    final epB1 = File(p.join(dirB.path, 'AnimeB - 01.mkv'))
      ..writeAsBytesSync([3]);
    final subB1Sc = File(p.join(dirB.path, 'AnimeB - 01.sc.ass'))
      ..writeAsStringSync('[Script Info]');

    final created = <_FakePlayer>[];
    final engine = MpvPlayerEngine(
      playerFactory: () {
        final player = _FakePlayer();
        created.add(player);
        return player;
      },
      createVideoOutput: false,
    );
    addTearDown(engine.dispose);

    // 1. 打开番剧 A 第 1 集 -> 默认选中简中外挂字幕
    await engine.open(epA1.path, autoPlay: true);
    await Future<void>.delayed(Duration.zero);
    expect(engine.activeSubtitleId, 'ext:${p.normalize(subA1Sc.path)}');

    // 2. 用户手动点击「关闭字幕」 -> 切到第 2 集应继续保持关闭（不自动开启外挂字幕）
    await engine.selectSubtitleTrack(PlayerSubtitleOption.off.id);
    expect(engine.activeSubtitleId, PlayerSubtitleOption.off.id);

    await engine.open(epA2.path, autoPlay: true);
    await Future<void>.delayed(Duration.zero);
    expect(created.single.subAddCount, 1); // 仅第 1 集加载过 1 次，第 2 集保持关闭未新增 sub-add
    expect(engine.activeSubtitleId, PlayerSubtitleOption.off.id);
    expect(engine.currentSubtitleTracks.length, 3); // 关闭 + 简中 + 繁中仍在菜单中

    // 3. 切到另一部番剧 B -> 不受番剧 A「关闭字幕」影响，默认自动启用外挂字幕
    await engine.open(epB1.path, autoPlay: true);
    await Future<void>.delayed(Duration.zero);
    expect(engine.activeSubtitleId, 'ext:${p.normalize(subB1Sc.path)}');

    // 4. 回到番剧 A 第 1 集并改选「繁中」外挂字幕 -> 再切第 2 集自动记忆选「繁中」
    await engine.open(epA1.path, autoPlay: true);
    await engine.selectSubtitleTrack('ext:${p.normalize(subA1Tc.path)}');
    await engine.open(epA2.path, autoPlay: true);
    await Future<void>.delayed(Duration.zero);
    expect(engine.activeSubtitleId, 'ext:${p.normalize(subA2Tc.path)}');

    // 5. 验证 SettingsRepository 持久化往返读写
    final repo = SettingsRepository(supportDirProvider: () async => tempDir);
    final savedPref = engine.preferredSubtitleForDirectory(dirA.path)!;
    await repo.saveSubtitlePreferenceForDirectory(dirA.path, savedPref);
    final reloaded = await repo.loadSubtitlePreferenceForDirectory(dirA.path);
    expect(reloaded, savedPref);
    expect(reloaded?.mode, SubtitlePreferenceMode.external);
    expect(reloaded?.language, 'zh-Hant');
  });
}
