import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/network/dio_client.dart';
import '../../settings/data/settings_repository.dart';
import '../../settings/presentation/settings_controller.dart';
import '../domain/bangumi_models.dart';

/// 公开收藏、作品和剧集查询共用匿名连接，随全局 API 模式切换 `api.bgm.tv` / `next.bgm.tv`。
final publicBangumiDioProvider = Provider<Dio>((ref) {
  final apiMode = ref.watch(bangumiApiModeProvider);
  final client = Dio(
    BaseOptions(
      baseUrl: apiMode.isP1
          ? AppConstants.bangumiNextBaseUrl
          : AppConstants.bangumiBaseUrl,
      connectTimeout: const Duration(seconds: 10),
      receiveTimeout: const Duration(seconds: 15),
      headers: const {
        'Accept': 'application/json',
        'User-Agent': AppConstants.bangumiUserAgent,
      },
    ),
  );
  ref.onDispose(() => client.close(force: true));
  return client;
});

class BangumiApiService {
  BangumiApiService(
    this._dio, {
    this.apiMode = BangumiApiMode.v0,
  });

  final Dio _dio;
  final BangumiApiMode apiMode;

  Future<BangumiUser> getMe() async {
    final response = await _dio.get<Map<String, dynamic>>(
      apiMode.isP1 ? '/p1/me' : '/v0/me',
    );
    return BangumiUser.fromJson(response.data ?? const <String, dynamic>{});
  }

  Future<BangumiSubject> getSubject(int subjectId) async {
    final response = await _dio.get<Map<String, dynamic>>(
      apiMode.isP1 ? '/p1/subjects/$subjectId' : '/v0/subjects/$subjectId',
    );
    return BangumiSubject.fromJson(response.data ?? const <String, dynamic>{});
  }

  /// 只接受清洗后的作品名，避免把磁盘路径作为关键词发给服务端。
  Future<List<BangumiSubject>> searchAnime(String input) async {
    final keyword = input.trim();
    if (keyword.isEmpty ||
        keyword.length > 120 ||
        RegExp(r'[\\/\x00-\x1F]').hasMatch(keyword)) {
      throw const FormatException('请输入作品名，不要输入路径');
    }
    final response = await _dio.post<Map<String, dynamic>>(
      apiMode.isP1 ? '/p1/search/subjects' : '/v0/search/subjects',
      queryParameters: {'limit': 12},
      data: {
        'keyword': keyword,
        'filter': {
          'type': [2],
        },
      },
    );
    final rows = response.data?['data'];
    if (rows is! List) throw const FormatException('Bangumi 搜索结果异常');
    final choices = <int, BangumiSubject>{};
    for (final row in rows.whereType<Map<String, dynamic>>()) {
      if (row['type'] != 2 || row['id'] is! int) continue;
      final subject = BangumiSubject.fromJson(row);
      if (subject.id > 0 && subject.displayTitle.trim().isNotEmpty) {
        choices[subject.id] = subject;
      }
    }
    return choices.values.toList();
  }

  Future<List<BangumiEpisode>> getMainEpisodes(int subjectId) {
    return _getEpisodesByType(subjectId, type: 0);
  }

  /// 获取条目的 SP / 特别篇剧集列表（`type = 1`，用于手动绑定 OVA / SP 特典）。
  Future<List<BangumiEpisode>> getSpecialEpisodes(int subjectId) {
    return _getEpisodesByType(subjectId, type: 1);
  }

  /// 一次性分页拉取条目全部章节（不限 `type`，同时涵盖正片与 SP，单次拉取替代两次请求）。
  Future<List<BangumiEpisode>> getAllEpisodes(int subjectId) {
    return _getEpisodesByType(subjectId, type: null);
  }

  Future<List<BangumiEpisode>> _getEpisodesByType(
    int subjectId, {
    required int? type,
  }) async {
    if (subjectId <= 0) throw ArgumentError('无效的番剧编号');
    final episodes = <BangumiEpisode>[];
    var offset = 0;
    const limit = 100;

    while (true) {
      final response = await _dio.get<Map<String, dynamic>>(
        apiMode.isP1 ? '/p1/subjects/$subjectId/episodes' : '/v0/episodes',
        queryParameters: <String, dynamic>{
          if (!apiMode.isP1) 'subject_id': subjectId,
          'type': ?type,
          'limit': limit,
          'offset': offset,
        },
      );
      final data = response.data ?? const <String, dynamic>{};
      final rawList = data['data'];
      if (rawList is! List ||
          rawList.length > limit ||
          (data['offset'] != null && data['offset'] != offset) ||
          offset >= 100000) {
        throw const FormatException('Bangumi 剧集分页异常');
      }
      final batch = rawList
          .whereType<Map<String, dynamic>>()
          .where(
            (r) =>
                r['id'] is int &&
                (type == null ? r['type'] is int : r['type'] == type) &&
                (r['subject_id'] ?? r['subjectID']) == subjectId &&
                r['sort'] is num,
          )
          .map(BangumiEpisode.fromJson)
          .where((ep) => ep.id > 0 && ep.sort.isFinite && ep.sort >= 0)
          .toList();
      episodes.addAll(batch);

      final total = data['total'];
      offset += rawList.length;
      if (rawList.isEmpty ||
          (total is int ? offset >= total : rawList.length < limit)) {
        break;
      }
    }

    return episodes;
  }

  /// Reads the user's current collection type for [subjectId] from Bangumi.
  /// Returns `null` if the subject is not in the user's Bangumi collection.
  Future<int?> getUserSubjectCollectionType({
    required String username,
    required int subjectId,
  }) async {
    try {
      if (apiMode.isP1) {
        final response = await _dio.get<Map<String, dynamic>>(
          '/p1/subjects/$subjectId',
        );
        final interest = response.data?['interest'];
        if (interest is Map) {
          return (interest['type'] as num?)?.toInt();
        }
        return null;
      }
      final response = await _dio.get<Map<String, dynamic>>(
        '/v0/users/$username/collections/$subjectId',
      );
      return (response.data?['type'] as num?)?.toInt();
    } on DioException catch (e) {
      if (e.response?.statusCode == 404) {
        return null;
      }
      rethrow;
    }
  }

  /// Marks a single episode as watched (`type = 2`).
  ///
  /// By design ("read-heavy, write-minimal"), this is the ONLY write operation
  /// invoked against Bangumi; subject collection status is never modified here.
  Future<void> markEpisodeWatched(int episodeId) async {
    if (apiMode.isP1) {
      await _dio.patch<void>(
        '/p1/collections/episodes/$episodeId',
        data: const <String, dynamic>{'type': 2},
      );
      return;
    }
    await _dio.put<void>(
      '/v0/users/-/collections/-/episodes/$episodeId',
      data: const <String, dynamic>{'type': 2},
    );
  }
}

final bangumiDioProvider = Provider<Dio>((ref) {
  final settingsRepo = ref.watch(settingsRepositoryProvider);
  final apiMode = ref.watch(bangumiApiModeProvider);
  final client = DioClientFactory.createBangumiClient(
    tokenLoader: settingsRepo.loadBangumiToken,
    baseUrl: apiMode.isP1
        ? AppConstants.bangumiNextBaseUrl
        : AppConstants.bangumiBaseUrl,
  );
  ref.onDispose(() => client.close(force: true));
  return client;
});

final bangumiApiServiceProvider = Provider<BangumiApiService>((ref) {
  return BangumiApiService(
    ref.watch(bangumiDioProvider),
    apiMode: ref.watch(bangumiApiModeProvider),
  );
});

/// 进程内共享的 Bangumi PAT 用户名解析缓存，按令牌隔离并合并并发请求，
/// 避免详情页、同步仓库与追番同步各自重复调用 `GET /v0/me`。
class BangumiAuthUsernameCache {
  BangumiAuthUsernameCache({
    required BangumiApiService bangumiApi,
    required SettingsRepository settingsRepo,
  })  : _bangumiApi = bangumiApi,
        _settingsRepo = settingsRepo;

  final BangumiApiService _bangumiApi;
  final SettingsRepository _settingsRepo;

  String? _cachedToken;
  String? _cachedUsername;
  Future<String?>? _inFlight;

  void invalidate() {
    _cachedToken = null;
    _cachedUsername = null;
  }

  Future<String?> resolve({bool throwOnError = false}) async {
    final token = (await _settingsRepo.loadBangumiToken()).trim();
    if (token.isEmpty) {
      invalidate();
      return null;
    }
    if (_cachedToken == token &&
        _cachedUsername != null &&
        _cachedUsername!.isNotEmpty) {
      return _cachedUsername;
    }
    final existing = _inFlight;
    if (existing != null) {
      return throwOnError ? existing : existing.catchError((_) => null);
    }

    final future = _fetchUsername(token);
    _inFlight = future;
    try {
      return await future;
    } catch (_) {
      if (throwOnError) rethrow;
      return null;
    } finally {
      if (identical(_inFlight, future)) {
        _inFlight = null;
      }
    }
  }

  Future<String?> _fetchUsername(String token) async {
    final me = await _bangumiApi.getMe();
    final rawUsername = me.username.trim();
    final resolved = rawUsername.isNotEmpty
        ? rawUsername
        : (me.id > 0 ? '${me.id}' : null);
    if (resolved != null) {
      _cachedToken = token;
      _cachedUsername = resolved;
    }
    return resolved;
  }
}

final bangumiAuthUsernameCacheProvider = Provider<BangumiAuthUsernameCache>(
  (ref) {
    return BangumiAuthUsernameCache(
      bangumiApi: ref.watch(bangumiApiServiceProvider),
      settingsRepo: ref.watch(settingsRepositoryProvider),
    );
  },
);
