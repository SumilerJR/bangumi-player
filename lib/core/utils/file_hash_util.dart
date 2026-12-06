import 'dart:io';
import 'dart:isolate';

import 'package:convert/convert.dart';
import 'package:crypto/crypto.dart';

import '../constants/app_constants.dart';

/// Computes the lowercase 32-char hexadecimal MD5 digest of the first 16 MiB
/// (16,777,216 bytes) of a local video file inside a background [Isolate].
class FileHashUtil {
  const FileHashUtil._();

  static const int _chunkSize = 256 * 1024; // 256 KiB streaming buffer

  /// Calculates the first-16MiB MD5 hash asynchronously without blocking UI.
  static Future<String> computeFirst16MbMd5(
    String filePath, {
    int maxBytes = AppConstants.hashSampleBytes,
  }) {
    return Isolate.run(() => _computeSync(filePath, maxBytes));
  }

  static String _computeSync(String filePath, int maxBytes) {
    final file = File(filePath);
    if (!file.existsSync()) {
      throw FileSystemException('File does not exist', filePath);
    }

    final raf = file.openSync(mode: FileMode.read);
    try {
      final output = AccumulatorSink<Digest>();
      final input = md5.startChunkedConversion(output);

      var remaining = maxBytes;
      while (remaining > 0) {
        final toRead = remaining < _chunkSize ? remaining : _chunkSize;
        final bytes = raf.readSync(toRead);
        if (bytes.isEmpty) {
          break;
        }
        input.add(bytes);
        remaining -= bytes.length;
      }

      input.close();
      return output.events.single.toString();
    } finally {
      raf.closeSync();
    }
  }
}
