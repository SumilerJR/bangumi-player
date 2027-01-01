import 'package:dio/dio.dart';

import '../../bangumi/domain/bangumi_models.dart';
import '../domain/anime_season.dart';

/// 新番放送与季度索引只读数据仓库契约。
abstract interface class SeasonRepository {
  /// 拉取当季周一至周日每日放送时间表（对应 `bgm.tv/calendar`）。
  Future<DailyBroadcastSchedule> fetchDailyCalendar();

  /// 分页检索指定年份与季度（1/4/7/10 月）的新番目录。
  Future<SeasonArchivePage> fetchSeasonArchive(
    SeasonArchiveQuery query, {
    int offset = 0,
    int limit = 24,
  });
}

/// 基于 Bangumi 公开匿名 API (`api.bgm.tv`) 的只读仓库实现。
///
/// 安全约束：
/// 1. 固定复用匿名客户端，不读取或附带用户的播放同步 PAT 令牌；
/// 2. 封面图片严格白名单校验 `lain.bgm.tv` 并强制升级 HTTPS；
/// 3. 检索关键词清洗控制字符与本地路径分隔符，防止误把本机路径外发。
class BangumiSeasonRepository implements SeasonRepository {
  BangumiSeasonRepository(
    this._publicDio, {
    this.apiMode = BangumiApiMode.v0,
  });

  final Dio _publicDio;
  final BangumiApiMode apiMode;

  static const int minPageSize = 1;
  static const int maxPageSize = 50;
  static const int maxOffset = 10000;

  @override
  Future<DailyBroadcastSchedule> fetchDailyCalendar() async {
    if (apiMode.isP1) {
      return _fetchDailyCalendarP1();
    }

    final response = await _publicDio.get<Object?>('/calendar');
    final body = response.data;
    if (body is! List) {
      throw const FormatException('Bangumi 每日放送返回格式异常');
    }

    final grouped = <int, Map<int, SeasonalAnimeItem>>{
      for (var day = 1; day <= 7; day++) day: <int, SeasonalAnimeItem>{},
    };

    for (final entry in body) {
      if (entry is! Map) continue;
      final weekdayMap = entry['weekday'];
      final rawWeekday = weekdayMap is Map ? weekdayMap['id'] : null;
      if (rawWeekday is! int || rawWeekday < 1 || rawWeekday > 7) continue;

      final items = entry['items'];
      if (items is! List) continue;

      final bucket = grouped[rawWeekday]!;
      for (final rawItem in items) {
        final parsed = _parseCalendarItem(rawItem, fallbackWeekday: rawWeekday);
        if (parsed != null) {
          bucket.putIfAbsent(parsed.subjectId, () => parsed);
        }
      }
    }

    return DailyBroadcastSchedule(
      days: List.unmodifiable([
        for (var day = 1; day <= 7; day++)
          WeekdayBroadcastGroup(
            weekday: day,
            items: List.unmodifiable(grouped[day]!.values),
          ),
      ]),
    );
  }

  Future<DailyBroadcastSchedule> _fetchDailyCalendarP1() async {
    final response = await _publicDio.get<Object?>('/p1/calendar');
    final body = response.data;
    if (body is! Map) {
      throw const FormatException('Bangumi 每日放送返回格式异常');
    }

    final grouped = <int, Map<int, SeasonalAnimeItem>>{
      for (var day = 1; day <= 7; day++) day: <int, SeasonalAnimeItem>{},
    };

    for (var day = 1; day <= 7; day++) {
      final rawList = body['$day'] ?? body[day];
      if (rawList is! List) continue;
      final bucket = grouped[day]!;
      for (final entry in rawList) {
        if (entry is! Map) continue;
        final subject = entry['subject'];
        final parsed = parseSearchSubjectItem(subject);
        if (parsed == null) continue;
        final watchers = _positiveInt(entry['watchers']) ?? 0;
        final enriched = SeasonalAnimeItem(
          subjectId: parsed.subjectId,
          title: parsed.title,
          originalTitle: parsed.originalTitle,
          coverUrl: parsed.coverUrl,
          summary: parsed.summary,
          airDate: parsed.airDate,
          airWeekday: day,
          platform: parsed.platform,
          totalEpisodes: parsed.totalEpisodes,
          score: parsed.score,
          ratingTotal: parsed.ratingTotal,
          rank: parsed.rank,
          doingCount: watchers > 0 ? watchers : parsed.doingCount,
          wishCount: parsed.wishCount,
          collectCount: parsed.collectCount,
          tags: parsed.tags,
        );
        bucket.putIfAbsent(enriched.subjectId, () => enriched);
      }
    }

    return DailyBroadcastSchedule(
      days: List.unmodifiable([
        for (var day = 1; day <= 7; day++)
          WeekdayBroadcastGroup(
            weekday: day,
            items: List.unmodifiable(grouped[day]!.values),
          ),
      ]),
    );
  }

  @override
  Future<SeasonArchivePage> fetchSeasonArchive(
    SeasonArchiveQuery query, {
    int offset = 0,
    int limit = 24,
  }) async {
    if (offset < 0 || offset > maxOffset) {
      throw RangeError.range(offset, 0, maxOffset, 'offset');
    }
    final safeLimit = limit.clamp(minPageSize, maxPageSize);
    final sanitizedKeyword = sanitizeKeyword(query.keyword);

    if (apiMode.isP1) {
      return _fetchSeasonArchiveP1(
        query,
        sanitizedKeyword: sanitizedKeyword,
        offset: offset,
        safeLimit: safeLimit,
      );
    }

    final dateFilter = query.season.toBangumiAirDateFilter(
      includeEarlyPremieres: query.includeEarlyPremieres,
    );
    final filter = <String, Object>{
      'type': const [2],
      'air_date': dateFilter,
      'nsfw': false,
    };
    if (query.format.metaTag != null) {
      filter['meta_tags'] = [query.format.metaTag!];
    }

    return _postSeasonSearch(
      path: '/v0/search/subjects',
      sanitizedKeyword: sanitizedKeyword,
      sort: query.sort,
      baseFilter: filter,
      offset: offset,
      safeLimit: safeLimit,
    );
  }

  /// Next API (`p1`) 季度索引：
  /// - 无关键词时走专用浏览接口 `GET /p1/subjects?type=2&year=&month=&cat=&sort=&page=`
  ///   （避开 `POST /p1/search/subjects` 服务端 `filter.date` 返回空的缺陷）；
  /// - 有季度内关键词时走 `POST /p1/search/subjects` 并通过 `tags: ["YYYY年M月"]` 过滤季度。
  Future<SeasonArchivePage> _fetchSeasonArchiveP1(
    SeasonArchiveQuery query, {
    required String sanitizedKeyword,
    required int offset,
    required int safeLimit,
  }) async {
    if (sanitizedKeyword.isEmpty) {
      const browsePageSize = 24;
      final page = (offset ~/ browsePageSize) + 1;
      final sort = switch (query.sort) {
        SeasonSortOrder.heat => 'trends',
        SeasonSortOrder.rank || SeasonSortOrder.score => 'rank',
      };
      final cat = switch (query.format) {
        SeasonMediaFormat.all => null,
        SeasonMediaFormat.tv => 1,
        SeasonMediaFormat.ova => 2,
        SeasonMediaFormat.movie => 3,
        SeasonMediaFormat.web => 5,
      };

      final response = await _publicDio.get<Object?>(
        '/p1/subjects',
        queryParameters: <String, Object>{
          'type': 2,
          'sort': sort,
          'year': query.season.year,
          'month': query.season.cour.month,
          'page': page,
          'cat': ?cat,
        },
      );

      final body = response.data;
      if (body is! Map || body['data'] is! List) {
        throw const FormatException('Bangumi 季度番剧索引返回格式异常');
      }
      final rows = body['data'] as List;
      final rawTotalPages = body['total'];
      final totalPages =
          rawTotalPages is int && rawTotalPages > 0 ? rawTotalPages : 1;
      final resolvedTotal = page >= totalPages
          ? offset + rows.length
          : totalPages * browsePageSize;

      final parsedItems = <int, SeasonalAnimeItem>{};
      for (final row in rows) {
        final item = parseSearchSubjectItem(row);
        if (item != null) {
          parsedItems.putIfAbsent(item.subjectId, () => item);
        }
      }

      return SeasonArchivePage(
        items: List.unmodifiable(parsedItems.values),
        total: resolvedTotal,
        offset: offset,
        limit: browsePageSize,
        rawCount: rows.length,
      );
    }

    final filter = <String, Object>{
      'type': const [2],
      'tags': ['${query.season.year}年${query.season.cour.month}月'],
      'nsfw': false,
    };
    if (query.format.metaTag != null) {
      filter['metaTags'] = [query.format.metaTag!];
    }

    return _postSeasonSearch(
      path: '/p1/search/subjects',
      sanitizedKeyword: sanitizedKeyword,
      sort: query.sort,
      baseFilter: filter,
      offset: offset,
      safeLimit: safeLimit,
    );
  }

  /// Bangumi 搜索接口对未上榜条目以 `rank = 0` 升序排在最前，且 `sort=score` 不卡最低评分人数；
  /// 在按排名或评分排序时附加 `filter.rank: [">0"]` 屏蔽未上榜噪点，并在全季尚无上榜条目时回退。
  static bool _shouldPreferRankedFilter(SeasonSortOrder sort) =>
      sort == SeasonSortOrder.rank || sort == SeasonSortOrder.score;

  Future<SeasonArchivePage> _postSeasonSearch({
    required String path,
    required String sanitizedKeyword,
    required SeasonSortOrder sort,
    required Map<String, Object> baseFilter,
    required int offset,
    required int safeLimit,
  }) async {
    Future<SeasonArchivePage> send(Map<String, Object> filter) async {
      final response = await _publicDio.post<Object?>(
        path,
        queryParameters: {
          'limit': safeLimit,
          'offset': offset,
        },
        data: {
          'keyword': sanitizedKeyword,
          'sort': sort.apiValue,
          'filter': filter,
        },
      );

      final body = response.data;
      if (body is! Map || body['data'] is! List) {
        throw const FormatException('Bangumi 季度番剧索引返回格式异常');
      }
      final rows = body['data'] as List;
      if (rows.length > safeLimit) {
        throw const FormatException('Bangumi 季度分页条数超出上限');
      }
      final rawTotal = body['total'];
      final total = rawTotal is int && rawTotal >= 0 ? rawTotal : rows.length;

      final parsedItems = <int, SeasonalAnimeItem>{};
      for (final row in rows) {
        final item = parseSearchSubjectItem(row);
        if (item != null) {
          parsedItems.putIfAbsent(item.subjectId, () => item);
        }
      }

      return SeasonArchivePage(
        items: List.unmodifiable(parsedItems.values),
        total: total,
        offset: offset,
        limit: safeLimit,
        rawCount: rows.length,
      );
    }

    if (_shouldPreferRankedFilter(sort)) {
      final rankedPage = await send({
        ...baseFilter,
        'rank': const ['>0'],
      });
      if (rankedPage.total > 0 || rankedPage.rawCount > 0) {
        return rankedPage;
      }
    }

    return send(baseFilter);
  }

  /// 过滤控制字符与磁盘路径分隔符，限制最大检索词长度。
  static String sanitizeKeyword(String input) {
    final cleaned = input
        .replaceAll(RegExp(r'[\x00-\x1F\x7F]'), ' ')
        .trim();
    if (cleaned.isEmpty) return '';
    if (cleaned.contains('/') || cleaned.contains(r'\')) {
      throw const FormatException('请输入番剧关键词，不要粘贴文件路径');
    }
    return cleaned.length > 80 ? cleaned.substring(0, 80) : cleaned;
  }

  static SeasonalAnimeItem? _parseCalendarItem(
    Object? raw, {
    required int fallbackWeekday,
  }) {
    if (raw is! Map) return null;
    final type = raw['type'];
    if (type != null && type != 2) return null;

    final id = _positiveInt(raw['id']);
    if (id == null) return null;

    final nameCn = _cleanText(raw['name_cn']);
    final name = _cleanText(raw['name']);
    if (nameCn.isEmpty && name.isEmpty) return null;

    final ratingMap = raw['rating'];
    final score = ratingMap is Map ? _validScore(ratingMap['score']) : null;
    final ratingTotal =
        ratingMap is Map ? (_positiveInt(ratingMap['total']) ?? 0) : 0;
    final rank = _positiveInt(raw['rank']) ??
        (ratingMap is Map ? _positiveInt(ratingMap['rank']) : null);

    final collectionMap = raw['collection'];
    final doing =
        collectionMap is Map ? (_positiveInt(collectionMap['doing']) ?? 0) : 0;
    final wish =
        collectionMap is Map ? (_positiveInt(collectionMap['wish']) ?? 0) : 0;
    final collect = collectionMap is Map
        ? (_positiveInt(collectionMap['collect']) ?? 0)
        : 0;

    final rawAirWeekday = _positiveInt(raw['air_weekday']);
    final airWeekday =
        (rawAirWeekday != null && rawAirWeekday >= 1 && rawAirWeekday <= 7)
            ? rawAirWeekday
            : fallbackWeekday;

    return SeasonalAnimeItem(
      subjectId: id,
      title: nameCn.isNotEmpty ? nameCn : name,
      originalTitle: name,
      coverUrl: sanitizeCoverUrl(raw['images']),
      summary: _cleanText(raw['summary']),
      airDate: _validIsoDate(raw['air_date']) ?? _validIsoDate(raw['date']),
      airWeekday: airWeekday,
      totalEpisodes: _positiveInt(raw['eps']) ?? 0,
      score: score,
      ratingTotal: ratingTotal,
      rank: rank,
      doingCount: doing,
      wishCount: wish,
      collectCount: collect,
    );
  }

  /// 将 Bangumi `/v0/search/subjects`、`/v0/subjects/{id}` 或 Next API `p1` 动画条目解析为统一海报卡片实体。
  static SeasonalAnimeItem? parseSearchSubjectItem(Object? raw) {
    if (raw is! Map) return null;
    final type = raw['type'];
    if (type != null && type != 2) return null;

    final id = _positiveInt(raw['id']);
    if (id == null) return null;

    final nameCn = _cleanText(raw['name_cn'] ?? raw['nameCN']);
    final name = _cleanText(raw['name']);
    if (nameCn.isEmpty && name.isEmpty) return null;

    final ratingMap = raw['rating'];
    final score = ratingMap is Map ? _validScore(ratingMap['score']) : null;
    final ratingTotal =
        ratingMap is Map ? (_positiveInt(ratingMap['total']) ?? 0) : 0;
    final rank = ratingMap is Map
        ? _positiveInt(ratingMap['rank'])
        : _positiveInt(raw['rank']);

    final collectionMap = raw['collection'];
    final doing = collectionMap is Map
        ? (_positiveInt(collectionMap['doing'] ?? collectionMap['3']) ?? 0)
        : 0;
    final wish = collectionMap is Map
        ? (_positiveInt(collectionMap['wish'] ?? collectionMap['1']) ?? 0)
        : 0;
    final collect = collectionMap is Map
        ? (_positiveInt(collectionMap['collect'] ?? collectionMap['2']) ?? 0)
        : 0;

    final infoText = _cleanText(raw['info']);
    final eps = _positiveInt(raw['eps']) ??
        _positiveInt(raw['total_episodes']) ??
        _extractEpsFromInfo(infoText) ??
        0;
    final rawPlatform = raw['platform'];
    final platform = rawPlatform is String
        ? _cleanText(rawPlatform)
        : (rawPlatform is Map
            ? _cleanText(rawPlatform['typeCN'] ?? rawPlatform['type'])
            : '');
    final airtime = raw['airtime'];
    final airDate = _validIsoDate(raw['date']) ??
        _validIsoDate(raw['air_date']) ??
        (airtime is Map ? _validIsoDate(airtime['date']) : null) ??
        _extractIsoDateFromInfo(infoText);
    final parsedDate = airDate != null ? DateTime.tryParse(airDate) : null;

    return SeasonalAnimeItem(
      subjectId: id,
      title: nameCn.isNotEmpty ? nameCn : name,
      originalTitle: name,
      coverUrl: BangumiCoverUrl.fromImages(
        raw['images'],
        fallbackSingleUrl: raw['image'],
      ),
      summary: _cleanText(raw['summary']),
      airDate: airDate,
      airWeekday: parsedDate?.weekday,
      platform: platform.isEmpty ? null : platform,
      totalEpisodes: eps,
      score: score,
      ratingTotal: ratingTotal,
      rank: rank,
      doingCount: doing,
      wishCount: wish,
      collectCount: collect,
      tags: _extractConciseTags(
        metaTags: raw['meta_tags'] ?? raw['metaTags'],
        tags: raw['tags'],
        platform: platform,
      ),
    );
  }

  static int? _extractEpsFromInfo(String info) {
    if (info.isEmpty) return null;
    final m = RegExp(r'(?:^|\s|/)(\d{1,4})\s*话').firstMatch(info);
    if (m == null) return null;
    return _positiveInt(int.tryParse(m.group(1)!));
  }

  static String? _extractIsoDateFromInfo(String info) {
    if (info.isEmpty) return null;
    final iso = RegExp(r'\b(\d{4}-\d{2}-\d{2})\b').firstMatch(info);
    if (iso != null) return _validIsoDate(iso.group(1));
    final cn = RegExp(r'(\d{4})年(\d{1,2})月(\d{1,2})日').firstMatch(info);
    if (cn == null) return null;
    final y = cn.group(1)!;
    final m = cn.group(2)!.padLeft(2, '0');
    final d = cn.group(3)!.padLeft(2, '0');
    return _validIsoDate('$y-$m-$d');
  }

  static List<String> _extractConciseTags({
    required Object? metaTags,
    required Object? tags,
    required String platform,
  }) {
    final collected = <String>[];
    final skip = <String>{
      if (platform.isNotEmpty) platform.toLowerCase(),
      '日本',
    };

    void addCandidate(Object? value) {
      if (collected.length >= 3) return;
      final text = _cleanText(value);
      if (text.isEmpty || text.length > 10) return;
      if (skip.contains(text.toLowerCase())) return;
      // 跳过纯年份月份标签（如 "2024年4月"、"2024"），避免与季度卡片日期重复。
      if (RegExp(r'^\d{4}(?:年\d{1,2}月?)?$').hasMatch(text)) return;
      if (!collected.contains(text)) {
        collected.add(text);
      }
    }

    if (metaTags is List) {
      for (final item in metaTags) {
        addCandidate(item);
      }
    }
    if (collected.length < 3 && tags is List) {
      for (final item in tags) {
        if (item is Map) addCandidate(item['name']);
      }
    }
    return List.unmodifiable(collected);
  }

  /// 仅放行 `lain.bgm.tv` 官方图床封面，统一优先取 `large` 高清原图并升级为 HTTPS。
  static String? sanitizeCoverUrl(Object? images) =>
      BangumiCoverUrl.fromImages(images);

  static String _cleanText(Object? value) =>
      value is String ? value.trim() : '';

  static int? _positiveInt(Object? value) {
    if (value is int && value > 0) return value;
    if (value is num && value > 0 && value == value.roundToDouble()) {
      return value.toInt();
    }
    return null;
  }

  static double? _validScore(Object? value) {
    if (value is num && value > 0 && value <= 10) {
      return value.toDouble();
    }
    return null;
  }

  static String? _validIsoDate(Object? value) {
    final text = _cleanText(value);
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(text)) return null;
    return DateTime.tryParse(text) != null ? text : null;
  }
}
