enum DanmakuMode {
  scroll,
  bottom,
  top,
}

class DanmakuComment {
  const DanmakuComment({
    required this.timeSeconds,
    required this.mode,
    required this.colorValue,
    required this.userId,
    required this.text,
  });

  final double timeSeconds;
  final DanmakuMode mode;

  /// ARGB 32-bit integer (`0xFF000000 | decimalRgb`).
  final int colorValue;
  final String userId;
  final String text;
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
  });

  final bool enabled;
  final double opacity;
  final double durationSeconds;
  final double fontSize;
  final double area;
  final bool hideTop;
  final bool hideBottom;
  final bool hideScroll;

  DanmakuDisplayConfig copyWith({
    bool? enabled,
    double? opacity,
    double? durationSeconds,
    double? fontSize,
    double? area,
    bool? hideTop,
    bool? hideBottom,
    bool? hideScroll,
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
    );
  }
}
