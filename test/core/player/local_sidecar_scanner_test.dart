import 'dart:io';

import 'package:bangumi_player/core/player/local_sidecar_scanner.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('sidecar_scanner_test_');
  });

  tearDown(() async {
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('同主干多语言外挂字幕自动发现并按「简中优先 > 繁中」排序，同时识别 Fonts 字体目录', () async {
    const stem =
        '[BeanSub&FZSD&VCB-Studio] Jujutsu Kaisen [01][Ma10p_1080p][x265_flac]';
    final video = File(p.join(tempDir.path, '$stem.mkv'))
      ..writeAsBytesSync([1, 2]);
    final tcSub = File(p.join(tempDir.path, '$stem.tc.ass'))
      ..writeAsStringSync('[Script Info]');
    final scSub = File(p.join(tempDir.path, '$stem.sc.ass'))
      ..writeAsStringSync('[Script Info]');
    final otherEpSub = File(
      p.join(
        tempDir.path,
        '[BeanSub&FZSD&VCB-Studio] Jujutsu Kaisen [02][Ma10p_1080p][x265_flac].sc.ass',
      ),
    )..writeAsStringSync('[Script Info]');
    final fontsDir = Directory(p.join(tempDir.path, 'Fonts'))..createSync();

    final bundle = LocalSidecarScanner.scan(video.path);

    expect(bundle.fontsDirPath, equals(fontsDir.path));
    expect(
      bundle.subtitles.map((s) => s.filePath).toList(),
      equals([scSub.path, tcSub.path]),
    );
    expect(bundle.subtitles.first.languageCode, equals('zh-Hans'));
    expect(bundle.subtitles.first.displayLabel, contains('简中'));
    expect(bundle.subtitles.any((s) => s.filePath == otherEpSub.path), isFalse);
  });

  test('支持 Subs / Danmaku 子目录及跨字幕组同番同集模糊匹配，严格排除异集与普通配置 JSON', () async {
    final showDir = Directory(p.join(tempDir.path, 'Jujutsu Kaisen'))
      ..createSync();
    final subsDir = Directory(p.join(showDir.path, 'Subs'))..createSync();
    final danmakuDir = Directory(p.join(showDir.path, 'Danmaku'))..createSync();

    final video = File(
      p.join(showDir.path, '[SubsPlease] Jujutsu Kaisen - 01 (1080p).mkv'),
    )..writeAsBytesSync([1, 2, 3]);

    // 跨字幕组同集简中字幕 + Subs 子目录纯集号繁中字幕
    final crossGroupAss = File(
      p.join(showDir.path, '[Nekomoe kissaten] Jujutsu Kaisen [01][CHS].ass'),
    )..writeAsStringSync('[Script Info]');
    final subfolderPureEpAss = File(p.join(subsDir.path, '01.cht.ass'))
      ..writeAsStringSync('[Script Info]');
    // 干扰项：第 2 集字幕、另一部番剧第 1 集字幕
    File(p.join(subsDir.path, '02.chs.ass')).writeAsStringSync('[Script Info]');
    File(
      p.join(showDir.path, '[Nekomoe] Sousou no Frieren [01][CHS].ass'),
    ).writeAsStringSync('[Script Info]');

    // Danmaku 子目录弹幕 + 普通非弹幕 JSON 干扰项
    final xmlDanmaku = File(p.join(danmakuDir.path, '01.xml'))
      ..writeAsStringSync('<i><d p="1,1,25,16777215,0,0,u,1">ok</d></i>');
    File(
      p.join(showDir.path, 'Jujutsu Kaisen - 01.meta.json'),
    ).writeAsStringSync('{"resolution":"1080p"}');

    final bundle = LocalSidecarScanner.scan(video.path);

    expect(
      bundle.subtitles.map((s) => s.filePath).toSet(),
      equals({crossGroupAss.path, subfolderPureEpAss.path}),
    );
    expect(bundle.subtitles.first.filePath, equals(crossGroupAss.path));
    expect(bundle.danmakuFiles, equals([xmlDanmaku.path]));
  });

  test('VCB-Studio BDRip：不依赖子目录命名，按格式扫出多个字幕组目录中的同集字幕，并跳过特典与含视频子目录', () async {
    final showDir = Directory(
      p.join(
        tempDir.path,
        '[VCB-Studio] 四叠半神话大系 10-bit 1080p HEVC BDRip [Fin]',
      ),
    )..createSync();
    final caso = Directory(p.join(showDir.path, '外挂字幕 华盟'))..createSync();
    final air = Directory(p.join(showDir.path, '外挂字幕 A.I.R&光荣&千夏'))
      ..createSync();
    final sps = Directory(p.join(showDir.path, 'SPs'))..createSync();

    String vcb(String ep) =>
        '[VCB-Studio] The Tatami Galaxy [$ep][Ma10p_1080p][x265_flac]';
    String airName(String ep) =>
        '[A.I.R.nesSub&KoeiSub&Airota][Yojouhan][$ep][BDRIP][1080P][AVC_AAC]';

    final video = File(p.join(showDir.path, '${vcb('01')}.mkv'))
      ..writeAsBytesSync([1]);
    File(p.join(showDir.path, '${vcb('02')}.mkv')).writeAsBytesSync([1]);
    File(p.join(showDir.path, '${vcb('SP01')}.mkv')).writeAsBytesSync([1]);
    File(
      p.join(
        sps.path,
        '[VCB-Studio] The Tatami Galaxy [NCOP][Ma10p_1080p][x265_flac].mkv',
      ),
    ).writeAsBytesSync([1]);
    // 含视频的 SPs 子目录中的字幕不应被扫入
    File(p.join(sps.path, '${vcb('01')}.ass')).writeAsStringSync('x');

    final casoSub = File(p.join(caso.path, '${vcb('01')}.sc&jp.ass'))
      ..writeAsStringSync('[Script Info]');
    File(p.join(caso.path, '${vcb('02')}.sc&jp.ass')).writeAsStringSync('x');
    final airSub = File(p.join(air.path, '${airName('01')}.sc.ass'))
      ..writeAsStringSync('[Script Info]');
    File(p.join(air.path, '${airName('02')}.sc.ass')).writeAsStringSync('x');
    File(p.join(air.path, '${airName('EX1')}.ass')).writeAsStringSync('x');

    final bundle = LocalSidecarScanner.scan(video.path);

    expect(
      bundle.subtitles.map((s) => s.filePath).toList(),
      equals([casoSub.path, airSub.path]),
    );
    expect(bundle.subtitles.first.exactStemMatch, isTrue);
    expect(bundle.subtitles.first.languageCode, equals('zh-Hans'));
    expect(bundle.subtitles.first.displayLabel, equals('外挂 · 华盟 · 简中 (ASS)'));
    expect(
      bundle.subtitles.last.displayLabel,
      equals('外挂 · A.I.R&光荣&千夏 · 简中 (ASS)'),
    );

    // SP 特典只挂载同编号字幕，不串到 SP02 / SP03
    final spSub = File(p.join(caso.path, '${vcb('SP01')}.ass'))
      ..writeAsStringSync('x');
    File(p.join(caso.path, '${vcb('SP02')}.ass')).writeAsStringSync('x');
    final spBundle = LocalSidecarScanner.scan(
      p.join(showDir.path, '${vcb('SP01')}.mkv'),
    );
    expect(
      spBundle.subtitles.map((s) => s.filePath).toList(),
      equals([spSub.path]),
    );
    expect(spBundle.subtitles.single.displayLabel, equals('外挂 · 华盟 · ASS'));
  });

  test('多部作品混放的公共目录中，子目录字幕仍需作品名一致才挂载', () async {
    final subsDir = Directory(p.join(tempDir.path, 'misc subs'))..createSync();
    final video = File(
      p.join(tempDir.path, '[SubsPlease] Jujutsu Kaisen - 01 (1080p).mkv'),
    )..writeAsBytesSync([1]);
    File(
      p.join(tempDir.path, '[SubsPlease] Sousou no Frieren - 03 (1080p).mkv'),
    ).writeAsBytesSync([1]);
    File(
      p.join(subsDir.path, '[Nekomoe] Sousou no Frieren [01][CHS].ass'),
    ).writeAsStringSync('x');
    final ok = File(
      p.join(subsDir.path, '[Nekomoe] Jujutsu Kaisen [01][CHS].ass'),
    )..writeAsStringSync('x');

    final bundle = LocalSidecarScanner.scan(video.path);

    expect(bundle.subtitles.map((s) => s.filePath).toList(), equals([ok.path]));
  });
}
