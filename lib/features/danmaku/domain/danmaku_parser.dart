import 'dart:convert';
import 'dart:isolate';

import 'danmaku_models.dart';

/// Parses DanDanPlay comment pool JSON inside a background [Isolate] so large
/// comment pools never jank the UI or video playback thread.
class DanmakuParser {
  const DanmakuParser._();

  /// Parses raw JSON string returned by `/api/v2/comment/{episodeId}` (either
  /// an object containing `{"comments": [...]}` or a raw JSON array `[...]`).
  static Future<List<DanmakuComment>> parseCommentsJson(String rawJson) {
    return Isolate.run(() => parseCommentsJsonSync(rawJson));
  }

  /// Synchronous parser implementation exposed for direct unit testing.
  static List<DanmakuComment> parseCommentsJsonSync(String rawJson) {
    if (rawJson.trim().isEmpty) {
      return const [];
    }

    final decoded = jsonDecode(rawJson);
    final List<dynamic> list;
    if (decoded is Map<String, dynamic> && decoded['comments'] is List) {
      list = decoded['comments'] as List<dynamic>;
    } else if (decoded is List<dynamic>) {
      list = decoded;
    } else {
      return const [];
    }

    final parsed = <DanmakuComment>[];
    for (final entry in list) {
      if (entry is! Map<String, dynamic>) continue;
      final comment = parseSingleEntry(entry);
      if (comment != null) {
        parsed.add(comment);
      }
    }

    parsed.sort((a, b) => a.timeSeconds.compareTo(b.timeSeconds));
    return parsed;
  }

  /// Parses a single DanDanPlay comment entry with fields:
  /// - `p`: `"time(sec),mode,decimalRgbColor,userId"`
  /// - `m`: comment text
  static DanmakuComment? parseSingleEntry(Map<String, dynamic> entry) {
    final pField = entry['p'];
    final mField = entry['m'];
    if (pField is! String || mField is! String) {
      return null;
    }

    final text = mField.trim();
    if (text.isEmpty) {
      return null;
    }

    final parts = pField.split(',');
    if (parts.length < 3) {
      return null;
    }

    final timeSeconds = double.tryParse(parts[0].trim());
    final modeInt = int.tryParse(parts[1].trim());
    final rgbInt = int.tryParse(parts[2].trim());
    if (timeSeconds == null || timeSeconds < 0 || modeInt == null) {
      return null;
    }

    final mode = switch (modeInt) {
      4 => DanmakuMode.bottom,
      5 => DanmakuMode.top,
      _ => DanmakuMode.scroll,
    };

    final colorValue = 0xFF000000 | ((rgbInt ?? 0xFFFFFF) & 0x00FFFFFF);
    final userId = parts.length >= 4 ? parts[3].trim() : '';

    return DanmakuComment(
      timeSeconds: timeSeconds,
      mode: mode,
      colorValue: colorValue,
      userId: userId,
      text: text,
    );
  }
}
