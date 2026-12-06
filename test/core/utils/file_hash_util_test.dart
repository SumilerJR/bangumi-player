import 'dart:io';
import 'dart:typed_data';

import 'package:bangumi_player/core/constants/app_constants.dart';
import 'package:bangumi_player/core/utils/file_hash_util.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('bangumi_player_hash_test');
  });

  tearDown(() async {
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('computes exact lowercase MD5 for files smaller than 16 MiB', () async {
    final file = File(p.join(tempDir.path, 'small.mkv'));
    final content = Uint8List.fromList(List<int>.generate(4096, (i) => i % 256));
    await file.writeAsBytes(content, flush: true);

    final expected = md5.convert(content).toString();
    final actual = await FileHashUtil.computeFirst16MbMd5(file.path);

    expect(actual, equals(expected));
    expect(actual.length, equals(32));
  });

  test('hashes only the first 16 MiB when file exceeds 16 MiB', () async {
    final fileA = File(p.join(tempDir.path, 'large_a.mkv'));
    final fileB = File(p.join(tempDir.path, 'large_b.mkv'));

    final first16Mb = Uint8List(AppConstants.hashSampleBytes);
    for (var i = 0; i < first16Mb.length; i++) {
      first16Mb[i] = i & 0xFF;
    }

    final rafA = fileA.openSync(mode: FileMode.write);
    rafA.writeFromSync(first16Mb);
    rafA.writeFromSync(Uint8List.fromList([1, 2, 3, 4, 5]));
    rafA.closeSync();

    final rafB = fileB.openSync(mode: FileMode.write);
    rafB.writeFromSync(first16Mb);
    rafB.writeFromSync(Uint8List.fromList([9, 8, 7, 6, 5, 4, 3]));
    rafB.closeSync();

    final hashA = await FileHashUtil.computeFirst16MbMd5(fileA.path);
    final hashB = await FileHashUtil.computeFirst16MbMd5(fileB.path);
    final expected = md5.convert(first16Mb).toString();

    expect(hashA, equals(expected));
    expect(hashB, equals(expected));
  });

  test('throws FileSystemException when file does not exist', () async {
    final missingPath = p.join(tempDir.path, 'missing.mkv');
    await expectLater(
      FileHashUtil.computeFirst16MbMd5(missingPath),
      throwsA(isA<FileSystemException>()),
    );
  });
}
