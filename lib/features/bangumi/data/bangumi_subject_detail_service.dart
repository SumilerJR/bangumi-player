import 'package:dio/dio.dart';
import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart';
import '../../settings/data/settings_repository.dart';
import '../domain/bangumi_models.dart';
import '../domain/bangumi_subject_detail.dart';
import '../presentation/collection_providers.dart';
import 'bangumi_api_service.dart';
import 'bangumi_collection_service.dart';
import 'bangumi_local_status_store.dart';

class BangumiTokenRequiredException implements Exception {
  const BangumiTokenRequiredException([
    this.message = '修改 Bangumi 观看进度与收藏状态需先在「设置」中配置 Personal Access Token (PAT)',
  ]);

  final String message;

  @override
  String toString() => message;
}

class BangumiSubjectDetailService {
  BangumiSubjectDetailService({
    required Dio publicDio,
    required Dio authDio,
    required SettingsRepository settingsRepo,
    AppDatabase? db,
    AppDatabase? Function()? dbGetter,
  })  : _publicDio = publicDio,
        _authDio = authDio,
        _settingsRepo = settingsRepo,
        _db = db,
        _dbGetter = dbGetter;

  final Dio _publicDio;
  final Dio _authDio;
  final SettingsRepository _settingsRepo;
  final AppDatabase? _db;
  final AppDatabase? Function()? _dbGetter;

  String? _cachedToken;
  String? _cachedAuthUsername;

  AppDatabase? get _resolvedDb => _db ?? _dbGetter?.call();

  Future<bool> hasWriteToken() async {
    final token = await _settingsRepo.loadBangumiToken();
    return token.trim().isNotEmpty;
  }

  Future<String?> _resolveAuthUsername() async {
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
      final resp = await _authDio.get<Map<String, dynamic>>('/v0/me');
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
  Future<BangumiSubjectDetailBundle> fetchBundle(
    int subjectId, {
    String? publicUsername,
    int? fallbackCollectionType,
  }) async {
    if (subjectId <= 0) throw ArgumentError('无效的番剧编号');
    final hasToken = await hasWriteToken();

    final subjectFuture = _fetchSubjectDetail(subjectId);
    final charactersFuture = _fetchCharacters(subjectId);
    final relatedFuture = _fetchRelatedSubjects(subjectId);
    final userAndEpisodesFuture = _fetchUserAndEpisodes(
      subjectId: subjectId,
      hasToken: hasToken,
      publicUsername: publicUsername,
      fallbackCollectionType: fallbackCollectionType,
    );

    final subject = await subjectFuture;
    final characters = await charactersFuture;
    final related = await relatedFuture;
    final (userStatus, episodes) = await userAndEpisodesFuture;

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
    );
  }

  Future<BangumiSubjectFullDetail> _fetchSubjectDetail(int subjectId) async {
    final resp = await _publicDio.get<Map<String, dynamic>>(
      '/v0/subjects/$subjectId',
    );
    return BangumiSubjectFullDetail.fromJson(
      resp.data ?? const <String, dynamic>{},
    );
  }

  Future<List<BangumiCharacterItem>> _fetchCharacters(int subjectId) async {
    try {
      final resp = await _publicDio.get<List<dynamic>>(
        '/v0/subjects/$subjectId/characters',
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
    int subjectId,
  ) async {
    try {
      final resp = await _publicDio.get<List<dynamic>>(
        '/v0/subjects/$subjectId/subjects',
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

  Future<(BangumiUserSubjectStatus?, List<BangumiDetailedEpisode>)>
      _fetchUserAndEpisodes({
    required int subjectId,
    required bool hasToken,
    required String? publicUsername,
    int? fallbackCollectionType,
  }) async {
    BangumiUserSubjectStatus? userStatus;
    List<BangumiDetailedEpisode>? authEpisodes;
    var statusFromAuthAccount = false;

    final cleanPublicUser =
        (publicUsername != null && publicUsername.trim().isNotEmpty)
            ? parseBangumiUsername(publicUsername)
            : null;

    if (hasToken) {
      // Bangumi API v0 仅提供 GET /v0/users/{username}/collections/{subject_id}，
      // 不存在 GET /v0/users/-/collections/{subject_id}（`-` 仅限 POST/PATCH 写入与单集查询）。
      final authUser = await _resolveAuthUsername();
      if (authUser != null) {
        try {
          final colResp = await _authDio.get<Map<String, dynamic>>(
            '/v0/users/$authUser/collections/$subjectId',
          );
          if (colResp.data != null) {
            userStatus = BangumiUserSubjectStatus.fromJson(colResp.data!);
            statusFromAuthAccount = true;
          }
        } catch (_) {}
      }

      if (statusFromAuthAccount && userStatus != null) {
        try {
          final fetched = await _fetchAuthenticatedUserEpisodes(subjectId);
          if (fetched.isNotEmpty) {
            authEpisodes = fetched;
          }
        } catch (_) {
          authEpisodes = null;
        }
      }
    }

    // 未配置 PAT、PAT 无法解析用户名、或用户在「我的追番」查看的公开账号持有该收藏时回退读取公开接口
    if (userStatus == null && cleanPublicUser != null) {
      try {
        final colResp = await _publicDio.get<Map<String, dynamic>>(
          '/v0/users/$cleanPublicUser/collections/$subjectId',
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

    var episodes = authEpisodes ?? await _fetchPublicEpisodes(subjectId);
    episodes = _sortEpisodes(episodes);

    // 章节已看格子对齐规则：
    // 1. 若单集接口已存在任何非「未看」的逐集点格子记录，严格尊重单集状态；
    // 2. 否则若条目级 ep_status > 0，按顺序点亮前 ep_status 集本篇；
    // 3. 否则若整部番剧已被标记为「看过」(collect = 2)（用户在 Bangumi 直接标记整部看过而未逐集点格子），
    //    自动将全部本篇集数呈现为已看，消除「已标记看过但显示 0/N 话与空白格子」的不一致。
    final hasExplicitEpisodeMarks = episodes.any(
      (e) => e.type == 0 && e.userStatus != BangumiEpisodeStatus.none,
    );
    if (!hasExplicitEpisodeMarks && userStatus != null) {
      if (userStatus.epStatus > 0) {
        var remaining = userStatus.epStatus;
        episodes = [
          for (final ep in episodes)
            if (ep.type == 0 && remaining-- > 0)
              ep.copyWith(userStatus: BangumiEpisodeStatus.watched)
            else
              ep,
        ];
      } else if (userStatus.collectionType == BangumiCollectionType.collect) {
        episodes = [
          for (final ep in episodes)
            if (ep.type == 0)
              ep.copyWith(userStatus: BangumiEpisodeStatus.watched)
            else
              ep,
        ];
      }
    }

    return (userStatus, List<BangumiDetailedEpisode>.unmodifiable(episodes));
  }

  Future<List<BangumiDetailedEpisode>> _fetchAuthenticatedUserEpisodes(
    int subjectId,
  ) async {
    final result = <BangumiDetailedEpisode>[];
    var offset = 0;
    const limit = 200;

    while (offset < 10000) {
      final resp = await _authDio.get<Map<String, dynamic>>(
        '/v0/users/-/collections/$subjectId/episodes',
        queryParameters: {'limit': limit, 'offset': offset},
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
    int subjectId,
  ) async {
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

    await _authDio.post<void>(
      '/v0/users/-/collections/$subjectId',
      data: payload,
    );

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
    await _authDio.put<void>(
      '/v0/users/-/collections/-/episodes/$episodeId',
      data: {'type': status},
    );
    await _syncLocalEpisodeFlag(
      [episodeId],
      watched: status == BangumiEpisodeStatus.watched,
    );
    return ensuredType;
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
    final idsToWatch = mainEpisodes
        .where(
          (e) =>
              e.type == 0 &&
              e.sort <= targetSort + 1e-6 &&
              e.userStatus != BangumiEpisodeStatus.watched,
        )
        .map((e) => e.id)
        .toList();

    if (idsToWatch.isNotEmpty) {
      await _authDio.patch<void>(
        '/v0/users/-/collections/$subjectId/episodes',
        data: {
          'episode_id': idsToWatch,
          'type': BangumiEpisodeStatus.watched,
        },
      );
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
      await _authDio.patch<void>(
        '/v0/users/-/collections/$subjectId/episodes',
        data: {
          'episode_id': toWatch,
          'type': BangumiEpisodeStatus.watched,
        },
      );
      await _syncLocalEpisodeFlag(toWatch, watched: true);
    }

    if (toClear.isNotEmpty) {
      await _authDio.patch<void>(
        '/v0/users/-/collections/$subjectId/episodes',
        data: {
          'episode_id': toClear,
          'type': BangumiEpisodeStatus.none,
        },
      );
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
    dbGetter: () => ref.read(appDatabaseProvider),
  );
});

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
    final publicUsername = ref.watch(collectionAccountProvider).asData?.value;
    final knownStatus = ref.read(userSubjectStatusesProvider)[subjectId];
    return ref.watch(bangumiSubjectDetailServiceProvider).fetchBundle(
          subjectId,
          publicUsername: publicUsername,
          fallbackCollectionType: knownStatus,
        );
  }

  void _invalidateCollectionLists() {
    for (final t in BangumiCollectionType.allTypes) {
      ref.invalidate(collectionsProvider(t));
    }
    ref.invalidate(accountAllCollectionsSyncProvider);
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
    _invalidateCollectionLists();
  }

  Future<void> updateSingleEpisode(int episodeId, int nextStatus) async {
    final current = state.asData?.value;
    if (current == null) return;
    final service = ref.read(bangumiSubjectDetailServiceProvider);
    final ensuredColType = await service.setEpisodeStatus(
      subjectId: subjectId,
      episodeId: episodeId,
      status: nextStatus,
      currentCollectionType: current.userStatus?.collectionType,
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
    _invalidateCollectionLists();
  }

  Future<void> markWatchedUpToSort(double targetSort) async {
    final current = state.asData?.value;
    if (current == null) return;
    final service = ref.read(bangumiSubjectDetailServiceProvider);
    final res = await service.markWatchedUpTo(
      subjectId: subjectId,
      mainEpisodes: current.mainEpisodes,
      targetSort: targetSort,
      currentCollectionType: current.userStatus?.collectionType,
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
    _invalidateCollectionLists();
  }

  Future<void> setWatchedCount(int targetCount) async {
    final current = state.asData?.value;
    if (current == null) return;
    final service = ref.read(bangumiSubjectDetailServiceProvider);
    final res = await service.setWatchedEpisodeCount(
      subjectId: subjectId,
      mainEpisodes: current.mainEpisodes,
      watchedCount: targetCount,
      currentCollectionType: current.userStatus?.collectionType,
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
    _invalidateCollectionLists();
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
