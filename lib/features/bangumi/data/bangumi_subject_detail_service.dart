import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart';
import '../../settings/data/settings_repository.dart';
import '../../settings/presentation/settings_controller.dart';
import '../domain/bangumi_models.dart';
import '../domain/bangumi_subject_detail.dart';
import '../presentation/collection_providers.dart';
import 'bangumi_api_service.dart';
import 'bangumi_collection_service.dart';
import 'bangumi_local_status_store.dart';

export '../domain/bangumi_models.dart' show BangumiTokenRequiredException;

class BangumiSubjectDetailService {
  BangumiSubjectDetailService({
    required Dio publicDio,
    required Dio authDio,
    required SettingsRepository settingsRepo,
    this.apiMode = BangumiApiMode.v0,
    BangumiAuthUsernameCache? usernameCache,
    AppDatabase? db,
    AppDatabase? Function()? dbGetter,
  })  : _publicDio = publicDio,
        _authDio = authDio,
        _settingsRepo = settingsRepo,
        _usernameCache = usernameCache,
        _db = db,
        _dbGetter = dbGetter;

  /// 详情页单次附属请求超时窗口（与 status.bgm.tv 探针 15s 一致，并行请求不叠加耗时）。
  static const Duration _auxiliaryReceiveTimeout = Duration(seconds: 15);

  final Dio _publicDio;
  final Dio _authDio;
  final SettingsRepository _settingsRepo;
  final BangumiApiMode apiMode;
  final BangumiAuthUsernameCache? _usernameCache;
  final AppDatabase? _db;
  final AppDatabase? Function()? _dbGetter;

  String? _cachedToken;
  String? _cachedAuthUsername;

  AppDatabase? get _resolvedDb => _db ?? _dbGetter?.call();

  Future<bool> hasWriteToken() async {
    final token = await _settingsRepo.loadBangumiToken();
    return token.trim().isNotEmpty;
  }

  Future<String?> _resolveAuthUsername({CancelToken? cancelToken}) async {
    if (_usernameCache != null) {
      final resolved = await _usernameCache.resolve();
      return resolved != null ? parseBangumiUsername(resolved) ?? resolved : null;
    }
    final token = (await _settingsRepo.loadBangumiToken()).trim();
    if (token.isEmpty) {
      _cachedToken = null;
      _cachedAuthUsername = null;
      return null;
    }
    if (_cachedToken == token &&
        _cachedAuthUsername != null &&
        _cachedAuthUsername!.isNotEmpty) {
      return _cachedAuthUsername;
    }
    try {
      final resp = await _authDio.get<Map<String, dynamic>>(
        '/v0/me',
        options: Options(receiveTimeout: _auxiliaryReceiveTimeout),
        cancelToken: cancelToken,
      );
      final data = resp.data;
      if (data != null) {
        final rawUsername = (data['username'] as String?)?.trim();
        final idFallback = (data['id'] as num?)?.toInt();
        final resolved = (rawUsername != null && rawUsername.isNotEmpty)
            ? parseBangumiUsername(rawUsername)
            : (idFallback != null && idFallback > 0 ? '$idFallback' : null);
        if (resolved != null) {
          _cachedToken = token;
          _cachedAuthUsername = resolved;
          return resolved;
        }
      }
    } catch (_) {}
    return null;
  }

  Future<void> _requireToken() async {
    if (!await hasWriteToken()) {
      throw const BangumiTokenRequiredException();
    }
  }

  /// 并行拉取番剧完整元数据、登场角色、关联作品、全部章节及用户个人观看进度。
  ///
  /// 仅主体元数据（`/v0/subjects/{id}`）失败时抛出错误；角色、关联作品、收藏状态
  /// 与章节列表均独立容错，避免单接口抖动/超时连坐丢弃已成功返回的详情内容。
  Future<BangumiSubjectDetailBundle> fetchBundle(
    int subjectId, {
    String? publicUsername,
    int? fallbackCollectionType,
    CancelToken? cancelToken,
  }) async {
    if (subjectId <= 0) throw ArgumentError('无效的番剧编号');
    final hasToken = await hasWriteToken();

    if (apiMode.isP1) {
      return _fetchBundleP1(
        subjectId,
        hasToken: hasToken,
        fallbackCollectionType: fallbackCollectionType,
        cancelToken: cancelToken,
      );
    }

    final subjectFuture = _fetchSubjectDetail(
      subjectId,
      cancelToken: cancelToken,
    );
    final charactersFuture = _fetchCharacters(
      subjectId,
      cancelToken: cancelToken,
    );
    final relatedFuture = _fetchRelatedSubjects(
      subjectId,
      cancelToken: cancelToken,
    );
    final userAndEpisodesFuture = _fetchUserAndEpisodes(
      subjectId: subjectId,
      hasToken: hasToken,
      publicUsername: publicUsername,
      fallbackCollectionType: fallbackCollectionType,
      cancelToken: cancelToken,
    );

    final subject = await subjectFuture;
    final characters = await charactersFuture;
    final related = await relatedFuture;
    final userAndEpisodes = await userAndEpisodesFuture;
    final userStatus = userAndEpisodes.userStatus;
    final episodes = userAndEpisodes.episodes;

    if (userStatus?.collectionType != null) {
      await BangumiLocalStatusStore(() => _resolvedDb)
          .upsertSingleSubjectStatus(
        subjectId: subjectId,
        collectionType: userStatus!.collectionType,
        title: subject.name,
        titleCn: subject.nameCn,
        coverUrl: subject.coverUrl,
        totalEpisodes: subject.totalEpisodes,
      );
    }

    return BangumiSubjectDetailBundle(
      subject: subject,
      episodes: episodes,
      characters: characters,
      relatedSubjects: related,
      userStatus: userStatus,
      hasWriteToken: hasToken,
      episodesLoadFailed: userAndEpisodes.episodesLoadFailed,
    );
  }

  /// Next API (`p1`) 番剧详情并行拉取：
  /// 有 PAT 时 `/p1/subjects/{id}` 直接内嵌本人 `interest`，`/p1/subjects/{id}/episodes`
  /// 直接内嵌每集观看状态，全程不触碰 `api.bgm.tv`。
  Future<BangumiSubjectDetailBundle> _fetchBundleP1(
    int subjectId, {
    required bool hasToken,
    int? fallbackCollectionType,
    CancelToken? cancelToken,
  }) async {
    final subjectDio = hasToken ? _authDio : _publicDio;
    final subjectFuture = subjectDio.get<Map<String, dynamic>>(
      '/p1/subjects/$subjectId',
      options: Options(receiveTimeout: _auxiliaryReceiveTimeout),
      cancelToken: cancelToken,
    );
    final charactersFuture = _fetchCharactersP1(
      subjectId,
      cancelToken: cancelToken,
    );
    final relatedFuture = _fetchRelatedSubjectsP1(
      subjectId,
      cancelToken: cancelToken,
    );
    final episodesFuture = _fetchEpisodesP1(
      subjectId,
      hasToken: hasToken,
      cancelToken: cancelToken,
    );

    final subjectResp = await subjectFuture;
    final subjectJson = subjectResp.data ?? const <String, dynamic>{};
    final subject = BangumiSubjectFullDetail.fromJson(subjectJson);

    BangumiUserSubjectStatus? userStatus;
    final rawInterest = subjectJson['interest'];
    if (rawInterest is Map<String, dynamic>) {
      userStatus = BangumiUserSubjectStatus.fromJson(rawInterest);
    } else if (rawInterest is Map) {
      userStatus = BangumiUserSubjectStatus.fromJson(
        Map<String, dynamic>.from(rawInterest),
      );
    } else if (!hasToken &&
        fallbackCollectionType != null &&
        fallbackCollectionType >= BangumiCollectionType.wish &&
        fallbackCollectionType <= BangumiCollectionType.dropped) {
      userStatus = BangumiUserSubjectStatus(
        collectionType: fallbackCollectionType,
      );
    }

    final characters = await charactersFuture;
    final related = await relatedFuture;
    final epResult = await episodesFuture;
    final alignedEpisodes = _alignEpisodesWithUserStatus(
      _sortEpisodes(epResult.episodes),
      userStatus,
    );

    if (userStatus?.collectionType != null) {
      await BangumiLocalStatusStore(() => _resolvedDb)
          .upsertSingleSubjectStatus(
        subjectId: subjectId,
        collectionType: userStatus!.collectionType,
        title: subject.name,
        titleCn: subject.nameCn,
        coverUrl: subject.coverUrl,
        totalEpisodes: subject.effectiveTotalEpisodes > 0
            ? subject.effectiveTotalEpisodes
            : subject.totalEpisodes,
      );
    }

    return BangumiSubjectDetailBundle(
      subject: subject,
      episodes: alignedEpisodes,
      characters: characters,
      relatedSubjects: related,
      userStatus: userStatus,
      hasWriteToken: hasToken,
      episodesLoadFailed: epResult.loadFailed,
    );
  }

  Future<List<BangumiCharacterItem>> _fetchCharactersP1(
    int subjectId, {
    CancelToken? cancelToken,
  }) async {
    try {
      final resp = await _publicDio.get<Map<String, dynamic>>(
        '/p1/subjects/$subjectId/characters',
        queryParameters: const {'limit': 100, 'offset': 0},
        options: Options(receiveTimeout: _auxiliaryReceiveTimeout),
        cancelToken: cancelToken,
      );
      final rows = resp.data?['data'];
      if (rows is! List) return const [];
      return rows
          .whereType<Map<String, dynamic>>()
          .map(BangumiCharacterItem.fromJson)
          .where((c) => c.id > 0 && c.name.isNotEmpty)
          .toList(growable: false);
    } catch (_) {
      return const [];
    }
  }

  Future<List<BangumiRelatedSubject>> _fetchRelatedSubjectsP1(
    int subjectId, {
    CancelToken? cancelToken,
  }) async {
    try {
      final resp = await _publicDio.get<Map<String, dynamic>>(
        '/p1/subjects/$subjectId/relations',
        queryParameters: const {'limit': 100, 'offset': 0},
        options: Options(receiveTimeout: _auxiliaryReceiveTimeout),
        cancelToken: cancelToken,
      );
      final rows = resp.data?['data'];
      if (rows is! List) return const [];
      final list = rows
          .whereType<Map<String, dynamic>>()
          .map(BangumiRelatedSubject.fromJson)
          .where((r) => r.id > 0 && r.displayTitle.isNotEmpty)
          .toList();
      list.sort((a, b) {
        if (a.isAnime != b.isAnime) return a.isAnime ? -1 : 1;
        final pa = _relationOrder[a.relation] ?? 50;
        final pb = _relationOrder[b.relation] ?? 50;
        if (pa != pb) return pa.compareTo(pb);
        return a.id.compareTo(b.id);
      });
      return List<BangumiRelatedSubject>.unmodifiable(list);
    } catch (_) {
      return const [];
    }
  }

  Future<({List<BangumiDetailedEpisode> episodes, bool loadFailed})>
  _fetchEpisodesP1(
    int subjectId, {
    required bool hasToken,
    CancelToken? cancelToken,
  }) async {
    final dio = hasToken ? _authDio : _publicDio;
    final result = <BangumiDetailedEpisode>[];
    var offset = 0;
    const limit = 200;

    try {
      while (offset < 10000) {
        final resp = await dio.get<Map<String, dynamic>>(
          '/p1/subjects/$subjectId/episodes',
          queryParameters: {'limit': limit, 'offset': offset},
          options: Options(receiveTimeout: _auxiliaryReceiveTimeout),
          cancelToken: cancelToken,
        );
        final body = resp.data ?? const <String, dynamic>{};
        final rows = body['data'];
        if (rows is! List || rows.isEmpty) break;

        for (final row in rows.whereType<Map<String, dynamic>>()) {
          final parsed = BangumiDetailedEpisode.fromEpisodeJson(
            row,
            fallbackSubjectId: subjectId,
          );
          if (parsed.id > 0) {
            result.add(parsed);
          }
        }

        final total = body['total'];
        offset += rows.length;
        if (total is int ? offset >= total : rows.length < limit) break;
      }
      return (episodes: result, loadFailed: false);
    } catch (_) {
      return (episodes: const <BangumiDetailedEpisode>[], loadFailed: true);
    }
  }

  static List<BangumiDetailedEpisode> _alignEpisodesWithUserStatus(
    List<BangumiDetailedEpisode> episodes,
    BangumiUserSubjectStatus? userStatus,
  ) {
    final hasExplicitEpisodeMarks = episodes.any(
      (e) => e.type == 0 && e.userStatus != BangumiEpisodeStatus.none,
    );
    if (!hasExplicitEpisodeMarks && userStatus != null) {
      if (userStatus.epStatus > 0) {
        var remaining = userStatus.epStatus;
        return List<BangumiDetailedEpisode>.unmodifiable([
          for (final ep in episodes)
            if (ep.type == 0 && remaining-- > 0)
              ep.copyWith(userStatus: BangumiEpisodeStatus.watched)
            else
              ep,
        ]);
      } else if (userStatus.collectionType == BangumiCollectionType.collect) {
        return List<BangumiDetailedEpisode>.unmodifiable([
          for (final ep in episodes)
            if (ep.type == 0)
              ep.copyWith(userStatus: BangumiEpisodeStatus.watched)
            else
              ep,
        ]);
      }
    }
    return List<BangumiDetailedEpisode>.unmodifiable(episodes);
  }

  Future<BangumiSubjectFullDetail> _fetchSubjectDetail(
    int subjectId, {
    CancelToken? cancelToken,
  }) async {
    final resp = await _publicDio.get<Map<String, dynamic>>(
      '/v0/subjects/$subjectId',
      options: Options(receiveTimeout: _auxiliaryReceiveTimeout),
      cancelToken: cancelToken,
    );
    return BangumiSubjectFullDetail.fromJson(
      resp.data ?? const <String, dynamic>{},
    );
  }

  Future<List<BangumiCharacterItem>> _fetchCharacters(
    int subjectId, {
    CancelToken? cancelToken,
  }) async {
    try {
      final resp = await _publicDio.get<List<dynamic>>(
        '/v0/subjects/$subjectId/characters',
        options: Options(receiveTimeout: _auxiliaryReceiveTimeout),
        cancelToken: cancelToken,
      );
      final rows = resp.data ?? const <dynamic>[];
      return rows
          .whereType<Map<String, dynamic>>()
          .map(BangumiCharacterItem.fromJson)
          .where((c) => c.id > 0 && c.name.isNotEmpty)
          .toList(growable: false);
    } catch (_) {
      return const [];
    }
  }

  static const Map<String, int> _relationOrder = {
    '前传': 0,
    '续集': 1,
    '番外篇': 2,
    '总集篇': 3,
    '全集': 4,
    '主线故事': 5,
    '书籍': 6,
    '不同演绎': 7,
    '相同世界观': 8,
    '原声集': 9,
    '片头曲': 10,
    '片尾曲': 11,
  };

  Future<List<BangumiRelatedSubject>> _fetchRelatedSubjects(
    int subjectId, {
    CancelToken? cancelToken,
  }) async {
    try {
      final resp = await _publicDio.get<List<dynamic>>(
        '/v0/subjects/$subjectId/subjects',
        options: Options(receiveTimeout: _auxiliaryReceiveTimeout),
        cancelToken: cancelToken,
      );
      final rows = resp.data ?? const <dynamic>[];
      final list = rows
          .whereType<Map<String, dynamic>>()
          .map(BangumiRelatedSubject.fromJson)
          .where((r) => r.id > 0 && r.displayTitle.isNotEmpty)
          .toList();
      list.sort((a, b) {
        if (a.isAnime != b.isAnime) return a.isAnime ? -1 : 1;
        final pa = _relationOrder[a.relation] ?? 50;
        final pb = _relationOrder[b.relation] ?? 50;
        if (pa != pb) return pa.compareTo(pb);
        return a.id.compareTo(b.id);
      });
      return List<BangumiRelatedSubject>.unmodifiable(list);
    } catch (_) {
      return const [];
    }
  }

  Future<
      ({
        BangumiUserSubjectStatus? userStatus,
        List<BangumiDetailedEpisode> episodes,
        bool episodesLoadFailed,
      })> _fetchUserAndEpisodes({
    required int subjectId,
    required bool hasToken,
    required String? publicUsername,
    int? fallbackCollectionType,
    CancelToken? cancelToken,
  }) async {
    final cleanPublicUser =
        (publicUsername != null && publicUsername.trim().isNotEmpty)
            ? parseBangumiUsername(publicUsername)
            : null;

    // 有 PAT 时将「鉴权单集进度」与「收藏状态」彻底并行发出：
    // `/v0/users/-/collections/{id}/episodes` 不依赖 `/v0/me` 或收藏接口结果，
    // 解除伪串行依赖后即使收藏接口抖动/超时，单集进度仍能秒出。
    Future<List<BangumiDetailedEpisode>?>? authEpisodesFuture;
    if (hasToken) {
      authEpisodesFuture = _fetchAuthenticatedUserEpisodes(
        subjectId,
        cancelToken: cancelToken,
      ).then<List<BangumiDetailedEpisode>?>(
        (list) => list.isNotEmpty ? list : null,
      ).catchError((_) => null);
    }

    final userStatusFuture = _fetchUserCollectionStatus(
      subjectId: subjectId,
      hasToken: hasToken,
      cleanPublicUser: cleanPublicUser,
      fallbackCollectionType: fallbackCollectionType,
      cancelToken: cancelToken,
    );

    final results = await Future.wait<Object?>([
      userStatusFuture,
      ?authEpisodesFuture,
    ]);
    final userStatus = results[0] as BangumiUserSubjectStatus?;
    final authEpisodes = authEpisodesFuture != null
        ? results[1] as List<BangumiDetailedEpisode>?
        : null;

    var episodesLoadFailed = false;
    List<BangumiDetailedEpisode> episodes;
    if (authEpisodes != null) {
      episodes = authEpisodes;
    } else {
      try {
        episodes = await _fetchPublicEpisodes(
          subjectId,
          cancelToken: cancelToken,
        );
      } catch (_) {
        episodes = const [];
        episodesLoadFailed = true;
      }
    }
    episodes = _alignEpisodesWithUserStatus(_sortEpisodes(episodes), userStatus);

    return (
      userStatus: userStatus,
      episodes: episodes,
      episodesLoadFailed: episodesLoadFailed,
    );
  }

  Future<BangumiUserSubjectStatus?> _fetchUserCollectionStatus({
    required int subjectId,
    required bool hasToken,
    required String? cleanPublicUser,
    required int? fallbackCollectionType,
    CancelToken? cancelToken,
  }) async {
    BangumiUserSubjectStatus? userStatus;
    String? authUser;

    if (hasToken) {
      // Bangumi API v0 仅提供 GET /v0/users/{username}/collections/{subject_id}，
      // 不存在 GET /v0/users/-/collections/{subject_id}（`-` 仅限 POST/PATCH 写入与单集查询）。
      authUser = await _resolveAuthUsername(cancelToken: cancelToken);
      if (authUser != null) {
        try {
          final colResp = await _authDio.get<Map<String, dynamic>>(
            '/v0/users/$authUser/collections/$subjectId',
            options: Options(receiveTimeout: _auxiliaryReceiveTimeout),
            cancelToken: cancelToken,
          );
          if (colResp.data != null) {
            userStatus = BangumiUserSubjectStatus.fromJson(colResp.data!);
          }
        } catch (_) {}
      }
    }

    // 仅在未配 PAT、PAT 无法解析用户名、或公开账号与 PAT 账号确实不同时才回退公开接口；
    // 同一用户名绝不重复请求同一路径，避免超时翻倍。
    final isSameAccount = authUser != null &&
        cleanPublicUser != null &&
        authUser.toLowerCase() == cleanPublicUser.toLowerCase();
    if (userStatus == null && cleanPublicUser != null && !isSameAccount) {
      try {
        final colResp = await _publicDio.get<Map<String, dynamic>>(
          '/v0/users/$cleanPublicUser/collections/$subjectId',
          options: Options(receiveTimeout: _auxiliaryReceiveTimeout),
          cancelToken: cancelToken,
        );
        if (colResp.data != null) {
          userStatus = BangumiUserSubjectStatus.fromJson(colResp.data!);
        }
      } catch (_) {}
    }

    // 网络瞬断时使用本地已同步缓存的五态收藏类型兜底，避免卡片有标记而详情页空白
    if (userStatus == null &&
        fallbackCollectionType != null &&
        fallbackCollectionType >= BangumiCollectionType.wish &&
        fallbackCollectionType <= BangumiCollectionType.dropped) {
      userStatus = BangumiUserSubjectStatus(
        collectionType: fallbackCollectionType,
      );
    }

    return userStatus;
  }

  Future<List<BangumiDetailedEpisode>> _fetchAuthenticatedUserEpisodes(
    int subjectId, {
    CancelToken? cancelToken,
  }) async {
    final result = <BangumiDetailedEpisode>[];
    var offset = 0;
    const limit = 200;

    while (offset < 10000) {
      final resp = await _authDio.get<Map<String, dynamic>>(
        '/v0/users/-/collections/$subjectId/episodes',
        queryParameters: {'limit': limit, 'offset': offset},
        options: Options(receiveTimeout: _auxiliaryReceiveTimeout),
        cancelToken: cancelToken,
      );
      final body = resp.data ?? const <String, dynamic>{};
      final rows = body['data'];
      if (rows is! List || rows.isEmpty) break;

      for (final row in rows.whereType<Map<String, dynamic>>()) {
        final epMap = row['episode'];
        if (epMap is! Map<String, dynamic>) continue;
        final status = (row['type'] as num?)?.toInt() ?? 0;
        final parsed = BangumiDetailedEpisode.fromEpisodeJson(
          epMap,
          fallbackSubjectId: subjectId,
          userStatus: status,
        );
        if (parsed.id > 0) {
          result.add(parsed);
        }
      }

      final total = body['total'];
      offset += rows.length;
      if (total is int ? offset >= total : rows.length < limit) break;
    }

    return result;
  }

  Future<List<BangumiDetailedEpisode>> _fetchPublicEpisodes(
    int subjectId, {
    CancelToken? cancelToken,
  }) async {
    final result = <BangumiDetailedEpisode>[];
    var offset = 0;
    const limit = 100;

    while (offset < 10000) {
      final resp = await _publicDio.get<Map<String, dynamic>>(
        '/v0/episodes',
        queryParameters: {
          'subject_id': subjectId,
          'limit': limit,
          'offset': offset,
        },
        options: Options(receiveTimeout: _auxiliaryReceiveTimeout),
        cancelToken: cancelToken,
      );
      final body = resp.data ?? const <String, dynamic>{};
      final rows = body['data'];
      if (rows is! List || rows.isEmpty) break;

      for (final row in rows.whereType<Map<String, dynamic>>()) {
        final parsed = BangumiDetailedEpisode.fromEpisodeJson(
          row,
          fallbackSubjectId: subjectId,
        );
        if (parsed.id > 0) {
          result.add(parsed);
        }
      }

      final total = body['total'];
      offset += rows.length;
      if (total is int ? offset >= total : rows.length < limit) break;
    }

    return result;
  }

  static List<BangumiDetailedEpisode> _sortEpisodes(
    List<BangumiDetailedEpisode> list,
  ) {
    final copy = [...list];
    copy.sort((a, b) {
      if (a.type != b.type) return a.type.compareTo(b.type);
      final cmp = a.sort.compareTo(b.sort);
      if (cmp != 0) return cmp;
      return a.id.compareTo(b.id);
    });
    return copy;
  }

  Future<int> _ensureSubjectCollected(
    int subjectId,
    int? currentCollectionType,
  ) async {
    if (currentCollectionType != null && currentCollectionType > 0) {
      return currentCollectionType;
    }
    await updateSubjectCollection(
      subjectId: subjectId,
      collectionType: BangumiCollectionType.doing,
    );
    return BangumiCollectionType.doing;
  }

  /// 修改整部番剧的收藏状态（想看 / 在看 / 看过 / 搁置 / 抛弃）、个人评分（1~10，0 为取消评分）或短评。
  Future<void> updateSubjectCollection({
    required int subjectId,
    int? collectionType,
    int? rate,
    String? comment,
  }) async {
    await _requireToken();
    final clampedRate = rate?.clamp(0, 10);
    final payload = <String, dynamic>{
      'type': ?collectionType,
      'rate': ?clampedRate,
      'comment': ?comment,
    };
    if (payload.isEmpty) return;

    if (apiMode.isP1) {
      await _authDio.put<void>(
        '/p1/collections/subjects/$subjectId',
        data: payload,
      );
    } else {
      await _authDio.post<void>(
        '/v0/users/-/collections/$subjectId',
        data: payload,
      );
    }

    if (collectionType != null) {
      await BangumiLocalStatusStore(() => _resolvedDb)
          .upsertSingleSubjectStatus(
        subjectId: subjectId,
        collectionType: collectionType,
      );
    }
  }

  /// 修改单集状态（看过 `2` / 想看 `1` / 抛弃 `3` / 撤销 `0`）。
  Future<int> setEpisodeStatus({
    required int subjectId,
    required int episodeId,
    required int status,
    int? currentCollectionType,
  }) async {
    await _requireToken();
    final ensuredType = await _ensureSubjectCollected(
      subjectId,
      currentCollectionType,
    );
    if (apiMode.isP1) {
      await _authDio.patch<void>(
        '/p1/collections/episodes/$episodeId',
        data: {'type': status},
      );
    } else {
      await _authDio.put<void>(
        '/v0/users/-/collections/-/episodes/$episodeId',
        data: {'type': status},
      );
    }
    await _syncLocalEpisodeFlag(
      [episodeId],
      watched: status == BangumiEpisodeStatus.watched,
    );
    return ensuredType;
  }

  Future<void> _patchEpisodesP1InChunks(
    List<int> episodeIds, {
    required int status,
  }) async {
    const chunkSize = 4;
    for (var i = 0; i < episodeIds.length; i += chunkSize) {
      final chunk = episodeIds.sublist(
        i,
        (i + chunkSize).clamp(0, episodeIds.length),
      );
      await Future.wait([
        for (final epId in chunk)
          _authDio.patch<void>(
            '/p1/collections/episodes/$epId',
            data: {'type': status},
          ),
      ]);
    }
  }

  /// 网页端「看到本集」同款批量点格子：将本篇第 1 话至 `targetSort` 的所有未看剧集一次性标记为看过。
  Future<({int ensuredCollectionType, Set<int> updatedIds})> markWatchedUpTo({
    required int subjectId,
    required List<BangumiDetailedEpisode> mainEpisodes,
    required double targetSort,
    int? currentCollectionType,
  }) async {
    await _requireToken();
    final ensuredType = await _ensureSubjectCollected(
      subjectId,
      currentCollectionType,
    );
    final sorted = [...mainEpisodes]..sort((a, b) => a.sort.compareTo(b.sort));
    final matching = sorted
        .where((e) => e.type == 0 && e.id > 0 && e.sort <= targetSort + 1e-6)
        .toList();
    final idsToWatch = matching
        .where((e) => e.userStatus != BangumiEpisodeStatus.watched)
        .map((e) => e.id)
        .toList();

    if (idsToWatch.isNotEmpty) {
      if (apiMode.isP1) {
        await _authDio.patch<void>(
          '/p1/collections/episodes/${matching.last.id}',
          data: const {'batch': true},
        );
      } else {
        await _authDio.patch<void>(
          '/v0/users/-/collections/$subjectId/episodes',
          data: {
            'episode_id': idsToWatch,
            'type': BangumiEpisodeStatus.watched,
          },
        );
      }
      await _syncLocalEpisodeFlag(idsToWatch, watched: true);
    }

    return (
      ensuredCollectionType: ensuredType,
      updatedIds: idsToWatch.toSet(),
    );
  }

  /// 网页端进度数字输入框同款操作：将前 `watchedCount` 集本篇设为看过，超出部分已看集撤销为未看。
  Future<
      ({
        int ensuredCollectionType,
        Set<int> newlyWatchedIds,
        Set<int> newlyClearedIds,
      })> setWatchedEpisodeCount({
    required int subjectId,
    required List<BangumiDetailedEpisode> mainEpisodes,
    required int watchedCount,
    int? currentCollectionType,
  }) async {
    await _requireToken();
    final sortedMain = [...mainEpisodes]
      ..sort((a, b) => a.sort.compareTo(b.sort));
    final clamped = watchedCount.clamp(0, sortedMain.length);

    var ensuredType = currentCollectionType ?? 0;
    if (clamped > 0 || ensuredType > 0) {
      ensuredType = await _ensureSubjectCollected(
        subjectId,
        currentCollectionType,
      );
    }

    final toWatch = sortedMain
        .take(clamped)
        .where((e) => e.userStatus != BangumiEpisodeStatus.watched)
        .map((e) => e.id)
        .toList();
    final toClear = sortedMain
        .skip(clamped)
        .where((e) => e.userStatus == BangumiEpisodeStatus.watched)
        .map((e) => e.id)
        .toList();

    if (toWatch.isNotEmpty) {
      if (apiMode.isP1) {
        if (toClear.isEmpty && clamped > 0 && sortedMain[clamped - 1].id > 0) {
          await _authDio.patch<void>(
            '/p1/collections/episodes/${sortedMain[clamped - 1].id}',
            data: const {'batch': true},
          );
        } else {
          await _patchEpisodesP1InChunks(
            toWatch,
            status: BangumiEpisodeStatus.watched,
          );
        }
      } else {
        await _authDio.patch<void>(
          '/v0/users/-/collections/$subjectId/episodes',
          data: {
            'episode_id': toWatch,
            'type': BangumiEpisodeStatus.watched,
          },
        );
      }
      await _syncLocalEpisodeFlag(toWatch, watched: true);
    }

    if (toClear.isNotEmpty) {
      if (apiMode.isP1) {
        await _patchEpisodesP1InChunks(
          toClear,
          status: BangumiEpisodeStatus.none,
        );
      } else {
        await _authDio.patch<void>(
          '/v0/users/-/collections/$subjectId/episodes',
          data: {
            'episode_id': toClear,
            'type': BangumiEpisodeStatus.none,
          },
        );
      }
      await _syncLocalEpisodeFlag(toClear, watched: false);
    }

    return (
      ensuredCollectionType: ensuredType,
      newlyWatchedIds: toWatch.toSet(),
      newlyClearedIds: toClear.toSet(),
    );
  }

  Future<void> _syncLocalEpisodeFlag(
    List<int> episodeIds, {
    required bool watched,
  }) async {
    final db = _resolvedDb;
    if (db == null || episodeIds.isEmpty) return;
    try {
      await (db.update(db.localMediaFiles)
            ..where((t) => t.bgmEpisodeId.isIn(episodeIds)))
          .write(LocalMediaFilesCompanion(bgmSynced: Value(watched)));
    } catch (_) {}
  }
}

final bangumiSubjectDetailServiceProvider =
    Provider<BangumiSubjectDetailService>((ref) {
  return BangumiSubjectDetailService(
    publicDio: ref.watch(publicBangumiDioProvider),
    authDio: ref.watch(bangumiDioProvider),
    settingsRepo: ref.watch(settingsRepositoryProvider),
    apiMode: ref.watch(bangumiApiModeProvider),
    usernameCache: ref.watch(bangumiAuthUsernameCacheProvider),
    dbGetter: () => ref.read(appDatabaseProvider),
  );
});

/// 离开详情页后内存缓存保活时长（默认 2 分钟，避免播放 ↔ 详情来回冷拉；测试环境默认即时释放）。
final subjectDetailCacheTtlProvider = Provider<Duration>(
  (_) => Platform.environment.containsKey('FLUTTER_TEST')
      ? Duration.zero
      : const Duration(minutes: 2),
);

final subjectDetailProvider = AsyncNotifierProvider.autoDispose
    .family<SubjectDetailController, BangumiSubjectDetailBundle, int>(
  SubjectDetailController.new,
  retry: (_, _) => null,
);

class SubjectDetailController
    extends AsyncNotifier<BangumiSubjectDetailBundle> {
  SubjectDetailController(this.subjectId);

  final int subjectId;

  @override
  Future<BangumiSubjectDetailBundle> build() async {
    var hasResolvedValue = false;
    final cancelToken = CancelToken();
    final link = ref.keepAlive();
    final cacheTtl = ref.read(subjectDetailCacheTtlProvider);
    Timer? cacheTimer;

    ref.onCancel(() {
      cacheTimer?.cancel();
      // 尚未拿到成功数据时立即释放以取消在途请求；已成功加载则短时保活方便播放返回秒开
      if (!hasResolvedValue || cacheTtl <= Duration.zero) {
        link.close();
        return;
      }
      cacheTimer = Timer(cacheTtl, link.close);
    });
    ref.onResume(() {
      cacheTimer?.cancel();
      cacheTimer = null;
    });
    ref.onDispose(() {
      cacheTimer?.cancel();
      cacheTimer = null;
      if (!cancelToken.isCancelled) {
        cancelToken.cancel('subjectDetailProvider disposed');
      }
    });

    final publicUsername = ref.watch(collectionAccountProvider).asData?.value;
    final knownStatus = ref.read(userSubjectStatusesProvider)[subjectId];
    final bundle =
        await ref.watch(bangumiSubjectDetailServiceProvider).fetchBundle(
              subjectId,
              publicUsername: publicUsername,
              fallbackCollectionType: knownStatus,
              cancelToken: cancelToken,
            );
    hasResolvedValue = true;
    return bundle;
  }

  /// 精准失效受影响的收藏分类列表：
  /// - 仅点亮/撤销章节（收藏分类未变）时只刷新当前 1 个分类，避免五态全量分页请求风暴；
  /// - 仅在收藏分类实际发生切换（如 想看→在看）时才刷新旧+新共 2 个分类并同步五态字典。
  void _invalidateAffectedCollections({
    int? previousType,
    int? currentType,
  }) {
    final affected = <int>{};
    if (previousType != null && previousType > 0) {
      affected.add(previousType);
    }
    if (currentType != null && currentType > 0) {
      affected.add(currentType);
    }
    if (affected.isEmpty) {
      affected.add(BangumiCollectionType.doing);
    }
    for (final type in affected) {
      ref.invalidate(collectionsProvider(type));
    }
    if (previousType != currentType) {
      ref.invalidate(accountAllCollectionsSyncProvider);
    }
  }

  Future<void> changeCollectionStatus({
    int? collectionType,
    int? rate,
    String? comment,
  }) async {
    final current = state.asData?.value;
    if (current == null) return;
    final prevUser = current.userStatus;
    // 若条目尚未被收藏且用户直接打分或写吐槽，默认一并设为「在看」以满足 Bangumi 写入约束
    final effectiveType = collectionType ??
        ((prevUser == null && (rate != null || comment != null))
            ? BangumiCollectionType.doing
            : null);
    final service = ref.read(bangumiSubjectDetailServiceProvider);
    await service.updateSubjectCollection(
      subjectId: subjectId,
      collectionType: effectiveType,
      rate: rate,
      comment: comment,
    );
    final nextUser = (prevUser ??
            BangumiUserSubjectStatus(
              collectionType: effectiveType ?? BangumiCollectionType.doing,
            ))
        .copyWith(
      collectionType: effectiveType ?? prevUser?.collectionType,
      rate: rate ?? prevUser?.rate,
      comment: comment ?? prevUser?.comment,
    );
    var nextEpisodes = current.episodes;
    if (collectionType == BangumiCollectionType.collect) {
      final hasAnyMarks = nextEpisodes.any(
        (e) => e.type == 0 && e.userStatus != BangumiEpisodeStatus.none,
      );
      if (!hasAnyMarks) {
        nextEpisodes = [
          for (final ep in nextEpisodes)
            if (ep.type == 0)
              ep.copyWith(userStatus: BangumiEpisodeStatus.watched)
            else
              ep,
        ];
      }
    }
    state = AsyncData(
      current.copyWith(userStatus: nextUser, episodes: nextEpisodes),
    );
    _invalidateAffectedCollections(
      previousType: prevUser?.collectionType,
      currentType: nextUser.collectionType,
    );
  }

  Future<void> updateSingleEpisode(int episodeId, int nextStatus) async {
    final current = state.asData?.value;
    if (current == null) return;
    final previousType = current.userStatus?.collectionType;
    final service = ref.read(bangumiSubjectDetailServiceProvider);
    final ensuredColType = await service.setEpisodeStatus(
      subjectId: subjectId,
      episodeId: episodeId,
      status: nextStatus,
      currentCollectionType: previousType,
    );

    final updatedEpisodes = [
      for (final ep in current.episodes)
        if (ep.id == episodeId) ep.copyWith(userStatus: nextStatus) else ep,
    ];
    final watchedMain = updatedEpisodes
        .where(
          (e) => e.type == 0 && e.userStatus == BangumiEpisodeStatus.watched,
        )
        .length;
    final nextUser = (current.userStatus ??
            BangumiUserSubjectStatus(collectionType: ensuredColType))
        .copyWith(
      collectionType: ensuredColType,
      epStatus: watchedMain,
    );
    state = AsyncData(
      current.copyWith(episodes: updatedEpisodes, userStatus: nextUser),
    );
    _invalidateAffectedCollections(
      previousType: previousType,
      currentType: ensuredColType,
    );
  }

  Future<void> markWatchedUpToSort(double targetSort) async {
    final current = state.asData?.value;
    if (current == null) return;
    final previousType = current.userStatus?.collectionType;
    final service = ref.read(bangumiSubjectDetailServiceProvider);
    final res = await service.markWatchedUpTo(
      subjectId: subjectId,
      mainEpisodes: current.mainEpisodes,
      targetSort: targetSort,
      currentCollectionType: previousType,
    );

    final updatedEpisodes = [
      for (final ep in current.episodes)
        if (res.updatedIds.contains(ep.id))
          ep.copyWith(userStatus: BangumiEpisodeStatus.watched)
        else
          ep,
    ];
    final watchedMain = updatedEpisodes
        .where(
          (e) => e.type == 0 && e.userStatus == BangumiEpisodeStatus.watched,
        )
        .length;
    final nextUser = (current.userStatus ??
            BangumiUserSubjectStatus(
              collectionType: res.ensuredCollectionType,
            ))
        .copyWith(
      collectionType: res.ensuredCollectionType,
      epStatus: watchedMain,
    );
    state = AsyncData(
      current.copyWith(episodes: updatedEpisodes, userStatus: nextUser),
    );
    _invalidateAffectedCollections(
      previousType: previousType,
      currentType: res.ensuredCollectionType,
    );
  }

  Future<void> setWatchedCount(int targetCount) async {
    final current = state.asData?.value;
    if (current == null) return;
    final previousType = current.userStatus?.collectionType;
    final service = ref.read(bangumiSubjectDetailServiceProvider);
    final res = await service.setWatchedEpisodeCount(
      subjectId: subjectId,
      mainEpisodes: current.mainEpisodes,
      watchedCount: targetCount,
      currentCollectionType: previousType,
    );

    final updatedEpisodes = [
      for (final ep in current.episodes)
        if (res.newlyWatchedIds.contains(ep.id))
          ep.copyWith(userStatus: BangumiEpisodeStatus.watched)
        else if (res.newlyClearedIds.contains(ep.id))
          ep.copyWith(userStatus: BangumiEpisodeStatus.none)
        else
          ep,
    ];
    final watchedMain = updatedEpisodes
        .where(
          (e) => e.type == 0 && e.userStatus == BangumiEpisodeStatus.watched,
        )
        .length;
    final nextUser = (current.userStatus ??
            BangumiUserSubjectStatus(
              collectionType: res.ensuredCollectionType,
            ))
        .copyWith(
      collectionType: res.ensuredCollectionType,
      epStatus: watchedMain,
    );
    state = AsyncData(
      current.copyWith(episodes: updatedEpisodes, userStatus: nextUser),
    );
    _invalidateAffectedCollections(
      previousType: previousType,
      currentType: res.ensuredCollectionType,
    );
  }

  /// 一键「+1 看下一集」：自动找到序号最靠前的未看本篇剧集并点亮为看过。
  Future<BangumiDetailedEpisode?> incrementNextEpisode() async {
    final current = state.asData?.value;
    if (current == null) return null;
    final sortedMain = [...current.mainEpisodes]
      ..sort((a, b) => a.sort.compareTo(b.sort));
    final nextUnwatched = sortedMain
        .where((e) => e.userStatus != BangumiEpisodeStatus.watched)
        .firstOrNull;
    if (nextUnwatched == null) return null;
    await updateSingleEpisode(nextUnwatched.id, BangumiEpisodeStatus.watched);
    return nextUnwatched;
  }
}
