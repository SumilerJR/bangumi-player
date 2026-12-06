import 'dart:io';

import 'package:bangumi_player/features/library/data/library_scanner.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('bangumi_library_scan_test');
  });

  tearDown(() async {
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('recursively discovers supported video files and ignores non-video files', () async {
    final subDir = Directory(p.join(tempDir.path, 'Frieren'))..createSync();
    File(p.join(subDir.path, '[ANi] Frieren - 01 [1080p].mkv'))
        .writeAsBytesSync([1, 2, 3]);
    File(p.join(subDir.path, '[ANi] Frieren - 01 [1080p].ass'))
        .writeAsStringSync('subtitle');
    File(p.join(tempDir.path, 'Bocchi S01E05.mp4')).writeAsBytesSync([4, 5]);
    File(p.join(tempDir.path, 'readme.txt')).writeAsStringSync('ignore me');

    final files = await LibraryScanner.scanDirectory(tempDir.path);

    expect(files.length, equals(2));
    expect(
      files.map((f) => f.parsedEpisode).toSet(),
      equals({1.0, 5.0}),
    );
  });
}
