import 'package:flutter/foundation.dart';

import 'danmaku_filter.dart';

enum DanmakuMode {
  scroll,
  bottom,
  top,
}

/// 弹幕来源平台的显示标签、代表色（用于列表徽标与可选「按来源着色」弹幕渲染）与默认排序优先级。
class DanmakuPlatformMeta {
  const DanmakuPlatformMeta({
    required this.key,
    required this.label,
    required this.signatureColorValue,
    required this.priority,
  });

  final String key;
  final String label;
  final int signatureColorValue;
  final int priority;

  static const local = DanmakuPlatformMeta(
    key: 'local',
    label: '本地',
    signatureColorValue: 0xFFF4A261,
    priority: 0,
  );
  static const bilibili = DanmakuPlatformMeta(
    key: 'bilibili',
    label: 'B站',
    signatureColorValue: 0xFFFF6699,
    priority: 1,
  );
  static const bahamut = DanmakuPlatformMeta(
    key: 'bahamut',
    label: '巴哈姆特',
    signatureColorValue: 0xFF00D2FF,
    priority: 2,
  );
  static const dandan = DanmakuPlatformMeta(
    key: 'dandan',
    label: '弹弹play',
    signatureColorValue: 0xFF80ED99,
    priority: 3,
  );
  static const qq = DanmakuPlatformMeta(
    key: 'qq',
    label: '腾讯',
    signatureColorValue: 0xFFFF9F1C,
    priority: 4,
  );
  static const youku = DanmakuPlatformMeta(
    key: 'youku',
    label: '优酷',
    signatureColorValue: 0xFF4EA8DE,
    priority: 5,
  );
  static const iqiyi = DanmakuPlatformMeta(
    key: 'iqiyi',
    label: '爱奇艺',
    signatureColorValue: 0xFF2EC4B6,
    priority: 6,
  );
  static const imgo = DanmakuPlatformMeta(
    key: 'imgo',
    label: '芒果',
    signatureColorValue: 0xFFFFD166,
    priority: 7,
  );
  static const migu = DanmakuPlatformMeta(
    key: 'migu',
    label: '咪咕',
    signatureColorValue: 0xFFFF758F,
    priority: 8,
  );
  static const animeko = DanmakuPlatformMeta(
    key: 'animeko',
    label: 'Animeko',
    signatureColorValue: 0xFFC77DFF,
    priority: 9,
  );
  static const other = DanmakuPlatformMeta(
    key: 'other',
    label: '综合源',
    signatureColorValue: 0xFFE0E1DD,
    priority: 10,
  );

  /// 根据 `danmu_api` 或弹弹play 返回的番剧标题与分集标题识别具体来源平台。
  static DanmakuPlatformMeta detect({
    required String animeTitle,
    required String episodeTitle,
    bool isLocal = false,
  }) {
    if (isLocal) return local;
    final combined = '$episodeTitle $animeTitle'.toLowerCase();
    if (combined.contains('bilibili') || combined.contains('哔哩')) {
      return bilibili;
    }
    if (combined.contains('bahamut') ||
        combined.contains('巴哈') ||
        combined.contains('动画疯')) {
      return bahamut;
    }
    if (combined.contains('【qq】') ||
        combined.contains('[qq]') ||
        combined.contains('from tencent') ||
        combined.contains('腾讯')) {
      return qq;
    }
    if (combined.contains('youku') || combined.contains('优酷')) {
      return youku;
    }
    if (combined.contains('qiyi') ||
        combined.contains('iqiyi') ||
        combined.contains('爱奇艺')) {
      return iqiyi;
    }
    if (combined.contains('imgo') ||
        combined.contains('mgtv') ||
        combined.contains('芒果')) {
      return imgo;
    }
    if (combined.contains('migu') || combined.contains('咪咕')) {
      return migu;
    }
    if (combined.contains('animeko')) {
      return animeko;
    }
    if (combined.contains('dandan') || combined.contains('弹弹')) {
      return dandan;
    }
    return other;
  }
}

class DanmakuComment {
  const DanmakuComment({
    required this.timeSeconds,
    required this.mode,
    required this.colorValue,
    required this.userId,
    required this.text,
    this.sourceId,
    this.sourceColorValue,
  });

  final double timeSeconds;
  final DanmakuMode mode;

  /// ARGB 32-bit integer (`0xFF000000 | decimalRgb`).
  final int colorValue;
  final String userId;
  final String text;

  /// 所属弹幕源轨道 ID 及该源的代表色（开启「按来源着色」时使用）。
  final String? sourceId;
  final int? sourceColorValue;

  DanmakuComment withSource({
    required String sourceId,
    required int sourceColorValue,
  }) {
    return DanmakuComment(
      timeSeconds: timeSeconds,
      mode: mode,
      colorValue: colorValue,
      userId: userId,
      text: text,
      sourceId: sourceId,
      sourceColorValue: sourceColorValue,
    );
  }
}

/// 单个弹幕来源轨道（如 B站、腾讯、优酷、Animeko、本地 XML），支持独立启用/停用或移除。
class DanmakuSourceTrack {
  const DanmakuSourceTrack({
    required this.id,
    required this.episodeId,
    this.animeId,
    required this.platformKey,
    required this.platformLabel,
    required this.signatureColorValue,
    required this.animeTitle,
    required this.episodeTitle,
    required this.comments,
    this.enabled = true,
    this.fromCache = false,
  });

  final String id;
  final int episodeId;
  final int? animeId;
  final String platformKey;
  final String platformLabel;
  final int signatureColorValue;
  final String animeTitle;
  final String episodeTitle;
  final List<DanmakuComment> comments;
  final bool enabled;
  final bool fromCache;

  DanmakuSourceTrack copyWith({
    List<DanmakuComment>? comments,
    bool? enabled,
    bool? fromCache,
  }) {
    return DanmakuSourceTrack(
      id: id,
      episodeId: episodeId,
      animeId: animeId,
      platformKey: platformKey,
      platformLabel: platformLabel,
      signatureColorValue: signatureColorValue,
      animeTitle: animeTitle,
      episodeTitle: episodeTitle,
      comments: comments ?? this.comments,
      enabled: enabled ?? this.enabled,
      fromCache: fromCache ?? this.fromCache,
    );
  }
}

class DandanMatchItem {
  const DandanMatchItem({
    required this.episodeId,
    required this.animeId,
    required this.animeTitle,
    required this.episodeTitle,
    this.shift = 0.0,
  });

  final int episodeId;
  final int animeId;
  final String animeTitle;
  final String episodeTitle;
  final double shift;

  factory DandanMatchItem.fromJson(Map<String, dynamic> json) {
    return DandanMatchItem(
      episodeId: (json['episodeId'] as num?)?.toInt() ?? 0,
      animeId: (json['animeId'] as num?)?.toInt() ?? 0,
      animeTitle: (json['animeTitle'] as String?) ?? '',
      episodeTitle: (json['episodeTitle'] as String?) ?? '',
      shift: (json['shift'] as num?)?.toDouble() ?? 0.0,
    );
  }
}

class DandanMatchResult {
  const DandanMatchResult({
    required this.isMatched,
    required this.matches,
  });

  final bool isMatched;
  final List<DandanMatchItem> matches;

  factory DandanMatchResult.fromJson(Map<String, dynamic> json) {
    final rawMatches = (json['matches'] as List<dynamic>?) ?? const [];
    return DandanMatchResult(
      isMatched: json['isMatched'] == true,
      matches: rawMatches
          .whereType<Map<String, dynamic>>()
          .map(DandanMatchItem.fromJson)
          .where((item) => item.episodeId > 0)
          .toList(),
    );
  }
}

class DandanSearchEpisodeItem {
  const DandanSearchEpisodeItem({
    required this.episodeId,
    required this.animeId,
    required this.animeTitle,
    required this.episodeTitle,
  });

  final int episodeId;
  final int animeId;
  final String animeTitle;
  final String episodeTitle;
}

class DanmakuDisplayConfig {
  const DanmakuDisplayConfig({
    this.enabled = true,
    this.opacity = 0.85,
    this.durationSeconds = 9.0,
    this.fontSize = 20.0,
    this.area = 0.75,
    this.hideTop = false,
    this.hideBottom = false,
    this.hideScroll = false,
    this.hideColor = false,
    this.timeOffsetSeconds = 0.0,
    this.colorBySource = false,
    this.convertToSimplified = false,
    this.blockRules = const [],
  });

  final bool enabled;
  final double opacity;
  final double durationSeconds;
  final double fontSize;
  final double area;
  final bool hideTop;
  final bool hideBottom;
  final bool hideScroll;

  /// 开启后屏蔽非白色彩色弹幕（按弹幕原始色彩判断，不受「按来源着色」影响）。
  final bool hideColor;

  /// 弹幕时间轴偏移（秒）：正数表示弹幕延后出现，负数表示弹幕提前出现。
  final double timeOffsetSeconds;

  /// 开启后按各弹幕源的代表色渲染弹幕文字，直观区分不同平台的弹幕。
  final bool colorBySource;

  /// 开启后在本地将繁体弹幕实时转换为简体中文（覆盖所有在线聚合源与本地弹幕文件）。
  final bool convertToSimplified;

  /// 关键词与正则表达式屏蔽规则列表。
  final List<DanmakuBlockRule> blockRules;

  /// 当前已启用的关键词/正则屏蔽规则数量。
  int get activeBlockRuleCount => blockRules.where((r) => r.enabled).length;

  DanmakuDisplayConfig copyWith({
    bool? enabled,
    double? opacity,
    double? durationSeconds,
    double? fontSize,
    double? area,
    bool? hideTop,
    bool? hideBottom,
    bool? hideScroll,
    bool? hideColor,
    double? timeOffsetSeconds,
    bool? colorBySource,
    bool? convertToSimplified,
    List<DanmakuBlockRule>? blockRules,
  }) {
    return DanmakuDisplayConfig(
      enabled: enabled ?? this.enabled,
      opacity: opacity ?? this.opacity,
      durationSeconds: durationSeconds ?? this.durationSeconds,
      fontSize: fontSize ?? this.fontSize,
      area: area ?? this.area,
      hideTop: hideTop ?? this.hideTop,
      hideBottom: hideBottom ?? this.hideBottom,
      hideScroll: hideScroll ?? this.hideScroll,
      hideColor: hideColor ?? this.hideColor,
      timeOffsetSeconds: timeOffsetSeconds ?? this.timeOffsetSeconds,
      colorBySource: colorBySource ?? this.colorBySource,
      convertToSimplified: convertToSimplified ?? this.convertToSimplified,
      blockRules: blockRules ?? this.blockRules,
    );
  }

  /// 序列化为可持久化 JSON（不保存单集临时的 `timeOffsetSeconds`，避免误套用到其它番剧）。
  Map<String, Object?> toPersistentJson() => {
        'enabled': enabled,
        'opacity': opacity,
        'durationSeconds': durationSeconds,
        'fontSize': fontSize,
        'area': area,
        'hideTop': hideTop,
        'hideBottom': hideBottom,
        'hideScroll': hideScroll,
        'hideColor': hideColor,
        'colorBySource': colorBySource,
        'convertToSimplified': convertToSimplified,
        'blockRules': [for (final r in blockRules) r.toJson()],
      };

  factory DanmakuDisplayConfig.fromPersistentJson(Map<dynamic, dynamic> json) {
    final rawRules = json['blockRules'];
    final parsedRules = <DanmakuBlockRule>[];
    if (rawRules is List) {
      for (final item in rawRules) {
        final rule = DanmakuBlockRule.fromJson(item);
        if (rule != null) parsedRules.add(rule);
      }
    }
    double readDouble(String key, double fallback, double min, double max) {
      final raw = json[key];
      if (raw is num && raw.isFinite) {
        return raw.toDouble().clamp(min, max);
      }
      return fallback;
    }

    return DanmakuDisplayConfig(
      enabled: json['enabled'] != false,
      opacity: readDouble('opacity', 0.85, 0.1, 1.0),
      durationSeconds: readDouble('durationSeconds', 9.0, 4.0, 16.0),
      fontSize: readDouble('fontSize', 20.0, 12.0, 36.0),
      area: readDouble('area', 0.75, 0.25, 1.0),
      hideTop: json['hideTop'] == true,
      hideBottom: json['hideBottom'] == true,
      hideScroll: json['hideScroll'] == true,
      hideColor: json['hideColor'] == true,
      colorBySource: json['colorBySource'] == true,
      convertToSimplified: json['convertToSimplified'] == true,
      blockRules: List<DanmakuBlockRule>.unmodifiable(parsedRules),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DanmakuDisplayConfig &&
          enabled == other.enabled &&
          opacity == other.opacity &&
          durationSeconds == other.durationSeconds &&
          fontSize == other.fontSize &&
          area == other.area &&
          hideTop == other.hideTop &&
          hideBottom == other.hideBottom &&
          hideScroll == other.hideScroll &&
          hideColor == other.hideColor &&
          timeOffsetSeconds == other.timeOffsetSeconds &&
          colorBySource == other.colorBySource &&
          convertToSimplified == other.convertToSimplified &&
          listEquals(blockRules, other.blockRules);

  @override
  int get hashCode => Object.hash(
        enabled,
        opacity,
        durationSeconds,
        fontSize,
        area,
        hideTop,
        hideBottom,
        hideScroll,
        hideColor,
        timeOffsetSeconds,
        colorBySource,
        convertToSimplified,
        Object.hashAll(blockRules),
      );
}
