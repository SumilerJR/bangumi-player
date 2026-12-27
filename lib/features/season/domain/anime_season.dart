/// 日本电视动画季度（クール / Cour）与每日放送领域模型。
///
/// 该层仅依赖 Dart 标准库，不引入网络客户端、数据库或 UI 组件，
/// 确保季度窗口推算、边界先行首播策略与筛选规则具备确定性与可测试性。
enum AnimeCour {
  winter(
    indexInYear: 0,
    month: 1,
    shortLabel: '冬',
    monthLabel: '1月',
    fullLabel: '1月冬番',
  ),
  spring(
    indexInYear: 1,
    month: 4,
    shortLabel: '春',
    monthLabel: '4月',
    fullLabel: '4月春番',
  ),
  summer(
    indexInYear: 2,
    month: 7,
    shortLabel: '夏',
    monthLabel: '7月',
    fullLabel: '7月夏番',
  ),
  autumn(
    indexInYear: 3,
    month: 10,
    shortLabel: '秋',
    monthLabel: '10月',
    fullLabel: '10月秋番',
  );

  const AnimeCour({
    required this.indexInYear,
    required this.month,
    required this.shortLabel,
    required this.monthLabel,
    required this.fullLabel,
  });

  final int indexInYear;
  final int month;
  final String shortLabel;
  final String monthLabel;
  final String fullLabel;

  static AnimeCour fromMonth(int month) {
    if (month <= 3) return AnimeCour.winter;
    if (month <= 6) return AnimeCour.spring;
    if (month <= 9) return AnimeCour.summer;
    return AnimeCour.autumn;
  }
}

/// 动画季度值对象（年份 + 1/4/7/10 四季）。
class AnimeSeason implements Comparable<AnimeSeason> {
  const AnimeSeason({required this.year, required this.cour});

  /// 公开季度索引支持的起始年份。
  static const int minYear = 1970;

  final int year;
  final AnimeCour cour;

  factory AnimeSeason.fromDate(DateTime date) {
    final clampedYear = date.year < minYear ? minYear : date.year;
    return AnimeSeason(
      year: clampedYear,
      cour: AnimeCour.fromMonth(date.month),
    );
  }

  /// 允许预先浏览至下一年已定档的新番季度。
  static int maxYearFor(DateTime now) => now.year + 1;

  String get label => '$year 年 ${cour.fullLabel}';

  String get compactLabel => '$year · ${cour.monthLabel}${cour.shortLabel}';

  bool canGoPrevious({int minSupportedYear = minYear}) {
    return year > minSupportedYear ||
        (year == minSupportedYear && cour != AnimeCour.winter);
  }

  bool canGoNext({required int maxSupportedYear}) {
    return year < maxSupportedYear ||
        (year == maxSupportedYear && cour != AnimeCour.autumn);
  }

  AnimeSeason previous({int minSupportedYear = minYear}) {
    if (!canGoPrevious(minSupportedYear: minSupportedYear)) return this;
    return switch (cour) {
      AnimeCour.winter => AnimeSeason(year: year - 1, cour: AnimeCour.autumn),
      AnimeCour.spring => AnimeSeason(year: year, cour: AnimeCour.winter),
      AnimeCour.summer => AnimeSeason(year: year, cour: AnimeCour.spring),
      AnimeCour.autumn => AnimeSeason(year: year, cour: AnimeCour.summer),
    };
  }

  AnimeSeason next({required int maxSupportedYear}) {
    if (!canGoNext(maxSupportedYear: maxSupportedYear)) return this;
    return switch (cour) {
      AnimeCour.winter => AnimeSeason(year: year, cour: AnimeCour.spring),
      AnimeCour.spring => AnimeSeason(year: year, cour: AnimeCour.summer),
      AnimeCour.summer => AnimeSeason(year: year, cour: AnimeCour.autumn),
      AnimeCour.autumn => AnimeSeason(year: year + 1, cour: AnimeCour.winter),
    };
  }

  /// 计算季度首播日期左闭右开区间 `[startInclusive, endExclusive)`（`YYYY-MM-DD`）。
  ///
  /// - `includeEarlyPremieres = false`：严格按自然季度切分（如春番 `04-01 ~ 07-01`）。
  /// - `includeEarlyPremieres = true`：兼容日本电视台换季惯例，将窗口整体前移至
  ///   前一季度末月 `25` 日（如春番 `03-25 ~ 06-25`），既能完整纳入 3 月底/9 月底等
  ///   先行首播新番，又保证相邻四个季度区间严丝合缝、无重复无遗漏。
  (String startInclusive, String endExclusive) airDateBounds({
    bool includeEarlyPremieres = true,
  }) {
    String y4(int y) => y.toString().padLeft(4, '0');
    if (includeEarlyPremieres) {
      return switch (cour) {
        AnimeCour.winter => ('${y4(year - 1)}-12-25', '${y4(year)}-03-25'),
        AnimeCour.spring => ('${y4(year)}-03-25', '${y4(year)}-06-25'),
        AnimeCour.summer => ('${y4(year)}-06-25', '${y4(year)}-09-25'),
        AnimeCour.autumn => ('${y4(year)}-09-25', '${y4(year)}-12-25'),
      };
    }
    return switch (cour) {
      AnimeCour.winter => ('${y4(year)}-01-01', '${y4(year)}-04-01'),
      AnimeCour.spring => ('${y4(year)}-04-01', '${y4(year)}-07-01'),
      AnimeCour.summer => ('${y4(year)}-07-01', '${y4(year)}-10-01'),
      AnimeCour.autumn => ('${y4(year)}-10-01', '${y4(year + 1)}-01-01'),
    };
  }

  List<String> toBangumiAirDateFilter({bool includeEarlyPremieres = true}) {
    final (start, end) = airDateBounds(
      includeEarlyPremieres: includeEarlyPremieres,
    );
    return ['>=$start', '<$end'];
  }

  @override
  int compareTo(AnimeSeason other) {
    final byYear = year.compareTo(other.year);
    if (byYear != 0) return byYear;
    return cour.indexInYear.compareTo(other.cour.indexInYear);
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is AnimeSeason && other.year == year && other.cour == cour);

  @override
  int get hashCode => Object.hash(year, cour);

  @override
  String toString() => 'AnimeSeason($year, ${cour.name})';
}

enum SeasonBrowseMode {
  calendar('每日放送'),
  archive('季度索引');

  const SeasonBrowseMode(this.label);
  final String label;
}

enum SeasonSortOrder {
  heat(apiValue: 'heat', label: '追番热度'),
  rank(apiValue: 'rank', label: '综合排名'),
  score(apiValue: 'score', label: '大众评分');

  const SeasonSortOrder({required this.apiValue, required this.label});

  final String apiValue;
  final String label;

  /// 对本地番剧列表（如每日放送结果）按当前排序方式执行稳定排序。
  List<SeasonalAnimeItem> sortItems(List<SeasonalAnimeItem> items) {
    if (items.length <= 1) return List<SeasonalAnimeItem>.of(items);
    final copy = List<SeasonalAnimeItem>.of(items);
    copy.sort((a, b) {
      switch (this) {
        case SeasonSortOrder.heat:
          final byDoing = b.doingCount.compareTo(a.doingCount);
          if (byDoing != 0) return byDoing;
          final byRating = b.ratingTotal.compareTo(a.ratingTotal);
          if (byRating != 0) return byRating;
          return (b.score ?? -1.0).compareTo(a.score ?? -1.0);
        case SeasonSortOrder.rank:
          final ra = (a.rank != null && a.rank! > 0) ? a.rank! : 1 << 30;
          final rb = (b.rank != null && b.rank! > 0) ? b.rank! : 1 << 30;
          final byRank = ra.compareTo(rb);
          if (byRank != 0) return byRank;
          final byScore = (b.score ?? -1.0).compareTo(a.score ?? -1.0);
          if (byScore != 0) return byScore;
          return b.doingCount.compareTo(a.doingCount);
        case SeasonSortOrder.score:
          final sa = a.score ?? -1.0;
          final sb = b.score ?? -1.0;
          final byScore = sb.compareTo(sa);
          if (byScore != 0) return byScore;
          final byRating = b.ratingTotal.compareTo(a.ratingTotal);
          if (byRating != 0) return byRating;
          return b.doingCount.compareTo(a.doingCount);
      }
    });
    return copy;
  }
}

enum SeasonMediaFormat {
  all(label: '全部', metaTag: null),
  tv(label: 'TV', metaTag: 'TV'),
  web(label: 'WEB', metaTag: 'WEB'),
  movie(label: '剧场版', metaTag: '剧场版'),
  ova(label: 'OVA', metaTag: 'OVA');

  const SeasonMediaFormat({required this.label, required this.metaTag});

  final String label;
  final String? metaTag;
}

/// 按用户个人收藏状态（在看 / 想看 / 看过 / 搁置 / 抛弃 / 未收藏）过滤新番卡片。
enum SeasonCollectionFilter {
  all(label: '全部状态', collectionType: null),
  doing(label: '在看', collectionType: 3),
  wish(label: '想看', collectionType: 1),
  collect(label: '看过', collectionType: 2),
  onHold(label: '搁置', collectionType: 4),
  dropped(label: '抛弃', collectionType: 5),
  uncollected(label: '未收藏', collectionType: 0);

  const SeasonCollectionFilter({
    required this.label,
    required this.collectionType,
  });

  final String label;

  /// `null` = 全部；`0` = 未收藏；`1..5` = 对应 Bangumi 收藏类型。
  final int? collectionType;

  bool matches(int? actualType) {
    if (collectionType == null) return true;
    if (collectionType == 0) return actualType == null || actualType <= 0;
    return actualType == collectionType;
  }
}

/// 统一承载「每日放送」与「季度索引」卡片所需元数据的只读实体。
class SeasonalAnimeItem {
  const SeasonalAnimeItem({
    required this.subjectId,
    required this.title,
    this.originalTitle = '',
    this.coverUrl,
    this.summary = '',
    this.airDate,
    this.airWeekday,
    this.platform,
    this.totalEpisodes = 0,
    this.score,
    this.ratingTotal = 0,
    this.rank,
    this.doingCount = 0,
    this.wishCount = 0,
    this.collectCount = 0,
    this.tags = const [],
  });

  final int subjectId;
  final String title;
  final String originalTitle;
  final String? coverUrl;
  final String summary;
  final String? airDate;

  /// `1..7` 对应周一至周日。
  final int? airWeekday;
  final String? platform;
  final int totalEpisodes;
  final double? score;
  final int ratingTotal;
  final int? rank;
  final int doingCount;
  final int wishCount;
  final int collectCount;
  final List<String> tags;

  bool matchesKeyword(String rawKeyword) {
    final needle = rawKeyword.trim().toLowerCase();
    if (needle.isEmpty) return true;
    if (title.toLowerCase().contains(needle)) return true;
    if (originalTitle.toLowerCase().contains(needle)) return true;
    for (final tag in tags) {
      if (tag.toLowerCase().contains(needle)) return true;
    }
    return false;
  }
}

/// 单日放送分组（周一 `1` ～ 周日 `7`）。
class WeekdayBroadcastGroup {
  const WeekdayBroadcastGroup({
    required this.weekday,
    required this.items,
  }) : assert(weekday >= 1 && weekday <= 7);

  final int weekday;
  final List<SeasonalAnimeItem> items;

  String get cnShort => switch (weekday) {
        1 => '周一',
        2 => '周二',
        3 => '周三',
        4 => '周四',
        5 => '周五',
        6 => '周六',
        _ => '周日',
      };

  String get cnFull => switch (weekday) {
        1 => '星期一',
        2 => '星期二',
        3 => '星期三',
        4 => '星期四',
        5 => '星期五',
        6 => '星期六',
        _ => '星期日',
      };

  /// 使用规范日文星期表示（修正上游 `/calendar` 历史遗留的「月耀日」错字）。
  String get jaLabel => switch (weekday) {
        1 => '月曜',
        2 => '火曜',
        3 => '水曜',
        4 => '木曜',
        5 => '金曜',
        6 => '土曜',
        _ => '日曜',
      };
}

/// 当季整周每日放送时间表。
class DailyBroadcastSchedule {
  const DailyBroadcastSchedule({required this.days});

  final List<WeekdayBroadcastGroup> days;

  int get totalUniqueSubjects {
    final ids = <int>{};
    for (final day in days) {
      for (final item in day.items) {
        ids.add(item.subjectId);
      }
    }
    return ids.length;
  }

  WeekdayBroadcastGroup groupOf(int weekday) {
    for (final day in days) {
      if (day.weekday == weekday) return day;
    }
    return WeekdayBroadcastGroup(weekday: weekday.clamp(1, 7), items: const []);
  }

  /// `weekday == 0` 返回按周一至周日顺序去重后的整周番剧列表。
  List<SeasonalAnimeItem> itemsForWeekday(int weekday) {
    if (weekday >= 1 && weekday <= 7) {
      return groupOf(weekday).items;
    }
    final seen = <int>{};
    final merged = <SeasonalAnimeItem>[];
    for (final day in days) {
      for (final item in day.items) {
        if (seen.add(item.subjectId)) {
          merged.add(item);
        }
      }
    }
    return List.unmodifiable(merged);
  }
}

/// 季度归档检索参数值对象。
class SeasonArchiveQuery {
  const SeasonArchiveQuery({
    required this.season,
    this.sort = SeasonSortOrder.heat,
    this.format = SeasonMediaFormat.all,
    this.includeEarlyPremieres = true,
    this.keyword = '',
  });

  final AnimeSeason season;
  final SeasonSortOrder sort;
  final SeasonMediaFormat format;
  final bool includeEarlyPremieres;
  final String keyword;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is SeasonArchiveQuery &&
          other.season == season &&
          other.sort == sort &&
          other.format == format &&
          other.includeEarlyPremieres == includeEarlyPremieres &&
          other.keyword == keyword);

  @override
  int get hashCode =>
      Object.hash(season, sort, format, includeEarlyPremieres, keyword);
}

/// 季度归档单页检索结果。
class SeasonArchivePage {
  const SeasonArchivePage({
    required this.items,
    required this.total,
    required this.offset,
    required this.limit,
    required this.rawCount,
  });

  final List<SeasonalAnimeItem> items;
  final int total;
  final int offset;
  final int limit;

  /// 上游本页原始记录数（包含因字段缺失被过滤的记录），用于精确推进下一页 `offset`。
  final int rawCount;

  bool get hasMore {
    if (rawCount <= 0) return false;
    final nextOffset = offset + rawCount;
    if (total > 0) return nextOffset < total;
    return rawCount >= limit;
  }
}
