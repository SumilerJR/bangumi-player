import 'opencc_t2s_data.dart';

/// 本地纯 Dart 繁体中文转简体中文转换器（基于 Apache-2.0 OpenCC 词表，含港澳台常见异体字与歧义词组）：
/// - 懒加载索引：未开启转换功能时零内存占用；
/// - 零拷贝快路径：纯 ASCII、日文或本就为简体的弹幕不产生额外字符串分配；
/// - 最长词组优先匹配 + 单字 O(1) 查表，支持 BMP 与增补汉字区（代理对）。
abstract final class ChineseScriptConverter {
  static Map<int, int>? _bmpCharMap;
  static Map<int, String>? _supplementaryCharMap;
  static Map<int, List<({String src, String dst})>>? _phrasesByFirstCodeUnit;

  static void _ensureInitialized() {
    if (_bmpCharMap != null) return;

    final bmp = <int, int>{};
    final bmpRaw = openccT2sBmpCharPairs;
    for (var i = 0; i + 1 < bmpRaw.length; i += 2) {
      bmp[bmpRaw.codeUnitAt(i)] = bmpRaw.codeUnitAt(i + 1);
    }

    final supp = <int, String>{};
    for (final line in openccT2sSupplementaryChars.split('\n')) {
      if (line.isEmpty) continue;
      final tab = line.indexOf('\t');
      if (tab <= 0) continue;
      final src = line.substring(0, tab);
      final dst = line.substring(tab + 1);
      if (src.isEmpty || dst.isEmpty) continue;
      supp[src.runes.first] = dst;
    }

    final phrases = <int, List<({String src, String dst})>>{};
    for (final line in openccT2sPhrasePairs.split('\n')) {
      if (line.isEmpty) continue;
      final tab = line.indexOf('\t');
      if (tab <= 0) continue;
      final src = line.substring(0, tab);
      final dst = line.substring(tab + 1);
      if (src.length < 2 || dst.isEmpty) continue;
      final firstCu = src.codeUnitAt(0);
      phrases.putIfAbsent(firstCu, () => []).add((src: src, dst: dst));
    }
    for (final list in phrases.values) {
      list.sort((a, b) => b.src.length.compareTo(a.src.length));
    }

    _bmpCharMap = bmp;
    _supplementaryCharMap = supp;
    _phrasesByFirstCodeUnit = phrases;
  }

  /// 将输入文本中的繁体中文（含港澳台异体字）转换为简体中文。
  static String toSimplified(String text) {
    if (text.isEmpty) return text;
    _ensureInitialized();

    final bmp = _bmpCharMap!;
    final supp = _supplementaryCharMap!;
    final phrases = _phrasesByFirstCodeUnit!;

    StringBuffer? buffer;
    final len = text.length;
    var i = 0;

    while (i < len) {
      final cu = text.codeUnitAt(i);

      // 1. 最长词组优先匹配（`startsWith` 零子串分配）
      final candidates = phrases[cu];
      if (candidates != null) {
        String? matchedDst;
        var matchedLen = 0;
        for (final entry in candidates) {
          if (i + entry.src.length <= len && text.startsWith(entry.src, i)) {
            matchedDst = entry.dst;
            matchedLen = entry.src.length;
            break;
          }
        }
        if (matchedDst != null) {
          if (buffer == null &&
              text.substring(i, i + matchedLen) != matchedDst) {
            buffer = StringBuffer()..write(text.substring(0, i));
          }
          buffer?.write(matchedDst);
          i += matchedLen;
          continue;
        }
      }

      // 2. 处理 UTF-16 代理对（CJK 增补汉字区 > U+FFFF）
      if (cu >= 0xD800 && cu <= 0xDBFF && i + 1 < len) {
        final low = text.codeUnitAt(i + 1);
        if (low >= 0xDC00 && low <= 0xDFFF) {
          final rune = ((cu - 0xD800) << 10) + (low - 0xDC00) + 0x10000;
          final mapped = supp[rune];
          if (mapped != null) {
            buffer ??= StringBuffer()..write(text.substring(0, i));
            buffer.write(mapped);
          } else if (buffer != null) {
            buffer
              ..writeCharCode(cu)
              ..writeCharCode(low);
          }
          i += 2;
          continue;
        }
      }

      // 3. BMP 单字 O(1) 映射
      final mappedCu = bmp[cu];
      if (mappedCu != null) {
        buffer ??= StringBuffer()..write(text.substring(0, i));
        buffer.writeCharCode(mappedCu);
      } else {
        buffer?.writeCharCode(cu);
      }
      i += 1;
    }

    return buffer == null ? text : buffer.toString();
  }
}
