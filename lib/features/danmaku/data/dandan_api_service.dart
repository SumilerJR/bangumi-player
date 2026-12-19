import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/dio_client.dart';
import '../../settings/data/settings_repository.dart';
import '../domain/danmaku_models.dart';

class DandanApiService {
  DandanApiService(this._dio);

  final Dio _dio;

  Future<DandanMatchResult> matchVideo({
    required String fileName,
    required String fileHash,
    required int fileSize,
    required int videoDurationSeconds,
  }) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v2/match',
      data: <String, dynamic>{
        'fileName': fileName,
        'fileHash': fileHash,
        'fileSize': fileSize,
        'videoDuration': videoDurationSeconds,
        'matchMode': 'hashAndFileName',
      },
    );

    final data = response.data ?? const <String, dynamic>{};
    return DandanMatchResult.fromJson(data);
  }

  Future<List<DandanSearchEpisodeItem>> searchEpisodes({
    required String anime,
    String? episode,
  }) async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/api/v2/search/episodes',
      queryParameters: <String, dynamic>{
        'anime': anime.trim(),
        if (episode != null && episode.trim().isNotEmpty)
          'episode': episode.trim(),
      },
    );

    final data = response.data ?? const <String, dynamic>{};
    final animes = (data['animes'] as List<dynamic>?) ?? const [];
    final results = <DandanSearchEpisodeItem>[];

    for (final animeJson in animes.whereType<Map<String, dynamic>>()) {
      final animeId = (animeJson['animeId'] as num?)?.toInt() ?? 0;
      final animeTitle = (animeJson['animeTitle'] as String?) ?? '';
      final episodes = (animeJson['episodes'] as List<dynamic>?) ?? const [];
      for (final epJson in episodes.whereType<Map<String, dynamic>>()) {
        final episodeId = (epJson['episodeId'] as num?)?.toInt() ?? 0;
        final episodeTitle = (epJson['episodeTitle'] as String?) ?? '';
        if (episodeId > 0) {
          results.add(
            DandanSearchEpisodeItem(
              episodeId: episodeId,
              animeId: animeId,
              animeTitle: animeTitle,
              episodeTitle: episodeTitle,
            ),
          );
        }
      }
    }

    return results;
  }

  /// Queries DanDanPlay bangumi detail to obtain `bangumi.bangumiUrl`
  /// for mapping `dandanAnimeId -> bgm_subject_id`.
  Future<String?> getBangumiUrlByAnimeId(int animeId) async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/api/v2/bangumi/$animeId',
    );
    final bangumi = response.data?['bangumi'];
    if (bangumi is Map<String, dynamic>) {
      return bangumi['bangumiUrl'] as String?;
    }
    return null;
  }

  /// Fetches aggregated danmaku pool and returns raw JSON/XML string for
  /// caching and Isolate parsing.
  /// 显式携带 `format=json` 以同时兼容弹弹play 官方 API v2 与自建 `danmu_api`。
  Future<String> fetchCommentsRawJson(int episodeId) async {
    final response = await _dio.get<dynamic>(
      '/api/v2/comment/$episodeId',
      queryParameters: const <String, dynamic>{
        'withRelated': true,
        'chConvert': 1,
        'format': 'json',
      },
    );

    final data = response.data;
    if (data is String) {
      return data;
    }
    return jsonEncode(data ?? const <String, dynamic>{'comments': <dynamic>[]});
  }

  /// 使用标准剧集检索接口验证弹幕源鉴权、Token 子路径与上游连通性。
  Future<int> testConnection({String sampleAnime = '咒术回战'}) async {
    final episodes = await searchEpisodes(anime: sampleAnime, episode: '1');
    return episodes.length;
  }
}

final dandanDioProvider = Provider<Dio>((ref) {
  final settingsRepo = ref.watch(settingsRepositoryProvider);
  return DioClientFactory.createDandanClient(
    configLoader: settingsRepo.loadDandanAuthConfig,
  );
});

final dandanApiServiceProvider = Provider<DandanApiService>((ref) {
  return DandanApiService(ref.watch(dandanDioProvider));
});
