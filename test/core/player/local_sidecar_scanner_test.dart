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
    expect(
      bundle.subtitles.any((s) => s.filePath == otherEpSub.path),
      isFalse,
    );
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
    File(p.join(showDir.path, 'Jujutsu Kaisen - 01.meta.json'))
        .writeAsStringSync('{"resolution":"1080p"}');

    final bundle = LocalSidecarScanner.scan(video.path);

    expect(
      bundle.subtitles.map((s) => s.filePath).toSet(),
      equals({crossGroupAss.path, subfolderPureEpAss.path}),
    );
    expect(bundle.subtitles.first.filePath, equals(crossGroupAss.path));
    expect(bundle.danmakuFiles, equals([xmlDanmaku.path]));
  });
}
