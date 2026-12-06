import 'dart:io';
import 'dart:isolate';

import 'package:path/path.dart' as p;

import '../../../core/constants/app_constants.dart';
import '../../../core/utils/episode_parser.dart';

class ScannedVideoFile {
  const ScannedVideoFile({
    required this.filePath,
    required this.fileName,
    required this.fileSize,
    this.parsedEpisode,
  });

  final String filePath;
  final String fileName;
  final int fileSize;
  final double? parsedEpisode;
}

/// Recursively discovers supported video files inside a background [Isolate].
class LibraryScanner {
  const LibraryScanner._();

  static Future<List<ScannedVideoFile>> scanDirectory(String folderPath) {
    return Isolate.run(() => _scanSync(folderPath));
  }

  static List<ScannedVideoFile> _scanSync(String folderPath) {
    final dir = Directory(folderPath);
    if (!dir.existsSync()) {
      return const [];
    }

    final results = <ScannedVideoFile>[];
    for (final entity in dir.listSync(recursive: true, followLinks: false)) {
      if (entity is! File) continue;
      final ext = p.extension(entity.path).toLowerCase();
      if (!AppConstants.supportedVideoExtensions.contains(ext)) continue;

      try {
        final stat = entity.statSync();
        final fileName = p.basename(entity.path);
        results.add(
          ScannedVideoFile(
            filePath: entity.path,
            fileName: fileName,
            fileSize: stat.size,
            parsedEpisode: EpisodeParser.parse(fileName),
          ),
        );
      } catch (_) {
        // Skip unreadable files gracefully
      }
    }

    results.sort((a, b) => a.filePath.compareTo(b.filePath));
    return results;
  }
}
