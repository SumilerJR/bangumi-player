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

  /// Parses Bilibili-compatible `<d p="...">text</d>` XML inside an [Isolate].
  static Future<List<DanmakuComment>> parseCommentsXml(String rawXml) {
    return Isolate.run(() => parseCommentsXmlSync(rawXml));
  }

  /// Auto-detects Bilibili XML vs DanDanPlay JSON and parses in an [Isolate].
  static Future<List<DanmakuComment>> parseCommentsAuto(String rawContent) {
    return Isolate.run(() => parseCommentsAutoSync(rawContent));
  }

  static List<DanmakuComment> parseCommentsAutoSync(String rawContent) {
    final trimmed = rawContent.trimLeft();
    if (trimmed.isEmpty) return const [];
    if (trimmed.startsWith('<')) {
      return parseCommentsXmlSync(trimmed);
    }
    return parseCommentsJsonSync(trimmed);
  }

  static final RegExp _xmlDanmakuTag = RegExp(
    r'<d\b[^>]*?\bp\s*=\s*"([^"]+)"[^>]*>([\s\S]*?)</d>',
    caseSensitive: false,
  );

  static final RegExp _xmlEntity = RegExp(
    r'&(amp|lt|gt|quot|apos|#(\d+)|#x([0-9a-fA-F]+));',
  );

  /// 解析 Bilibili 标准 8 字段 XML 弹幕：
  /// `<d p="出现秒数,模式,字号,十进制RGB颜色,时间戳,弹幕池,用户Hash,弹幕ID">内容</d>`
  static List<DanmakuComment> parseCommentsXmlSync(String rawXml) {
    if (rawXml.trim().isEmpty) return const [];

    final parsed = <DanmakuComment>[];
    for (final match in _xmlDanmakuTag.allMatches(rawXml)) {
      final pAttr = match.group(1);
      final rawText = match.group(2);
      if (pAttr == null || rawText == null) continue;

      final text = _unescapeXml(rawText).trim();
      if (text.isEmpty) continue;

      final parts = pAttr.split(',');
      if (parts.length < 4) continue;

      final timeSeconds = double.tryParse(parts[0].trim());
      final modeInt = int.tryParse(parts[1].trim());
      // B站 XML 第 3 项为字号，第 4 项才是十进制 RGB 颜色（区别于弹弹play JSON 的第 3 项）。
      final rgbInt = int.tryParse(parts[3].trim());
      if (timeSeconds == null ||
          !timeSeconds.isFinite ||
          timeSeconds < 0 ||
          modeInt == null) {
        continue;
      }
      // 跳过 B站高级代码/BAS/脚本弹幕（mode 7/8/9），避免把原始坐标 JSON 当文字渲染。
      if (modeInt >= 7) continue;

      final mode = switch (modeInt) {
        4 => DanmakuMode.bottom,
        5 => DanmakuMode.top,
        _ => DanmakuMode.scroll,
      };

      final colorValue = 0xFF000000 | ((rgbInt ?? 0xFFFFFF) & 0x00FFFFFF);
      final userId = parts.length >= 7 ? parts[6].trim() : '';

      parsed.add(
        DanmakuComment(
          timeSeconds: timeSeconds,
          mode: mode,
          colorValue: colorValue,
          userId: userId,
          text: text,
        ),
      );
    }

    parsed.sort((a, b) => a.timeSeconds.compareTo(b.timeSeconds));
    return parsed;
  }

  static String _unescapeXml(String input) {
    if (!input.contains('&')) return input;
    return input.replaceAllMapped(_xmlEntity, (m) {
      final token = m.group(1)!;
      switch (token) {
        case 'amp':
          return '&';
        case 'lt':
          return '<';
        case 'gt':
          return '>';
        case 'quot':
          return '"';
        case 'apos':
          return "'";
      }
      final dec = m.group(2);
      if (dec != null) {
        final code = int.tryParse(dec);
        if (code != null && code > 0 && code <= 0x10FFFF) {
          return String.fromCharCode(code);
        }
      }
      final hex = m.group(3);
      if (hex != null) {
        final code = int.tryParse(hex, radix: 16);
        if (code != null && code > 0 && code <= 0x10FFFF) {
          return String.fromCharCode(code);
        }
      }
      return m.group(0)!;
    });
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
