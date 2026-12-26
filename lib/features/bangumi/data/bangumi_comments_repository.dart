import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../../core/constants/app_constants.dart';
import '../../library/data/library_scanner.dart';
import '../../library/domain/episode_match.dart';
import '../../settings/presentation/settings_controller.dart';
import '../domain/bangumi_comment_models.dart';
import '../domain/bangumi_models.dart';
import 'bangumi_api_service.dart';

/// Bangumi Next 官方只读接口匿名客户端（`https://next.bgm.tv/p1`），不携带个人写入令牌。
final nextBangumiDioProvider = Provider<Dio>((ref) {
  final client = Dio(
    BaseOptions(
      baseUrl: 'https://next.bgm.tv',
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

class BangumiCommentsRepository {
  BangumiCommentsRepository({
    required Dio nextDio,
    required Dio publicV0Dio,
    this.apiMode = BangumiApiMode.v0,
  })  : _nextDio = nextDio,
        _publicV0Dio = publicV0Dio;

  final Dio _nextDio;
  final Dio _publicV0Dio;
  final BangumiApiMode apiMode;

  /// 拉取番剧吐槽箱短评列表（支持分页加载更多，自动过滤仅打分但未写文字的空条目）。
  Future<BangumiPagedList<BangumiSubjectComment>> fetchSubjectComments(
    int subjectId, {
    int limit = 20,
    int offset = 0,
  }) async {
    if (subjectId <= 0) {
      return const BangumiPagedList(
        items: [],
        total: 0,
        nextOffset: 0,
        hasMore: false,
      );
    }
    final safeLimit = limit.clamp(1, 50);
    final resp = await _nextDio.get<Map<String, dynamic>>(
      '/p1/subjects/$subjectId/comments',
      queryParameters: {
        'limit': safeLimit,
        'offset': offset < 0 ? 0 : offset,
      },
    );
    final body = resp.data ?? const <String, dynamic>{};
    final rows = body['data'];
    final total = (body['total'] as num?)?.toInt() ?? 0;
    if (rows is! List) {
      return const BangumiPagedList(
        items: [],
        total: 0,
        nextOffset: 0,
        hasMore: false,
      );
    }

    final parsed = rows
        .whereType<Map<String, dynamic>>()
        .map(BangumiSubjectComment.fromJson)
        .where((c) => c.id > 0 && c.comment.isNotEmpty)
        .toList(growable: false);
    final nextOffset = (offset < 0 ? 0 : offset) + rows.length;
    final hasMore =
        rows.isNotEmpty && (total > 0 ? nextOffset < total : rows.length >= safeLimit);

    return BangumiPagedList<BangumiSubjectComment>(
      items: parsed,
      total: total,
      nextOffset: nextOffset,
      hasMore: hasMore,
    );
  }

  /// 拉取番剧长评日志列表。
  Future<BangumiPagedList<BangumiSubjectReview>> fetchSubjectReviews(
    int subjectId, {
    int limit = 10,
    int offset = 0,
  }) async {
    if (subjectId <= 0) {
      return const BangumiPagedList(
        items: [],
        total: 0,
        nextOffset: 0,
        hasMore: false,
      );
    }
    final safeLimit = limit.clamp(1, 30);
    final resp = await _nextDio.get<Map<String, dynamic>>(
      '/p1/subjects/$subjectId/reviews',
      queryParameters: {
        'limit': safeLimit,
        'offset': offset < 0 ? 0 : offset,
      },
    );
    final body = resp.data ?? const <String, dynamic>{};
    final rows = body['data'];
    final total = (body['total'] as num?)?.toInt() ?? 0;
    if (rows is! List) {
      return const BangumiPagedList(
        items: [],
        total: 0,
        nextOffset: 0,
        hasMore: false,
      );
    }

    final parsed = rows
        .whereType<Map<String, dynamic>>()
        .map(BangumiSubjectReview.fromJson)
        .where((r) => r.blogId > 0 && r.title.isNotEmpty)
        .toList(growable: false);
    final nextOffset = (offset < 0 ? 0 : offset) + rows.length;
    final hasMore =
        rows.isNotEmpty && (total > 0 ? nextOffset < total : rows.length >= safeLimit);

    return BangumiPagedList<BangumiSubjectReview>(
      items: parsed,
      total: total,
      nextOffset: nextOffset,
      hasMore: hasMore,
    );
  }

  /// 拉取番剧讨论版主题帖列表。
  Future<BangumiPagedList<BangumiSubjectTopic>> fetchSubjectTopics(
    int subjectId, {
    int limit = 10,
    int offset = 0,
  }) async {
    if (subjectId <= 0) {
      return const BangumiPagedList(
        items: [],
        total: 0,
        nextOffset: 0,
        hasMore: false,
      );
    }
    final safeLimit = limit.clamp(1, 30);
    final resp = await _nextDio.get<Map<String, dynamic>>(
      '/p1/subjects/$subjectId/topics',
      queryParameters: {
        'limit': safeLimit,
        'offset': offset < 0 ? 0 : offset,
      },
    );
    final body = resp.data ?? const <String, dynamic>{};
    final rows = body['data'];
    final total = (body['total'] as num?)?.toInt() ?? 0;
    if (rows is! List) {
      return const BangumiPagedList(
        items: [],
        total: 0,
        nextOffset: 0,
        hasMore: false,
      );
    }

    final parsed = rows
        .whereType<Map<String, dynamic>>()
        .map(BangumiSubjectTopic.fromJson)
        .where((t) => t.id > 0 && t.title.isNotEmpty)
        .toList(growable: false);
    final nextOffset = (offset < 0 ? 0 : offset) + rows.length;
    final hasMore =
        rows.isNotEmpty && (total > 0 ? nextOffset < total : rows.length >= safeLimit);

    return BangumiPagedList<BangumiSubjectTopic>(
      items: parsed,
      total: total,
      nextOffset: nextOffset,
      hasMore: hasMore,
    );
  }

  /// 拉取单集完整吐槽楼层及楼中楼回复（`GET https://next.bgm.tv/p1/episodes/{episodeId}/comments`）。
  Future<List<BangumiEpisodeComment>> fetchEpisodeComments(
    int episodeId,
  ) async {
    if (episodeId <= 0) return const [];
    final resp = await _nextDio.get<List<dynamic>>(
      '/p1/episodes/$episodeId/comments',
    );
    final rows = resp.data ?? const <dynamic>[];
    final result = <BangumiEpisodeComment>[];
    var floor = 0;
    for (final raw in rows.whereType<Map<String, dynamic>>()) {
      floor++;
      final comment = BangumiEpisodeComment.fromJson(raw, floorIndex: floor);
      if (comment.id <= 0) continue;
      // 仅保留正常有内容的楼层或仍有楼中楼回复的楼层，跳过彻底清空的无效空壳
      if (comment.content.isEmpty && comment.replies.isEmpty) continue;
      result.add(comment);
    }
    return List<BangumiEpisodeComment>.unmodifiable(result);
  }

  /// 为播放页当前视频自动定位对应的 Bangumi 单集 ID 并拉取讨论：
  /// 1. 已绑定 `bgmEpisodeId` 时直接一次请求拉取；
  /// 2. 已知 `bgmSubjectId` + `episodeSort` 时按话数匹配章节 ID；
  /// 3. 未入库独立本地视频时，仅做只读番名检索定位对应章节讨论（不改写本地媒体库归属）。
  Future<ResolvedEpisodeDiscussion?> resolveAndFetchForPlayback({
    int? bgmEpisodeId,
    int? bgmSubjectId,
    String? subjectTitle,
    String? filePath,
    double? episodeSort,
  }) async {
    var resolvedEpId = (bgmEpisodeId != null && bgmEpisodeId > 0)
        ? bgmEpisodeId
        : null;
    var resolvedSubjectId = (bgmSubjectId != null && bgmSubjectId > 0)
        ? bgmSubjectId
        : null;
    var resolvedSubjectTitle = subjectTitle;
    String? resolvedEpisodeTitle;

    if (resolvedEpId == null) {
      if (episodeSort == null || !episodeSort.isFinite || episodeSort <= 0) {
        return null;
      }

      if (resolvedSubjectId == null &&
          filePath != null &&
          filePath.trim().isNotEmpty) {
        final query = _extractAnimeQueryFromPath(filePath, episodeSort);
        if (query != null && query.trim().isNotEmpty) {
          final matched = await _searchTopAnimeSubject(query);
          if (matched != null) {
            resolvedSubjectId = matched.id;
            resolvedSubjectTitle ??= matched.displayTitle;
          }
        }
      }

      if (resolvedSubjectId != null) {
        final ep = await _findEpisodeBySort(resolvedSubjectId, episodeSort);
        if (ep != null) {
          resolvedEpId = ep.id;
          final cn = ep.nameCn?.trim() ?? '';
          resolvedEpisodeTitle = cn.isNotEmpty ? cn : ep.name.trim();
        }
      }
    }

    if (resolvedEpId == null || resolvedEpId <= 0) return null;
    final comments = await fetchEpisodeComments(resolvedEpId);
    return ResolvedEpisodeDiscussion(
      episodeId: resolvedEpId,
      subjectId: resolvedSubjectId,
      subjectTitle: resolvedSubjectTitle,
      episodeSort: episodeSort,
      episodeTitle: resolvedEpisodeTitle,
      comments: comments,
    );
  }

  static String? _extractAnimeQueryFromPath(
    String filePath,
    double? episodeSort,
  ) {
    final groups = VideoGroup.split([
      ScannedVideoFile(
        filePath: filePath,
        fileName: p.basename(filePath),
        fileSize: 0,
        parsedEpisode: episodeSort,
      ),
    ]);
    final kw = groups.firstOrNull?.keyword.trim();
    return (kw != null && kw.isNotEmpty) ? kw : null;
  }

  Future<BangumiSubject?> _searchTopAnimeSubject(String keyword) async {
    try {
      final resp = await (apiMode.isP1 ? _nextDio : _publicV0Dio)
          .post<Map<String, dynamic>>(
        apiMode.isP1 ? '/p1/search/subjects' : '/v0/search/subjects',
        queryParameters: const {'limit': 5},
        data: {
          'keyword': keyword.trim(),
          'filter': const {
            'type': [2],
          },
        },
      );
      final rows = resp.data?['data'];
      if (rows is! List) return null;
      for (final row in rows.whereType<Map<String, dynamic>>()) {
        if (row['type'] != 2 || row['id'] is! int) continue;
        final parsed = BangumiSubject.fromJson(row);
        if (parsed.id > 0 && parsed.displayTitle.trim().isNotEmpty) {
          return parsed;
        }
      }
    } catch (_) {}
    return null;
  }

  Future<BangumiEpisode?> _findEpisodeBySort(
    int subjectId,
    double targetSort,
  ) async {
    var offset = 0;
    const limit = 100;
    try {
      while (offset < 2000) {
        final resp = await (apiMode.isP1 ? _nextDio : _publicV0Dio)
            .get<Map<String, dynamic>>(
          apiMode.isP1 ? '/p1/subjects/$subjectId/episodes' : '/v0/episodes',
          queryParameters: {
            if (!apiMode.isP1) 'subject_id': subjectId,
            'type': 0,
            'limit': limit,
            'offset': offset,
          },
        );
        final body = resp.data ?? const <String, dynamic>{};
        final rows = body['data'];
        if (rows is! List || rows.isEmpty) break;
        for (final row in rows.whereType<Map<String, dynamic>>()) {
          final ep = BangumiEpisode.fromJson(row);
          if (ep.id > 0 && (ep.sort - targetSort).abs() < 0.01) {
            return ep;
          }
        }
        final total = body['total'];
        offset += rows.length;
        if (total is int ? offset >= total : rows.length < limit) break;
      }
    } catch (_) {}
    return null;
  }
}

final bangumiCommentsRepositoryProvider =
    Provider<BangumiCommentsRepository>((ref) {
  return BangumiCommentsRepository(
    nextDio: ref.watch(nextBangumiDioProvider),
    publicV0Dio: ref.watch(publicBangumiDioProvider),
    apiMode: ref.watch(bangumiApiModeProvider),
  );
});

/// 番剧详情页吐槽箱分页控制器（支持「加载更多吐槽」追加分页）。
final subjectCommentsProvider = AsyncNotifierProvider.autoDispose.family<
    SubjectCommentsController,
    BangumiPagedList<BangumiSubjectComment>,
    int>(
  SubjectCommentsController.new,
  retry: (_, _) => null,
);

class SubjectCommentsController
    extends AsyncNotifier<BangumiPagedList<BangumiSubjectComment>> {
  SubjectCommentsController(this.subjectId);

  final int subjectId;

  @override
  Future<BangumiPagedList<BangumiSubjectComment>> build() {
    return ref
        .watch(bangumiCommentsRepositoryProvider)
        .fetchSubjectComments(subjectId, limit: 20, offset: 0);
  }

  Future<void> loadMore() async {
    final current = state.asData?.value;
    if (current == null || !current.hasMore || current.isLoadingMore) return;

    state = AsyncData(current.copyWith(isLoadingMore: true));
    try {
      final next = await ref
          .read(bangumiCommentsRepositoryProvider)
          .fetchSubjectComments(
            subjectId,
            limit: 20,
            offset: current.nextOffset,
          );
      final seenIds = <int>{for (final item in current.items) item.id};
      final merged = <BangumiSubjectComment>[
        ...current.items,
        for (final item in next.items)
          if (seenIds.add(item.id)) item,
      ];
      state = AsyncData(
        BangumiPagedList<BangumiSubjectComment>(
          items: List<BangumiSubjectComment>.unmodifiable(merged),
          total: next.total > 0 ? next.total : current.total,
          nextOffset: next.nextOffset,
          hasMore: next.hasMore,
          isLoadingMore: false,
        ),
      );
    } catch (_) {
      state = AsyncData(current.copyWith(isLoadingMore: false));
    }
  }
}

final subjectReviewsProvider = FutureProvider.autoDispose
    .family<BangumiPagedList<BangumiSubjectReview>, int>(
  (ref, subjectId) => ref
      .watch(bangumiCommentsRepositoryProvider)
      .fetchSubjectReviews(subjectId, limit: 12, offset: 0),
  retry: (_, _) => null,
);

final subjectTopicsProvider = FutureProvider.autoDispose
    .family<BangumiPagedList<BangumiSubjectTopic>, int>(
  (ref, subjectId) => ref
      .watch(bangumiCommentsRepositoryProvider)
      .fetchSubjectTopics(subjectId, limit: 15, offset: 0),
  retry: (_, _) => null,
);

final episodeCommentsProvider = FutureProvider.autoDispose
    .family<List<BangumiEpisodeComment>, int>(
  (ref, episodeId) => ref
      .watch(bangumiCommentsRepositoryProvider)
      .fetchEpisodeComments(episodeId),
  retry: (_, _) => null,
);
