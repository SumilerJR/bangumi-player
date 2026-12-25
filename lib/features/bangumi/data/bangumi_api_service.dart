import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/network/dio_client.dart';
import '../../settings/data/settings_repository.dart';
import '../domain/bangumi_models.dart';

/// 公开收藏、作品和剧集查询共用匿名连接，避免检索时读取或发送同步令牌。
final publicBangumiDioProvider = Provider<Dio>((ref) {
  final client = Dio(
    BaseOptions(
      baseUrl: AppConstants.bangumiBaseUrl,
      connectTimeout: const Duration(seconds: 10),
      receiveTimeout: const Duration(seconds: 15),
      headers: const {
        'Accept': 'application/json',
        'User-Agent':
            'BangumiPlayer/${AppConstants.appVersion} (Flutter Desktop)',
      },
    ),
  );
  ref.onDispose(() => client.close(force: true));
  return client;
});

class BangumiApiService {
  BangumiApiService(this._dio);

  final Dio _dio;

  Future<BangumiUser> getMe() async {
    final response = await _dio.get<Map<String, dynamic>>('/v0/me');
    return BangumiUser.fromJson(response.data ?? const <String, dynamic>{});
  }

  Future<BangumiSubject> getSubject(int subjectId) async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/v0/subjects/$subjectId',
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
      '/v0/search/subjects',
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

  Future<List<BangumiEpisode>> _getEpisodesByType(
    int subjectId, {
    required int type,
  }) async {
    if (subjectId <= 0) throw ArgumentError('无效的番剧编号');
    final episodes = <BangumiEpisode>[];
    var offset = 0;
    const limit = 100;

    while (true) {
      final response = await _dio.get<Map<String, dynamic>>(
        '/v0/episodes',
        queryParameters: <String, dynamic>{
          'subject_id': subjectId,
          'type': type,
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
                r['type'] == type &&
                r['subject_id'] == subjectId &&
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
    await _dio.put<void>(
      '/v0/users/-/collections/-/episodes/$episodeId',
      data: const <String, dynamic>{'type': 2},
    );
  }
}

final bangumiDioProvider = Provider<Dio>((ref) {
  final settingsRepo = ref.watch(settingsRepositoryProvider);
  return DioClientFactory.createBangumiClient(
    tokenLoader: settingsRepo.loadBangumiToken,
  );
});

final bangumiApiServiceProvider = Provider<BangumiApiService>((ref) {
  return BangumiApiService(ref.watch(bangumiDioProvider));
});
