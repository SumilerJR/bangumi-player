import 'chinese_script_converter.dart';
import 'danmaku_models.dart';

/// 单条弹幕内容过滤规则（支持普通关键词与正则表达式）。
class DanmakuBlockRule {
  const DanmakuBlockRule({
    required this.id,
    required this.pattern,
    this.isRegex = false,
    this.enabled = true,
  });

  final String id;
  final String pattern;
  final bool isRegex;
  final bool enabled;

  DanmakuBlockRule copyWith({
    String? id,
    String? pattern,
    bool? isRegex,
    bool? enabled,
  }) {
    return DanmakuBlockRule(
      id: id ?? this.id,
      pattern: pattern ?? this.pattern,
      isRegex: isRegex ?? this.isRegex,
      enabled: enabled ?? this.enabled,
    );
  }

  Map<String, Object?> toJson() => {
        'id': id,
        'pattern': pattern,
        'isRegex': isRegex,
        'enabled': enabled,
      };

  static DanmakuBlockRule? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'] is String ? (raw['id'] as String).trim() : '';
    final pattern =
        raw['pattern'] is String ? (raw['pattern'] as String).trim() : '';
    if (id.isEmpty || pattern.isEmpty) return null;
    return DanmakuBlockRule(
      id: id,
      pattern: pattern,
      isRegex: raw['isRegex'] == true,
      enabled: raw['enabled'] != false,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DanmakuBlockRule &&
          other.id == id &&
          other.pattern == pattern &&
          other.isRegex == isRegex &&
          other.enabled == enabled;

  @override
  int get hashCode => Object.hash(id, pattern, isRegex, enabled);
}

/// 预编译高性能弹幕过滤器：
/// - 支持按原始色彩屏蔽彩色弹幕（不干扰「按来源着色」展示模式）；
/// - 支持普通关键词（忽略大小写）与正则表达式（非法正则自动容错降级，绝不中断播放）。
class CompiledDanmakuFilter {
  CompiledDanmakuFilter({
    required this.hideColor,
    required List<String> lowercaseKeywords,
    required List<RegExp> regexes,
    this.convertToSimplified = false,
  })  : _lowercaseKeywords = List<String>.unmodifiable(lowercaseKeywords),
        _regexes = List<RegExp>.unmodifiable(regexes);

  factory CompiledDanmakuFilter.fromConfig(DanmakuDisplayConfig config) {
    final keywords = <String>[];
    final regexes = <RegExp>[];
    for (final rule in config.blockRules) {
      if (!rule.enabled) continue;
      final pattern = rule.pattern.trim();
      if (pattern.isEmpty) continue;
      if (rule.isRegex) {
        try {
          regexes.add(RegExp(pattern, caseSensitive: false));
        } on FormatException {
          // 跳过语法无效的正则，确保不会影响播放与渲染
        }
      } else {
        keywords.add(pattern.toLowerCase());
      }
    }
    return CompiledDanmakuFilter(
      hideColor: config.hideColor,
      lowercaseKeywords: keywords,
      regexes: regexes,
      convertToSimplified: config.convertToSimplified,
    );
  }

  final bool hideColor;
  final bool convertToSimplified;
  final List<String> _lowercaseKeywords;
  final List<RegExp> _regexes;

  /// 是否配置了任何生效的内容或彩色过滤规则。
  bool get hasActiveRules =>
      hideColor || _lowercaseKeywords.isNotEmpty || _regexes.isNotEmpty;

  /// 校验正则表达式合法性；合法返回 `null`，非法返回中文错误说明。
  static String? validateRegex(String rawPattern) {
    final pattern = rawPattern.trim();
    if (pattern.isEmpty) return '请输入过滤内容';
    try {
      RegExp(pattern, caseSensitive: false);
      return null;
    } on FormatException catch (e) {
      return '正则表达式语法无效：${e.message}';
    }
  }

  /// 判断弹幕原始 ARGB 颜色是否为常规白色 / 近白色（`R, G, B >= 240`）。
  static bool isStandardWhiteColor(int argbColorValue) {
    final r = (argbColorValue >> 16) & 0xFF;
    final g = (argbColorValue >> 8) & 0xFF;
    final b = argbColorValue & 0xFF;
    return r >= 240 && g >= 240 && b >= 240;
  }

  /// 判断单条弹幕是否命中彩色屏蔽或关键词/正则规则。
  /// 开启繁转简时同时检查转换后的简体文本与原文本，确保简体屏蔽词能一并拦截繁体弹幕。
  bool isBlocked(DanmakuComment comment) {
    if (hideColor && !isStandardWhiteColor(comment.colorValue)) {
      return true;
    }
    if (_lowercaseKeywords.isEmpty && _regexes.isEmpty) {
      return false;
    }
    final rawText = comment.text;
    final simplifiedText = convertToSimplified
        ? ChineseScriptConverter.toSimplified(rawText)
        : rawText;
    final hasConvertedDiff = !identical(simplifiedText, rawText) &&
        simplifiedText != rawText;

    if (_lowercaseKeywords.isNotEmpty) {
      final lowerSimp = simplifiedText.toLowerCase();
      final lowerRaw = hasConvertedDiff ? rawText.toLowerCase() : null;
      for (final kw in _lowercaseKeywords) {
        if (lowerSimp.contains(kw)) return true;
        if (lowerRaw != null && lowerRaw.contains(kw)) return true;
      }
    }
    for (final re in _regexes) {
      if (re.hasMatch(simplifiedText)) return true;
      if (hasConvertedDiff && re.hasMatch(rawText)) return true;
    }
    return false;
  }

  /// 对有序弹幕池执行线性过滤，保持原时间顺序不变。
  List<DanmakuComment> filterComments(List<DanmakuComment> source) {
    if (!hasActiveRules || source.isEmpty) return source;
    return [
      for (final item in source)
        if (!isBlocked(item)) item,
    ];
  }

  /// 预览指定关键词或正则在当前剧集原始弹幕池中的命中条数（用于规则弹窗实时提示）。
  static int countMatchesForPattern(
    List<DanmakuComment> pool, {
    required String pattern,
    required bool isRegex,
    bool convertToSimplified = false,
  }) {
    final trimmed = pattern.trim();
    if (trimmed.isEmpty || pool.isEmpty) return 0;
    if (isRegex) {
      final RegExp re;
      try {
        re = RegExp(trimmed, caseSensitive: false);
      } on FormatException {
        return 0;
      }
      var count = 0;
      for (final c in pool) {
        final raw = c.text;
        final simp = convertToSimplified
            ? ChineseScriptConverter.toSimplified(raw)
            : raw;
        if (re.hasMatch(simp) || (simp != raw && re.hasMatch(raw))) {
          count++;
        }
      }
      return count;
    }
    final lower = trimmed.toLowerCase();
    var count = 0;
    for (final c in pool) {
      final raw = c.text;
      final simp = convertToSimplified
          ? ChineseScriptConverter.toSimplified(raw)
          : raw;
      if (simp.toLowerCase().contains(lower) ||
          (simp != raw && raw.toLowerCase().contains(lower))) {
        count++;
      }
    }
    return count;
  }
}
