import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../bangumi/domain/bangumi_models.dart';
import '../../season/data/bangumi_season_repository.dart';
import '../../season/domain/anime_season.dart';
import '../domain/anime_search_models.dart';

/// Bangumi 全局动画检索只读仓库契约。
abstract interface class AnimeSearchRepository {
  /// 分页检索动画条目，或按直达 ID/链接精确查询单条目。
  Future<AnimeSearchPage> searchSubjects(
    AnimeSearchQuery query, {
    int offset = 0,
    int limit = 24,
  });
}

/// 基于 Bangumi 公开匿名 API (`api.bgm.tv`) 的全局番剧搜索实现：
/// - 严格复用匿名 Dio 客户端，绝不附带用户的同步写令牌；
/// - 支持纯数字 ID 或 `bgm.tv/subject/<id>` 链接直达精准条目；
/// - 常规关键词走 `POST /v0/search/subjects`，默认限定 `type: [2]`（动画）并过滤 `nsfw: false`。
class BangumiSearchRepository implements AnimeSearchRepository {
  BangumiSearchRepository(
    this._publicDio, {
    this.apiMode = BangumiApiMode.v0,
  });

  final Dio _publicDio;
  final BangumiApiMode apiMode;

  static const int minPageSize = 1;
  static const int maxPageSize = 50;
  static const int maxOffset = 10000;

  @override
  Future<AnimeSearchPage> searchSubjects(
    AnimeSearchQuery query, {
    int offset = 0,
    int limit = 24,
  }) async {
    if (offset < 0 || offset > maxOffset) {
      throw RangeError.range(offset, 0, maxOffset, 'offset');
    }
    final safeLimit = limit.clamp(minPageSize, maxPageSize);

    // 1. 优先识别 Bangumi 条目编号或链接直达
    final directId = query.directSubjectId;
    if (directId != null) {
      return _lookupDirectSubject(directId);
    }

    // 2. 常规关键词搜索（禁止发送本机路径分隔符或控制字符）
    final sanitizedKeyword = BangumiSeasonRepository.sanitizeKeyword(
      query.keyword,
    );
    if (sanitizedKeyword.isEmpty) {
      return AnimeSearchPage(
        items: const [],
        total: 0,
        offset: 0,
        limit: safeLimit,
        rawCount: 0,
      );
    }

    final filter = <String, Object>{
      'type': const [2],
      'nsfw': false,
    };
    if (query.format.metaTag != null) {
      filter[apiMode.isP1 ? 'metaTags' : 'meta_tags'] = [query.format.metaTag!];
    }
    final year = query.year;
    if (year != null && year >= AnimeSeason.minYear) {
      if (apiMode.isP1) {
        // Next API p1 服务端 `filter.date` 目前恒返回空，改用官方年份标签 `tags: ["YYYY年"]` 筛选
        filter['tags'] = ['$year年'];
      } else {
        final y4 = year.toString().padLeft(4, '0');
        final nextY4 = (year + 1).toString().padLeft(4, '0');
        filter['air_date'] = ['>=$y4-01-01', '<$nextY4-01-01'];
      }
    }

    Future<AnimeSearchPage> send(Map<String, Object> activeFilter) async {
      final response = await _publicDio.post<Object?>(
        apiMode.isP1 ? '/p1/search/subjects' : '/v0/search/subjects',
        queryParameters: {
          'limit': safeLimit,
          'offset': offset,
        },
        data: {
          'keyword': sanitizedKeyword,
          'sort': query.sort.apiValue,
          'filter': activeFilter,
        },
      );

      final body = response.data;
      if (body is! Map || body['data'] is! List) {
        throw const FormatException('Bangumi 搜索结果返回格式异常');
      }

      final rows = body['data'] as List;
      if (rows.length > safeLimit) {
        throw const FormatException('Bangumi 搜索分页条数超出上限');
      }
      final rawTotal = body['total'];
      final total = rawTotal is int && rawTotal >= 0 ? rawTotal : rows.length;

      final parsedItems = <int, SeasonalAnimeItem>{};
      for (final row in rows) {
        final item = BangumiSeasonRepository.parseSearchSubjectItem(row);
        if (item != null) {
          parsedItems.putIfAbsent(item.subjectId, () => item);
        }
      }

      return AnimeSearchPage(
        items: List.unmodifiable(parsedItems.values),
        total: total,
        offset: offset,
        limit: safeLimit,
        rawCount: rows.length,
      );
    }

    final preferRanked = query.sort == AnimeSearchSort.rank ||
        query.sort == AnimeSearchSort.score;
    if (preferRanked) {
      final rankedPage = await send({
        ...filter,
        'rank': const ['>0'],
      });
      if (rankedPage.total > 0 || rankedPage.rawCount > 0) {
        return rankedPage;
      }
    }

    return send(filter);
  }

  Future<AnimeSearchPage> _lookupDirectSubject(int subjectId) async {
    try {
      final response = await _publicDio.get<Object?>(
        apiMode.isP1 ? '/p1/subjects/$subjectId' : '/v0/subjects/$subjectId',
      );
      final body = response.data;
      if (body is! Map) {
        throw const FormatException('Bangumi 条目返回格式异常');
      }
      final rawType = body['type'];
      if (rawType != null && rawType != 2) {
        throw const FormatException('该 Bangumi 条目不是动画分类（如书籍、音乐或游戏）');
      }
      final item = BangumiSeasonRepository.parseSearchSubjectItem(body);
      if (item == null) {
        return const AnimeSearchPage(
          items: [],
          total: 0,
          offset: 0,
          limit: 1,
          rawCount: 0,
          isDirectSubjectLookup: true,
        );
      }
      return AnimeSearchPage(
        items: List.unmodifiable([item]),
        total: 1,
        offset: 0,
        limit: 1,
        rawCount: 1,
        isDirectSubjectLookup: true,
      );
    } on DioException catch (e) {
      if (e.response?.statusCode == 404) {
        return const AnimeSearchPage(
          items: [],
          total: 0,
          offset: 0,
          limit: 1,
          rawCount: 0,
          isDirectSubjectLookup: true,
        );
      }
      rethrow;
    }
  }
}

/// 最近搜索历史轻量本地存储（异步读写应用支持目录 `search_history.json`，不触碰系统钥匙串）。
class SearchHistoryStore {
  SearchHistoryStore({
    Future<Directory> Function()? supportDirProvider,
  }) : _supportDirProvider =
            supportDirProvider ?? getApplicationSupportDirectory;

  static const int maxEntries = 12;
  final Future<Directory> Function() _supportDirProvider;

  Future<File> _file() async {
    final dir = await _supportDirProvider();
    if (!dir.existsSync()) {
      await dir.create(recursive: true);
    }
    return File(p.join(dir.path, 'search_history.json'));
  }

  Future<List<String>> load() async {
    try {
      final file = await _file();
      if (!file.existsSync()) return const [];
      final raw = await file.readAsString();
      if (raw.trim().isEmpty) return const [];
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      final unique = <String>[];
      for (final item in decoded) {
        if (item is String) {
          final text = item.trim();
          if (text.isNotEmpty && !unique.contains(text)) {
            unique.add(text);
          }
        }
        if (unique.length >= maxEntries) break;
      }
      return List.unmodifiable(unique);
    } catch (_) {
      return const [];
    }
  }

  Future<List<String>> add(String rawTerm) async {
    final term = rawTerm.trim();
    if (term.isEmpty) return load();
    final existing = await load();
    final next = <String>[
      term,
      for (final item in existing)
        if (item.toLowerCase() != term.toLowerCase()) item,
    ];
    final trimmed = next.take(maxEntries).toList(growable: false);
    await _save(trimmed);
    return trimmed;
  }

  Future<List<String>> remove(String term) async {
    final existing = await load();
    final next = existing
        .where((item) => item != term)
        .toList(growable: false);
    await _save(next);
    return next;
  }

  Future<void> clear() async {
    await _save(const []);
  }

  Future<void> _save(List<String> entries) async {
    try {
      final file = await _file();
      await file.writeAsString(jsonEncode(entries), flush: true);
    } catch (_) {}
  }
}
