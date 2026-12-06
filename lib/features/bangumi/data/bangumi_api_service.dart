import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/dio_client.dart';
import '../../settings/data/settings_repository.dart';
import '../domain/bangumi_models.dart';

class BangumiApiService {
  BangumiApiService(this._dio);

  final Dio _dio;

  Future<BangumiUser> getMe() async {
    final response = await _dio.get<Map<String, dynamic>>('/v0/me');
    return BangumiUser.fromJson(response.data ?? const <String, dynamic>{});
  }

  Future<BangumiSubject> getSubject(int subjectId) async {
    final response =
        await _dio.get<Map<String, dynamic>>('/v0/subjects/$subjectId');
    return BangumiSubject.fromJson(response.data ?? const <String, dynamic>{});
  }

  Future<List<BangumiEpisode>> getMainEpisodes(int subjectId) async {
    final episodes = <BangumiEpisode>[];
    var offset = 0;
    const limit = 100;

    while (true) {
      final response = await _dio.get<Map<String, dynamic>>(
        '/v0/episodes',
        queryParameters: <String, dynamic>{
          'subject_id': subjectId,
          'type': 0,
          'limit': limit,
          'offset': offset,
        },
      );
      final data = response.data ?? const <String, dynamic>{};
      final rawList = (data['data'] as List<dynamic>?) ?? const [];
      final batch = rawList
          .whereType<Map<String, dynamic>>()
          .map(BangumiEpisode.fromJson)
          .toList();
      episodes.addAll(batch);

      final total = (data['total'] as num?)?.toInt() ?? episodes.length;
      if (batch.length < limit || episodes.length >= total) {
        break;
      }
      offset += limit;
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
