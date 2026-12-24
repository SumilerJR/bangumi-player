import '../../season/domain/anime_season.dart';

/// Bangumi 全局番剧检索排序方式（对应 `POST /v0/search/subjects` 的 `sort` 字段）。
enum AnimeSearchSort {
  match(apiValue: 'match', label: '相关度'),
  heat(apiValue: 'heat', label: '追番热度'),
  rank(apiValue: 'rank', label: '综合排名'),
  score(apiValue: 'score', label: '大众评分');

  const AnimeSearchSort({required this.apiValue, required this.label});

  final String apiValue;
  final String label;
}

/// 识别用户输入的纯 Bangumi 条目编号（如 `424883`）或官网条目链接
/// （如 `https://bgm.tv/subject/424883`、`bangumi.tv/subject/424883`、`chii.in/subject/424883`）。
int? parseDirectBangumiSubjectId(String input) {
  final trimmed = input.trim();
  if (trimmed.isEmpty) return null;

  // 纯数字 ID（允许可选前导 `#`）
  final pureDigits = RegExp(r'^#?(\d{1,9})$').firstMatch(trimmed);
  if (pureDigits != null) {
    final id = int.tryParse(pureDigits.group(1)!);
    return (id != null && id > 0) ? id : null;
  }

  // Bangumi 官网条目链接（支持 http/https 或省略协议）
  final urlMatch = RegExp(
    r'^(?:https?://)?(?:www\.)?(?:bgm\.tv|bangumi\.tv|chii\.in)/subject/(\d{1,9})(?:[/?#].*)?$',
    caseSensitive: false,
  ).firstMatch(trimmed);
  if (urlMatch != null) {
    final id = int.tryParse(urlMatch.group(1)!);
    return (id != null && id > 0) ? id : null;
  }

  return null;
}

/// 全局搜索查询参数值对象（影响后端请求参数的不可变切片）。
class AnimeSearchQuery {
  const AnimeSearchQuery({
    required this.keyword,
    this.sort = AnimeSearchSort.match,
    this.format = SeasonMediaFormat.all,
    this.year,
  });

  final String keyword;
  final AnimeSearchSort sort;
  final SeasonMediaFormat format;

  /// 可选年份筛选（如 `2024`）；为 `null` 时搜索全年代番剧。
  final int? year;

  bool get hasKeyword => keyword.trim().isNotEmpty;

  int? get directSubjectId => parseDirectBangumiSubjectId(keyword);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is AnimeSearchQuery &&
          other.keyword == keyword &&
          other.sort == sort &&
          other.format == format &&
          other.year == year);

  @override
  int get hashCode => Object.hash(keyword, sort, format, year);
}

/// 单页搜索结果响应模型。
class AnimeSearchPage {
  const AnimeSearchPage({
    required this.items,
    required this.total,
    required this.offset,
    required this.limit,
    required this.rawCount,
    this.isDirectSubjectLookup = false,
  });

  final List<SeasonalAnimeItem> items;
  final int total;
  final int offset;
  final int limit;
  final int rawCount;
  final bool isDirectSubjectLookup;

  bool get hasMore =>
      !isDirectSubjectLookup &&
      rawCount > 0 &&
      (total > 0 ? (offset + rawCount) < total : rawCount >= limit);
}
