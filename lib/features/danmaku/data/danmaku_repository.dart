import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../../core/constants/app_constants.dart';
import '../../../core/database/app_database.dart';
import '../../../core/network/dandan_auth_interceptor.dart';
import '../../../core/player/local_sidecar_scanner.dart';
import '../../bangumi/data/bangumi_api_service.dart';
import '../../library/data/library_scanner.dart';
import '../../library/domain/episode_match.dart';
import '../../settings/data/settings_repository.dart';
import '../domain/danmaku_models.dart';
import '../domain/danmaku_parser.dart';
import 'dandan_api_service.dart';

class DanmakuLoadResult {
  const DanmakuLoadResult({
    required this.dandanEpisodeId,
    required this.dandanAnimeId,
    required this.comments,
    required this.fromCache,
    required this.matchSource,
    this.tracks = const [],
    this.animeTitle,
    this.episodeTitle,
    this.skippedUnconfigured = false,
  });

  final int dandanEpisodeId;
  final int? dandanAnimeId;
  final List<DanmakuComment> comments;
  final List<DanmakuSourceTrack> tracks;
  final bool fromCache;
  final String matchSource;
  final String? animeTitle;
  final String? episodeTitle;
  final bool skippedUnconfigured;

  /// 跨轨道重复弹幕时间容差（秒）：不同轨道内相同模式与归一化文本落入该窗口时仅保留高优先级轨道的一条。
  static const double crossTrackDedupeWindowSeconds = 1.5;

  static final RegExp _whitespaceCollapse = RegExp(r'\s+');

  static String _normalizeDedupeText(String raw) =>
      raw.trim().replaceAll(_whitespaceCollapse, ' ').toLowerCase();

  /// 将所有处于启用状态的弹幕源按出现时间合并排序，并执行**仅跨不同轨道生效**的轻量去重：
  /// - 优先按平台优先级排序（`local → dandan → bilibili → bahamut → animeko → ...`）；
  /// - 同一轨道内的正常刷屏弹幕完整保留，绝不误杀；
  /// - 当 `dandan`（含 NipaPlay 302 关联 B 站弹幕）与 `bilibili` 等多轨同时启用时，
  ///   若低优先级轨道出现与高优先级轨道归一化文本相同、模式相同且时间差 `<= 1.5s` 的弹幕，自动跳过低优重复项。
  static List<DanmakuComment> mergeEnabledTracks(
    List<DanmakuSourceTrack> tracks,
  ) {
    final enabled = tracks.where((t) => t.enabled).toList();
    if (enabled.isEmpty) return const [];
    if (enabled.length == 1) return enabled.single.comments;

    // 保留高优先级轨道优先入池的顺序（不修改调用方原列表）
    final orderedTracks = List<DanmakuSourceTrack>.of(enabled)
      ..sort((a, b) {
        final pa = DanmakuPlatformMeta.priorityForKey(a.platformKey);
        final pb = DanmakuPlatformMeta.priorityForKey(b.platformKey);
        if (pa != pb) return pa.compareTo(pb);
        return b.comments.length.compareTo(a.comments.length);
      });

    final merged = <DanmakuComment>[];
    final seenByKey = <String, List<({int trackIndex, double time})>>{};

    for (var trackIndex = 0; trackIndex < orderedTracks.length; trackIndex++) {
      final track = orderedTracks[trackIndex];
      for (final comment in track.comments) {
        final normText = _normalizeDedupeText(comment.text);
        if (normText.isEmpty) {
          merged.add(comment);
          continue;
        }
        final key = '${comment.mode.index}\u0000$normText';
        final bucket = seenByKey[key];
        var duplicatedAcrossTrack = false;
        if (bucket != null) {
          for (final entry in bucket) {
            if (entry.trackIndex != trackIndex &&
                (entry.time - comment.timeSeconds).abs() <=
                    crossTrackDedupeWindowSeconds) {
              duplicatedAcrossTrack = true;
              break;
            }
          }
        }
        if (duplicatedAcrossTrack) continue;

        merged.add(comment);
        (seenByKey[key] ??= <({int trackIndex, double time})>[]).add(
          (trackIndex: trackIndex, time: comment.timeSeconds),
        );
      }
    }

    merged.sort((a, b) => a.timeSeconds.compareTo(b.timeSeconds));
    return merged;
  }
}

class DanmakuCacheMaintenanceReport {
  const DanmakuCacheMaintenanceReport({
    this.expiredDeleted = 0,
    this.excessDeleted = 0,
    this.migratedCompressed = 0,
    this.staleSyncDeleted = 0,
    this.vacuumed = false,
  });

  final int expiredDeleted;
  final int excessDeleted;
  final int migratedCompressed;
  final int staleSyncDeleted;
  final bool vacuumed;
}

typedef DanmakuTracksProgressCallback = void Function({
  required List<DanmakuSourceTrack> tracks,
  required int totalCandidates,
  String? animeTitle,
  String? episodeTitle,
});

/// 只读番名提示解析器：用于尚未在媒体库关联 Bangumi 的独立本地视频，将英日文文件名（如 `Jujutsu Kaisen`）
/// 在内存中映射为中文番名（如 `咒术回战`）以自动检索弹幕，绝不越权写入数据库的目录绑定关系。
typedef BangumiTitleHintResolver = Future<List<String>> Function(
  String rawKeyword,
);

class DanmakuRepository {
  DanmakuRepository({
    required AppDatabase db,
    required DandanApiService apiService,
    DandanAuthConfigLoader? authConfigLoader,
    BangumiTitleHintResolver? titleHintResolver,
  })  : _db = db,
        _apiService = apiService,
        _authConfigLoader = authConfigLoader,
        _titleHintResolver = titleHintResolver;

  final AppDatabase _db;
  final DandanApiService _apiService;
  final DandanAuthConfigLoader? _authConfigLoader;
  final BangumiTitleHintResolver? _titleHintResolver;

  /// 会话内按文件路径缓存最近一次多源匹配轨道元数据，切集返回时可直接走 24h 本地弹幕缓存免重搜。
  final Map<String, List<DandanSearchEpisodeItem>> _sessionMultiSourceCache =
      {};
  final Map<String, List<String>> _sessionTitleHintCache = {};

  static const Set<String> supportedDanmakuExtensions = {'.xml', '.json'};

  static bool isSupportedDanmakuFile(String filePath) {
    return supportedDanmakuExtensions.contains(
      p.extension(filePath).toLowerCase(),
    );
  }

  Future<bool> isRemoteConfigured() async {
    final loader = _authConfigLoader;
    if (loader == null) return true;
    final config = await loader();
    return config.isConfigured;
  }

  Future<bool> _isCustomProxyActive() async {
    final loader = _authConfigLoader;
    if (loader == null) return false;
    final config = await loader();
    return config.hasCustomProxy;
  }

  /// 计算弹幕缓存主键：
  /// - 弹弹play 官方接口的 `episodeId` 全局唯一且持久，直接使用正整数 `item.episodeId`；
  /// - 自建 `danmu_api` Serverless 代理会在每次冷启动后从 `10001` 起顺序分配临时内存 ID，
  ///   不同番剧极易撞号（如两部番剧的第 2 话都拿到 `10003`），
  ///   因此改用 `(platformKey + animeTitle + episodeTitle)` 的 48 位稳定负整数哈希作为缓存主键，
  ///   彻底隔离不同番剧与不同平台的弹幕缓存。
  static int resolveCacheKeyForItem(
    DandanSearchEpisodeItem item, {
    required bool useCustomProxy,
  }) {
    if (!useCustomProxy) {
      return item.episodeId;
    }
    final platform = DanmakuPlatformMeta.detect(
      animeTitle: item.animeTitle,
      episodeTitle: item.episodeTitle,
    );
    final normAnime = _cleanDisplayAnimeTitle(item.animeTitle)
        .trim()
        .toLowerCase();
    final normEpisode = _cleanDisplayEpisodeTitle(item.episodeTitle)
        .trim()
        .toLowerCase();
    if (normAnime.isEmpty && normEpisode.isEmpty) {
      return item.episodeId;
    }
    final digest = sha256
        .convert(utf8.encode('${platform.key}|$normAnime|$normEpisode'))
        .bytes;
    var hash48 = 0;
    for (var i = 0; i < 6; i++) {
      hash48 = (hash48 << 8) | digest[i];
    }
    return -(hash48 + 1);
  }

  static DanmakuSourceTrack _buildTrack({
    required String id,
    required int episodeId,
    int? animeId,
    required DanmakuPlatformMeta platform,
    required String animeTitle,
    required String episodeTitle,
    required List<DanmakuComment> rawComments,
    required bool fromCache,
    bool enabled = true,
  }) {
    final tagged = rawComments
        .map(
          (c) => c.withSource(
            sourceId: id,
            sourceColorValue: platform.signatureColorValue,
          ),
        )
        .toList(growable: false);
    return DanmakuSourceTrack(
      id: id,
      episodeId: episodeId,
      animeId: animeId,
      platformKey: platform.key,
      platformLabel: platform.label,
      signatureColorValue: platform.signatureColorValue,
      animeTitle: animeTitle,
      episodeTitle: episodeTitle,
      comments: tagged,
      enabled: enabled,
      fromCache: fromCache,
    );
  }

  /// 加载用户显式拖入或视频旁置的本地 `.xml` / `.json` 弹幕文件。
  Future<DanmakuLoadResult> loadExternalDanmakuFile(String danmakuPath) async {
    final file = File(danmakuPath);
    if (!await file.exists()) {
      throw FileSystemException('弹幕文件不存在', danmakuPath);
    }
    final content = await file.readAsString();
    final rawComments = await DanmakuParser.parseCommentsAuto(content);
    final baseName = p.basename(danmakuPath);
    final track = _buildTrack(
      id: 'local:$danmakuPath',
      episodeId: 0,
      platform: DanmakuPlatformMeta.local,
      animeTitle: '本地弹幕',
      episodeTitle: baseName,
      rawComments: rawComments,
      fromCache: true,
    );
    return DanmakuLoadResult(
      dandanEpisodeId: 0,
      dandanAnimeId: null,
      comments: track.comments,
      tracks: [track],
      fromCache: true,
      matchSource: 'local_file',
      animeTitle: '本地弹幕',
      episodeTitle: baseName,
    );
  }

  /// 扫描同目录与 `Danmaku / 弹幕 / Subs` 子目录中所有匹配当前剧集的本地 `.xml / .json` 弹幕轨道。
  Future<List<DanmakuSourceTrack>> _loadAllSidecarDanmakuTracks(
    String videoFilePath,
  ) async {
    final sidecars = LocalSidecarScanner.scan(videoFilePath);
    if (sidecars.danmakuFiles.isEmpty) return const [];
    final tracks = <DanmakuSourceTrack>[];
    for (final path in sidecars.danmakuFiles) {
      try {
        final res = await loadExternalDanmakuFile(path);
        final track = res.tracks.firstOrNull;
        if (track != null && track.comments.isNotEmpty) {
          tracks.add(track);
        }
      } catch (_) {
        // 损坏的旁置弹幕文件不阻塞正常播放与远程弹幕加载。
      }
    }
    return tracks;
  }

  /// 为当前播放文件解析并合并全部可用弹幕源（本地旁置 XML/JSON + 多平台自动匹配并集）。
  Future<DanmakuLoadResult?> loadForLocalFile({
    required String filePath,
    required String fileHash16mb,
    required int durationSeconds,
    double? parsedEpisode,
    bool forceRefreshComments = false,
    DanmakuTracksProgressCallback? onProgress,
  }) async {
    final file = File(filePath);
    final fileSize = file.existsSync() ? file.lengthSync() : 0;
    final fileName = p.basename(filePath);

    // 无论后续弹幕是否配置或网络是否可用，先落库保证本地续播与哈希记录不丢失。
    await _upsertLocalMediaFile(
      filePath: filePath,
      fileName: fileName,
      fileSize: fileSize,
      fileHash16mb: fileHash16mb,
      durationMs: durationSeconds * 1000,
      episodeSort: parsedEpisode,
    );

    final existing = await (_db.select(_db.localMediaFiles)
          ..where((t) => t.filePath.equals(filePath)))
        .getSingleOrNull();

    final localTracks = await _loadAllSidecarDanmakuTracks(filePath);

    final matchSource = existing?.matchSource ?? 'auto';
    final dandanEpisodeId = existing?.dandanEpisodeId;
    final dandanAnimeId = existing?.dandanAnimeId;

    // 1. 用户曾显式手动指定过唯一单源时，优先加载该手动绑定源（仍可附加同目录本地 XML）。
    final useCustomProxyForManual = await _isCustomProxyActive();
    if (matchSource == 'manual' &&
        dandanEpisodeId != null &&
        (!useCustomProxyForManual || dandanEpisodeId < 0)) {
      if (!forceRefreshComments) {
        final cached = await _readValidCache(dandanEpisodeId);
        if (cached != null) {
          final track = _buildTrack(
            id: 'ep:$dandanEpisodeId',
            episodeId: dandanEpisodeId,
            animeId: dandanAnimeId,
            platform: DanmakuPlatformMeta.dandan,
            animeTitle: '手动绑定源',
            episodeTitle: 'EP $dandanEpisodeId',
            rawComments: cached,
            fromCache: true,
          );
          final tracks = [...localTracks, track];
          return DanmakuLoadResult(
            dandanEpisodeId: dandanEpisodeId,
            dandanAnimeId: dandanAnimeId,
            comments: DanmakuLoadResult.mergeEnabledTracks(tracks),
            tracks: tracks,
            fromCache: true,
            matchSource: 'manual',
          );
        }
      }

      if (!await isRemoteConfigured()) {
        if (localTracks.isNotEmpty) {
          return DanmakuLoadResult(
            dandanEpisodeId: 0,
            dandanAnimeId: null,
            comments: DanmakuLoadResult.mergeEnabledTracks(localTracks),
            tracks: localTracks,
            fromCache: true,
            matchSource: 'local_file',
          );
        }
        return const DanmakuLoadResult(
          dandanEpisodeId: 0,
          dandanAnimeId: null,
          comments: [],
          fromCache: false,
          matchSource: 'unconfigured',
          skippedUnconfigured: true,
        );
      }

      final (comments, fromCache) = await loadCommentsByEpisodeId(
        dandanEpisodeId,
        forceRefresh: forceRefreshComments,
      );
      final track = _buildTrack(
        id: 'ep:$dandanEpisodeId',
        episodeId: dandanEpisodeId,
        animeId: dandanAnimeId,
        platform: DanmakuPlatformMeta.dandan,
        animeTitle: '手动绑定源',
        episodeTitle: 'EP $dandanEpisodeId',
        rawComments: comments,
        fromCache: fromCache,
      );
      final tracks = [...localTracks, track];
      return DanmakuLoadResult(
        dandanEpisodeId: dandanEpisodeId,
        dandanAnimeId: dandanAnimeId,
        comments: DanmakuLoadResult.mergeEnabledTracks(tracks),
        tracks: tracks,
        fromCache: fromCache,
        matchSource: 'manual',
      );
    }

    // 2. 未配置远程源时：若有同目录/子目录本地 XML/JSON 弹幕直接返回，否则静默跳过。
    if (!await isRemoteConfigured()) {
      if (localTracks.isNotEmpty) {
        return DanmakuLoadResult(
          dandanEpisodeId: 0,
          dandanAnimeId: null,
          comments: DanmakuLoadResult.mergeEnabledTracks(localTracks),
          tracks: localTracks,
          fromCache: true,
          matchSource: 'local_file',
          animeTitle: localTracks.first.animeTitle,
          episodeTitle: localTracks.first.episodeTitle,
        );
      }
      return const DanmakuLoadResult(
        dandanEpisodeId: 0,
        dandanAnimeId: null,
        comments: [],
        fromCache: false,
        matchSource: 'unconfigured',
        skippedUnconfigured: true,
      );
    }

    // 3. 自动多源检索与合并（同时覆盖已关联 Bangumi 条目的媒体库视频，以及直接拖入/打开的未入库本地视频）：
    final remoteTracks = await _resolveAndLoadMultiSourceTracks(
      filePath: filePath,
      fileName: fileName,
      fileSize: fileSize,
      fileHash16mb: fileHash16mb,
      durationSeconds: durationSeconds,
      existing: existing,
      parsedEpisode: parsedEpisode,
      forceRefreshComments: forceRefreshComments,
      localTracks: localTracks,
      onProgress: onProgress,
    );

    final allTracks = <DanmakuSourceTrack>[
      ...localTracks,
      ...remoteTracks.tracks,
    ];

    if (allTracks.isEmpty) {
      return null;
    }

    final primary = remoteTracks.tracks.firstOrNull ?? allTracks.first;
    // 仅在媒体库已确认关联或标准指纹直配时写回 dandanEpisodeId，不跳过未确认目录的媒体库绑定门禁
    if (primary.episodeId > 0 && remoteTracks.source != 'auto_unbound') {
      await _upsertLocalMediaFile(
        filePath: filePath,
        fileName: fileName,
        fileSize: fileSize,
        fileHash16mb: fileHash16mb,
        durationMs: durationSeconds * 1000,
        dandanAnimeId: primary.animeId,
        dandanEpisodeId: primary.episodeId,
        episodeSort: parsedEpisode,
        matchSource: remoteTracks.source,
      );
    }

    return DanmakuLoadResult(
      dandanEpisodeId: primary.episodeId,
      dandanAnimeId: primary.animeId,
      comments: DanmakuLoadResult.mergeEnabledTracks(allTracks),
      tracks: allTracks,
      fromCache: allTracks.every((t) => t.fromCache),
      matchSource: remoteTracks.source,
      animeTitle: remoteTracks.displayAnimeTitle ?? primary.animeTitle,
      episodeTitle: remoteTracks.displayEpisodeTitle ?? primary.episodeTitle,
    );
  }

  Future<
      ({
        List<DanmakuSourceTrack> tracks,
        String source,
        String? displayAnimeTitle,
        String? displayEpisodeTitle,
      })> _resolveAndLoadMultiSourceTracks({
    required String filePath,
    required String fileName,
    required int fileSize,
    required String fileHash16mb,
    required int durationSeconds,
    required LocalMediaFile? existing,
    required double? parsedEpisode,
    required bool forceRefreshComments,
    List<DanmakuSourceTrack> localTracks = const [],
    DanmakuTracksProgressCallback? onProgress,
  }) async {
    final candidates = <DandanSearchEpisodeItem>[];
    final seenEpisodeIds = <int>{};
    var resolvedSource = 'auto';
    String? subjectDisplayTitle;

    if (localTracks.isNotEmpty && onProgress != null) {
      onProgress(
        tracks: _sortTracks(localTracks),
        totalCandidates: localTracks.length,
        animeTitle: localTracks.first.animeTitle,
        episodeTitle: localTracks.first.episodeTitle,
      );
    }

    final authConfig = await _authConfigLoader?.call();
    final useCustomProxy = authConfig?.hasCustomProxy ?? false;
    final bgmSubjectId = existing?.bgmSubjectId;
    final targetEp = existing?.episodeSort ?? parsedEpisode;
    final hasValidEpisode = targetEp != null &&
        targetEp.isFinite &&
        (bgmSubjectId != null ? targetEp >= 0 : targetEp > 0);
    final hasConfirmedBangumiEpisode = bgmSubjectId != null && hasValidEpisode;
    // 未关联 Bangumi 的独立本地视频（直接拖入播放或在本地页点播），只要配置了远程弹幕源且能解析集号，也支持自动多源挂载
    final canAutoSearchUnboundVideo = bgmSubjectId == null &&
        hasValidEpisode &&
        authConfig != null &&
        authConfig.isConfigured;

    Future<void> tryMatchVideo() async {
      try {
        final matchResult = await _apiService.matchVideo(
          fileName: fileName,
          fileHash: fileHash16mb,
          fileSize: fileSize,
          videoDurationSeconds: durationSeconds,
        );
        if (matchResult.isMatched && matchResult.matches.isNotEmpty) {
          final best = matchResult.matches.first;
          if (seenEpisodeIds.add(best.episodeId)) {
            candidates.add(
              DandanSearchEpisodeItem(
                episodeId: best.episodeId,
                animeId: best.animeId,
                animeTitle: best.animeTitle,
                episodeTitle: best.episodeTitle,
              ),
            );
          }
        }
      } catch (_) {
        // 指纹匹配异常时继续执行后续匹配流程。
      }
    }

    // 3a. 官方直连时优先跑 /api/v2/match 16MB MD5 指纹；
    // 自定义 danmu_api 代理无官方 MD5 指纹库，若有明确集号则直接走番名多源搜索，省去冗余往返！
    if (!(useCustomProxy && (hasConfirmedBangumiEpisode || canAutoSearchUnboundVideo))) {
      await tryMatchVideo();
    }

    // 3b. 第二层检索：已关联 Bangumi 条目的视频优先以 Bangumi 元数据（ID / 标题 / 话数）驱动多平台弹幕匹配，
    // 未入库的独立本地视频走只读标题提示旁路兜底。
    var allowMovieOrOva = _movieOrOvaMarker.hasMatch(fileName);
    if (hasConfirmedBangumiEpisode ||
        (canAutoSearchUnboundVideo && (useCustomProxy || candidates.isEmpty))) {
      List<String> keywords = const [];
      if (bgmSubjectId != null) {
        final subject = await (_db.select(_db.animeSubjects)
              ..where((t) => t.bgmSubjectId.equals(bgmSubjectId)))
            .getSingleOrNull();
        subjectDisplayTitle =
            (subject?.titleCn != null && subject!.titleCn!.trim().isNotEmpty)
                ? subject.titleCn!.trim()
                : subject?.title;
        allowMovieOrOva = allowMovieOrOva ||
            subject?.totalEpisodes == 1 ||
            _movieOrOvaMarker.hasMatch(subject?.titleCn ?? '') ||
            _movieOrOvaMarker.hasMatch(subject?.title ?? '') ||
            _specialTitleMarker.hasMatch(subject?.titleCn ?? '') ||
            _specialTitleMarker.hasMatch(subject?.title ?? '');
        keywords = await _collectBangumiSubjectKeywords(bgmSubjectId);
      } else {
        keywords = await _collectUnboundVideoSearchKeywords(
          filePath: filePath,
          fileName: fileName,
          fileSize: fileSize,
          parsedEpisode: targetEp,
        );
        subjectDisplayTitle = keywords.firstOrNull;
      }

      var matchedItems = !forceRefreshComments
          ? _sessionMultiSourceCache[filePath]
          : null;

      if (matchedItems == null && keywords.isNotEmpty) {
        final epQuery = _formatEpisodeQuery(targetEp);
        for (final keyword in keywords) {
          final items = await _apiService.searchEpisodes(
            anime: keyword,
            episode: epQuery,
          );
          if (items.isEmpty) continue;
          final filtered = selectMultiPlatformEpisodes(
            items: items,
            queryKeyword: keyword,
            targetEpisode: targetEp,
            bgmSubjectId: bgmSubjectId,
            allowMovieOrOva: allowMovieOrOva,
          );
          if (filtered.isNotEmpty) {
            matchedItems = filtered;
            _sessionMultiSourceCache[filePath] = filtered;
            subjectDisplayTitle = keyword;
            if (candidates.isEmpty) {
              resolvedSource =
                  bgmSubjectId != null ? 'auto_search' : 'auto_unbound';
            }
            break;
          }
        }
      } else if (matchedItems != null && candidates.isEmpty) {
        resolvedSource = bgmSubjectId != null ? 'auto_search' : 'auto_unbound';
      }

      if (matchedItems != null) {
        for (final item in matchedItems) {
          if (seenEpisodeIds.add(item.episodeId)) {
            candidates.add(item);
          }
        }
      }

      // 若自定义代理下按番名未搜到任何候选，再兜底尝试一次文件名 matchVideo
      if (useCustomProxy && candidates.isEmpty) {
        await tryMatchVideo();
      }
    }

    if (candidates.isEmpty) {
      // 若之前数据库已有历史自动匹配的 dandanEpisodeId 且本次离线缓存可用，兜底读出缓存
      // （自定义代理的临时顺序 ID 如 10001..99999 跨番剧会撞号，禁止按正数临时 ID 兜底读缓存）。
      final prevEpId = existing?.dandanEpisodeId;
      if (prevEpId != null &&
          !forceRefreshComments &&
          (!useCustomProxy || prevEpId < 0)) {
        final cached = await _readValidCache(prevEpId);
        if (cached != null && cached.isNotEmpty) {
          final track = _buildTrack(
            id: 'ep:$prevEpId',
            episodeId: prevEpId,
            animeId: existing?.dandanAnimeId,
            platform: DanmakuPlatformMeta.other,
            animeTitle:
                subjectDisplayTitle ?? p.basenameWithoutExtension(fileName),
            episodeTitle: '已缓存弹幕',
            rawComments: cached,
            fromCache: true,
          );
          return (
            tracks: [track],
            source: existing?.matchSource ?? 'auto',
            displayAnimeTitle: subjectDisplayTitle,
            displayEpisodeTitle: null,
          );
        }
      }
      return (
        tracks: const <DanmakuSourceTrack>[],
        source: resolvedSource,
        displayAnimeTitle: subjectDisplayTitle,
        displayEpisodeTitle: null,
      );
    }

    // 3c. 增量拉取各平台弹幕池：
    // - 本地 24h SQLite 缓存命中的源毫秒级立即可用；
    // - 自定义 Serverless 代理（danmu_api 内存态 episodeIds）采用单连接顺序流式拉取，确保 100% 命中同一热实例避免并发冷启动 404，同时每到账一个源立即刷新 UI！
    var loadedTracks = await _fetchTracksIncremental(
      candidates,
      forceRefresh: forceRefreshComments,
      sequentialNetwork: useCustomProxy,
      useCustomProxy: useCustomProxy,
      subjectDisplayTitle: subjectDisplayTitle,
      localTracks: localTracks,
      onProgress: onProgress,
    );

    final allEmptyFromNetwork = loadedTracks.isNotEmpty &&
        loadedTracks.every((t) => !t.fromCache && t.comments.isEmpty);
    if (allEmptyFromNetwork && hasConfirmedBangumiEpisode) {
      _sessionMultiSourceCache.remove(filePath);
      final keywords = await _collectBangumiSubjectKeywords(bgmSubjectId);
      final epQuery = _formatEpisodeQuery(targetEp);
      for (final keyword in keywords) {
        final items = await _apiService.searchEpisodes(
          anime: keyword,
          episode: epQuery,
        );
        final refreshed = selectMultiPlatformEpisodes(
          items: items,
          queryKeyword: keyword,
          targetEpisode: targetEp,
          bgmSubjectId: bgmSubjectId,
          allowMovieOrOva: allowMovieOrOva,
        );
        if (refreshed.isNotEmpty) {
          _sessionMultiSourceCache[filePath] = refreshed;
          loadedTracks = await _fetchTracksIncremental(
            refreshed,
            forceRefresh: true,
            sequentialNetwork: useCustomProxy,
            useCustomProxy: useCustomProxy,
            subjectDisplayTitle: subjectDisplayTitle,
            localTracks: localTracks,
            onProgress: onProgress,
          );
          break;
        }
      }
    }

    final nonEmpty =
        loadedTracks.where((t) => t.comments.isNotEmpty).toList();
    final finalTracks = _sortTracks(
      nonEmpty.isNotEmpty ? nonEmpty : loadedTracks,
    );

    return (
      tracks: finalTracks,
      source: resolvedSource,
      displayAnimeTitle: subjectDisplayTitle,
      displayEpisodeTitle: finalTracks.firstOrNull?.episodeTitle,
    );
  }

  /// 单次多平台流式拉取的最大轨道数上限（完整覆盖 8 个动漫源 + 3 个国内平台源）。
  static const int maxMultiPlatformTrackCount = 12;

  static List<DanmakuSourceTrack> _sortTracks(List<DanmakuSourceTrack> tracks) {
    final copy = [...tracks];
    copy.sort((a, b) {
      final pa = DanmakuPlatformMeta.priorityForKey(a.platformKey);
      final pb = DanmakuPlatformMeta.priorityForKey(b.platformKey);
      if (pa != pb) return pa.compareTo(pb);
      return b.comments.length.compareTo(a.comments.length);
    });
    return copy;
  }

  Future<List<DanmakuSourceTrack>> _fetchTracksIncremental(
    List<DandanSearchEpisodeItem> items, {
    required bool forceRefresh,
    required bool sequentialNetwork,
    required bool useCustomProxy,
    String? subjectDisplayTitle,
    List<DanmakuSourceTrack> localTracks = const [],
    DanmakuTracksProgressCallback? onProgress,
  }) async {
    final capped = items.take(maxMultiPlatformTrackCount).toList();
    final totalCount = capped.length + localTracks.length;
    final loaded = <DanmakuSourceTrack>[];
    final uncachedItems = <DandanSearchEpisodeItem>[];

    void emitProgressIfAny() {
      if (onProgress == null) return;
      final nonEmpty = loaded.where((t) => t.comments.isNotEmpty).toList();
      final visible = _sortTracks([...localTracks, ...nonEmpty]);
      if (visible.isEmpty) return;
      onProgress(
        tracks: visible,
        totalCandidates: totalCount,
        animeTitle: subjectDisplayTitle ?? visible.first.animeTitle,
        episodeTitle: visible.first.episodeTitle,
      );
    }

    DanmakuSourceTrack buildFromItem(
      DandanSearchEpisodeItem item,
      List<DanmakuComment> comments, {
      required bool fromCache,
    }) {
      final platform = DanmakuPlatformMeta.detect(
        animeTitle: item.animeTitle,
        episodeTitle: item.episodeTitle,
      );
      return _buildTrack(
        id: 'ep:${item.episodeId}',
        episodeId: item.episodeId,
        animeId: item.animeId,
        platform: platform,
        animeTitle: _cleanDisplayAnimeTitle(item.animeTitle),
        episodeTitle: _cleanDisplayEpisodeTitle(item.episodeTitle),
        rawComments: comments,
        fromCache: fromCache,
      );
    }

    // 第一轮：优先毫秒级读出所有已命中 24h 本地 SQLite 缓存的平台轨道
    if (!forceRefresh) {
      for (final item in capped) {
        final cacheKey = resolveCacheKeyForItem(
          item,
          useCustomProxy: useCustomProxy,
        );
        final cached = await _readValidCache(cacheKey);
        if (cached != null && cached.isNotEmpty) {
          loaded.add(buildFromItem(item, cached, fromCache: true));
        } else {
          uncachedItems.add(item);
        }
      }
      if (loaded.isNotEmpty || localTracks.isNotEmpty) {
        emitProgressIfAny();
      }
    } else {
      uncachedItems.addAll(capped);
    }

    if (uncachedItems.isEmpty) {
      return loaded;
    }

    Future<void> fetchOneFromNetwork(DandanSearchEpisodeItem item) async {
      try {
        final cacheKey = resolveCacheKeyForItem(
          item,
          useCustomProxy: useCustomProxy,
        );
        final (comments, fromCache) = await loadCommentsByEpisodeId(
          item.episodeId,
          cacheKey: cacheKey,
          forceRefresh: true,
        ).timeout(const Duration(seconds: 8));
        final track = buildFromItem(item, comments, fromCache: fromCache);
        loaded.add(track);
        if (track.comments.isNotEmpty) {
          emitProgressIfAny();
        }
      } catch (_) {
        // 单个视频站超时或不可达时不阻塞其余弹幕源。
      }
    }

    // 第二轮：拉取未缓存平台（Serverless 自定义代理按优先级复用同一热实例顺序流式获取，官方直连并发获取）
    if (sequentialNetwork) {
      for (final item in uncachedItems) {
        await fetchOneFromNetwork(item);
      }
    } else {
      await Future.wait(uncachedItems.map(fetchOneFromNetwork));
    }

    return loaded;
  }

  static String _cleanDisplayAnimeTitle(String raw) {
    return raw.replaceAll(_titleMetaNoise, '').trim();
  }

  static String _cleanDisplayEpisodeTitle(String raw) {
    return raw
        .replaceFirst(RegExp(r'^[\[【][^\]】]+[\]】]\s*'), '')
        .trim();
  }

  static String _formatEpisodeQuery(double episode) {
    final rounded = episode.round();
    if ((episode - rounded).abs() < 1e-6) {
      return rounded.toString();
    }
    return episode.toString();
  }

  /// 查询用于手动搜索弹窗预填或播放页标题展示的最佳番名与集数。
  Future<({String keyword, String? episode, String? bangumiTitle})>
      suggestSearchQuery(
    String filePath, {
    double? parsedEpisode,
  }) async {
    final fileName = p.basename(filePath);
    final existing = await (_db.select(_db.localMediaFiles)
          ..where((t) => t.filePath.equals(filePath)))
        .getSingleOrNull();
    String? bangumiTitle;
    if (existing?.bgmSubjectId != null) {
      final subject = await (_db.select(_db.animeSubjects)
            ..where((t) => t.bgmSubjectId.equals(existing!.bgmSubjectId!)))
          .getSingleOrNull();
      if (subject != null) {
        bangumiTitle =
            (subject.titleCn != null && subject.titleCn!.trim().isNotEmpty)
                ? subject.titleCn!.trim()
                : subject.title;
      }
    }
    final keywords = await _collectSearchKeywords(
      filePath: filePath,
      fileName: fileName,
      fileSize: existing?.fileSize ?? 0,
      parsedEpisode: parsedEpisode,
      bgmSubjectId: existing?.bgmSubjectId,
    );
    final ep = existing?.episodeSort ?? parsedEpisode;
    return (
      keyword: keywords.isNotEmpty
          ? keywords.first
          : p.basenameWithoutExtension(fileName),
      episode: (ep != null && ep.isFinite && ep >= 0)
          ? _formatEpisodeQuery(ep)
          : null,
      bangumiTitle: bangumiTitle,
    );
  }

  Future<List<String>> _collectBangumiSubjectKeywords(int bgmSubjectId) async {
    final subject = await (_db.select(_db.animeSubjects)
          ..where((t) => t.bgmSubjectId.equals(bgmSubjectId)))
        .getSingleOrNull();
    if (subject == null) return const [];
    final seen = <String>{};
    final result = <String>[];
    for (final raw in [subject.titleCn, subject.title]) {
      final cleaned = raw?.trim() ?? '';
      if (cleaned.length >= 2 && seen.add(cleaned.toLowerCase())) {
        result.add(cleaned);
      }
    }
    return result;
  }

  Future<List<String>> _collectSearchKeywords({
    required String filePath,
    required String fileName,
    required int fileSize,
    required double? parsedEpisode,
    required int? bgmSubjectId,
  }) async {
    final seen = <String>{};
    final result = <String>[];
    void addCandidate(String? raw) {
      final cleaned = raw?.trim() ?? '';
      if (cleaned.length < 2) return;
      if (seen.add(cleaned.toLowerCase())) {
        result.add(cleaned);
      }
    }

    if (bgmSubjectId != null) {
      for (final kw in await _collectBangumiSubjectKeywords(bgmSubjectId)) {
        addCandidate(kw);
      }
    }

    final groups = VideoGroup.split([
      ScannedVideoFile(
        filePath: filePath,
        fileName: fileName,
        fileSize: fileSize,
        parsedEpisode: parsedEpisode,
      ),
    ]);
    if (groups.isNotEmpty) {
      addCandidate(groups.first.keyword);
    }

    return result;
  }

  /// 为尚未在媒体库绑定 Bangumi 的本地视频提取检索番名（若存在英日文罗马音标题，尝试通过 Bangumi 搜索只读补全中文番名）。
  Future<List<String>> _collectUnboundVideoSearchKeywords({
    required String filePath,
    required String fileName,
    required int fileSize,
    required double? parsedEpisode,
  }) async {
    final baseKeywords = await _collectSearchKeywords(
      filePath: filePath,
      fileName: fileName,
      fileSize: fileSize,
      parsedEpisode: parsedEpisode,
      bgmSubjectId: null,
    );
    if (baseKeywords.isEmpty) return const [];

    final seen = <String>{};
    final merged = <String>[];
    void addUnique(String? raw) {
      final cleaned = raw?.trim() ?? '';
      if (cleaned.length >= 2 && seen.add(cleaned.toLowerCase())) {
        merged.add(cleaned);
      }
    }

    final resolver = _titleHintResolver;
    if (resolver != null) {
      for (final raw in baseKeywords) {
        final cacheKey = raw.toLowerCase();
        var hints = _sessionTitleHintCache[cacheKey];
        if (hints == null) {
          try {
            hints = await resolver(raw).timeout(const Duration(seconds: 4));
            _sessionTitleHintCache[cacheKey] = hints;
          } catch (_) {
            hints = const [];
          }
        }
        for (final h in hints) {
          addUnique(h);
        }
      }
    }

    for (final raw in baseKeywords) {
      addUnique(raw);
    }
    return merged;
  }

  // ==================== 多阶段多平台番剧匹配器（参考 Kazumi / Animeko） ====================

  static final RegExp _epNumInTitle = RegExp(
    r'(?:第\s*0*(\d+(?:\.\d+)?)\s*[集话話回期]|(?:^|[\s》】\]])0*(\d{1,3}(?:\.\d+)?)(?=$|\s|[^\d.季期部]))',
  );
  static final RegExp _titleMetaNoise = RegExp(
    r'\s*(?:[（(]仅限[^)）]*地区[)）]|[（(]僅限[^)）]*地區[)）]|[（(](?:(?:19|20)\d{2}|n/a)[)）]|【[^】]*】|\bfrom\s+\w+).*$',
    caseSensitive: false,
  );
  static final RegExp _regionTag = RegExp(
    r'[（(](?:仅限|僅限)[^)）]*(?:地区|地區)[)）]',
  );
  static final RegExp _seasonOneSuffix = RegExp(
    r'(?:\s*第\s*[一1]\s*[季期部]|\s*season\s*0?1\b|\s*\bs0?1\b)',
    caseSensitive: false,
  );
  static final RegExp _explicitSeason = RegExp(
    r'(?:第\s*([一二三四五六七八九十\d]+)\s*[季期部]|season\s*0?(\d+)|\bs0?(\d+)\b|part\s*0?(\d+))',
    caseSensitive: false,
  );
  static final RegExp _pvOrExtraMarker = RegExp(
    r'(?:\bpv\b|预告|先行|特别剪辑|总集篇|真实版4d|\bcm\b)',
    caseSensitive: false,
  );
  static final RegExp _movieOrOvaMarker = RegExp(
    r'(?:剧场版|劇場版|\bmovie\b|\bova\b|\boad\b)',
    caseSensitive: false,
  );
  static final RegExp _specialTitleMarker = RegExp(
    r'(?:^|[\s:：·\-_])(?:EX|SP|OVA|OAD)(?:$|[\s:：·\-_\d])',
    caseSensitive: false,
  );
  static final RegExp _sequelTagNoise = RegExp(r'\s*[（(]续篇[)）]');
  static final RegExp _sequelHint = RegExp(
    r'(?:lv\.?\s*[2-9]|2nd|3rd|4th|\b(?:ii|iii|iv)\b|\bex\b|续篇|续集|第二|第三|第四)',
    caseSensitive: false,
  );
  static final RegExp _dubVariantMarker = RegExp(
    r'(?:粤语|中配|国语|台配|英语版|动态漫)',
    caseSensitive: false,
  );

  static int? _parseChineseOrArabicInt(String raw) {
    final direct = int.tryParse(raw);
    if (direct != null) return direct;
    const map = {
      '一': 1,
      '二': 2,
      '三': 3,
      '四': 4,
      '五': 5,
      '六': 6,
      '七': 7,
      '八': 8,
      '九': 9,
      '十': 10,
    };
    return map[raw];
  }

  static int? _extractSeasonNumber(String title) {
    final m = _explicitSeason.firstMatch(title);
    if (m == null) return null;
    final token = m.group(1) ?? m.group(2) ?? m.group(3) ?? m.group(4);
    return token == null ? null : _parseChineseOrArabicInt(token);
  }

  /// 将「作品原名」与「作品 第一季 / 第1季 / Season 1（仅限港澳台地区）」统一归一化为可比基准名。
  static String _normalizeSeasonBaseTitle(
    String raw, {
    required int season,
    bool stripSequelTag = false,
  }) {
    var s = raw
        .replaceAll(_regionTag, '')
        .replaceAll(_titleMetaNoise, '');
    if (stripSequelTag) {
      s = s.replaceAll(_sequelTagNoise, '');
    }
    if (season == 1) {
      s = s.replaceAll(_seasonOneSuffix, '');
    }
    return s
        .replaceAll(RegExp(r'[\s:：·･\-—~～!！?？《》「」]+'), '')
        .toLowerCase();
  }

  /// 多阶段筛选并按平台分组返回同季同集的所有优质弹幕源（每个平台选出最精准的 1 条）：
  /// - 优先支持 Bangumi Subject ID 精确锁定（如 `animeko` 源直接使用 `bgmSubjectId` 作为 `animeId`）；
  /// - 当目标作品或文件属于 OVA / 剧场版 / EX 续篇时，不再误杀 `【OVA】` 与 `(续篇)` 标签候选。
  static List<DandanSearchEpisodeItem> selectMultiPlatformEpisodes({
    required List<DandanSearchEpisodeItem> items,
    required String queryKeyword,
    required double targetEpisode,
    int? bgmSubjectId,
    bool allowMovieOrOva = false,
  }) {
    if (items.isEmpty) return const [];

    final querySeason = _extractSeasonNumber(queryKeyword) ?? 1;
    final effectiveAllowMovieOrOva = allowMovieOrOva ||
        _movieOrOvaMarker.hasMatch(queryKeyword) ||
        _specialTitleMarker.hasMatch(queryKeyword);
    final queryAllowsSequel = querySeason > 1 ||
        effectiveAllowMovieOrOva ||
        _sequelHint.hasMatch(queryKeyword);
    final queryIsDub = _dubVariantMarker.hasMatch(queryKeyword);
    final cleanQueryBase = _normalizeSeasonBaseTitle(
      queryKeyword,
      season: querySeason,
      stripSequelTag: true,
    );

    final bestPerPlatform =
        <String, ({DandanSearchEpisodeItem item, int score})>{};

    for (final item in items) {
      final platform = DanmakuPlatformMeta.detect(
        animeTitle: item.animeTitle,
        episodeTitle: item.episodeTitle,
      );
      final rawTitleNoMeta = item.animeTitle
          .replaceAll(_regionTag, '')
          .replaceAll(_titleMetaNoise, '')
          .trim();
      final combined = '$rawTitleNoMeta ${item.episodeTitle}';

      // Stage 3（前置分集核验）：若分集标题明确带有集号，必须与目标集号一致，排除如 第25话/第48话
      final epTitleClean = _cleanDisplayEpisodeTitle(item.episodeTitle)
          .replaceAll(RegExp(r'第\s*\d+\s*[季期部]'), '');
      final epMatch = _epNumInTitle.firstMatch(epTitleClean);
      var epExact = false;
      if (epMatch != null) {
        final numStr = epMatch.group(1) ?? epMatch.group(2);
        final parsed = numStr == null ? null : double.tryParse(numStr);
        if (parsed != null) {
          if ((parsed - targetEpisode).abs() > 1e-6) {
            continue;
          }
          epExact = true;
        }
      }

      // 精确 Bangumi Subject ID 直配通道（animeko 源的 animeId 与 Bangumi Subject ID 一一对应），
      // 绕开中译差异、`【OVA】` 与 `(续篇)` 标签引起的标题误杀。
      final isExactBangumiIdMatch = bgmSubjectId != null &&
          item.animeId == bgmSubjectId &&
          platform.key == 'animeko';

      int score;
      if (isExactBangumiIdMatch) {
        if (_pvOrExtraMarker.hasMatch(item.episodeTitle)) continue;
        if (!queryIsDub && _dubVariantMarker.hasMatch(combined)) continue;
        score = 300 + (epExact ? 40 : 0);
      } else {
        // Stage 1: 严格排除 PV/预告/总集篇、未请求的剧场版/OVA 与配音方言变体
        if (_pvOrExtraMarker.hasMatch(combined)) continue;
        if (!effectiveAllowMovieOrOva &&
            (_movieOrOvaMarker.hasMatch(item.animeTitle) ||
                _movieOrOvaMarker.hasMatch(item.episodeTitle))) {
          continue;
        }
        if (!queryIsDub && _dubVariantMarker.hasMatch(combined)) continue;

        // Stage 2: 严格季度一致性（"第一季/第1季" 与无季号原名等价为 Season 1；严禁串入第二季或 0 剧场版）
        final candSeason = _extractSeasonNumber(rawTitleNoMeta) ??
            _extractSeasonNumber(item.episodeTitle) ??
            1;
        if (candSeason != querySeason) continue;
        if (!queryAllowsSequel && _sequelTagNoise.hasMatch(rawTitleNoMeta)) {
          continue;
        }

        // Stage 4: 基准标题相似度打分（杜绝 `咒术回战 0` 或 `咒术回战 死灭回游` 混入 `咒术回战` 第一季）
        final candBase = _normalizeSeasonBaseTitle(
          item.animeTitle,
          season: querySeason,
          stripSequelTag: queryAllowsSequel,
        );
        score = 0;
        if (candBase == cleanQueryBase) {
          score += 120;
        } else if (querySeason > 1 && candBase.contains(cleanQueryBase)) {
          score += 70;
        } else {
          // 第一季要求去掉 "第一季/年份/地区" 后基准名严格相等，防止续作副标题或剧场版 0 串番
          continue;
        }

        if (epExact) score += 40;
        // 同平台内略微优先非地区受限条目（若港澳台与大陆同在，优先正片主条目）
        if (!_regionTag.hasMatch(item.animeTitle)) score += 5;
      }

      final mapKey = platform.key == 'other'
          ? 'other:${item.episodeId}'
          : platform.key;
      final prev = bestPerPlatform[mapKey];
      if (prev == null || score > prev.score) {
        bestPerPlatform[mapKey] = (item: item, score: score);
      }
    }

    final sorted = bestPerPlatform.values.toList()
      ..sort((a, b) {
        final pa = DanmakuPlatformMeta.detect(
          animeTitle: a.item.animeTitle,
          episodeTitle: a.item.episodeTitle,
        ).priority;
        final pb = DanmakuPlatformMeta.detect(
          animeTitle: b.item.animeTitle,
          episodeTitle: b.item.episodeTitle,
        ).priority;
        if (pa != pb) return pa.compareTo(pb);
        return b.score.compareTo(a.score);
      });

    return sorted.map((e) => e.item).toList();
  }

  /// 将用户在搜索弹窗中选中的单个弹幕源加载为一个 `DanmakuSourceTrack`（可用于追加合并或单独重绑）。
  Future<DanmakuSourceTrack> loadTrackForSearchItem(
    DandanSearchEpisodeItem selected,
  ) async {
    final useCustomProxy = await _isCustomProxyActive();
    final cacheKey = resolveCacheKeyForItem(
      selected,
      useCustomProxy: useCustomProxy,
    );
    final (comments, fromCache) = await loadCommentsByEpisodeId(
      selected.episodeId,
      cacheKey: cacheKey,
    );
    final platform = DanmakuPlatformMeta.detect(
      animeTitle: selected.animeTitle,
      episodeTitle: selected.episodeTitle,
    );
    return _buildTrack(
      id: 'ep:${selected.episodeId}',
      episodeId: selected.episodeId,
      animeId: selected.animeId,
      platform: platform,
      animeTitle: _cleanDisplayAnimeTitle(selected.animeTitle),
      episodeTitle: _cleanDisplayEpisodeTitle(selected.episodeTitle),
      rawComments: comments,
      fromCache: fromCache,
    );
  }

  /// Manually re-binds a local file to a chosen DanDanPlay episode and marks
  /// `match_source = 'manual'` so automatic rescans never overwrite it.
  Future<DanmakuLoadResult> manualBindEpisode({
    required String filePath,
    required String fileHash16mb,
    required int durationSeconds,
    required DandanSearchEpisodeItem selected,
  }) async {
    final file = File(filePath);
    final fileSize = file.existsSync() ? file.lengthSync() : 0;
    final fileName = p.basename(filePath);

    await _upsertLocalMediaFile(
      filePath: filePath,
      fileName: fileName,
      fileSize: fileSize,
      fileHash16mb: fileHash16mb,
      durationMs: durationSeconds * 1000,
      dandanAnimeId: selected.animeId,
      dandanEpisodeId: selected.episodeId,
      matchSource: 'manual',
    );

    final track = await loadTrackForSearchItem(selected);

    return DanmakuLoadResult(
      dandanEpisodeId: selected.episodeId,
      dandanAnimeId: selected.animeId,
      comments: track.comments,
      tracks: [track],
      fromCache: track.fromCache,
      matchSource: 'manual',
      animeTitle: track.animeTitle,
      episodeTitle: track.episodeTitle,
    );
  }

  Future<List<DandanSearchEpisodeItem>> searchEpisodes({
    required String anime,
    String? episode,
  }) {
    return _apiService.searchEpisodes(anime: anime, episode: episode);
  }

  /// 弹幕缓存 gzip+base64 压缩载荷前缀（与历史明文 JSON/XML 缓存 100% 向前兼容，无需改动表结构）。
  static const String gzipCachePrefix = 'gz64:';

  /// 将原始弹幕响应文本做 gzip 压缩后编码为紧凑字符串；若极短内容压缩后反而更长则保留原文。
  static String encodeCachePayload(String rawText) {
    if (rawText.length < 128) return rawText;
    try {
      final compressed = gzip.encode(utf8.encode(rawText));
      final encoded = '$gzipCachePrefix${base64Encode(compressed)}';
      return encoded.length < rawText.length ? encoded : rawText;
    } catch (_) {
      return rawText;
    }
  }

  /// 解码缓存载荷：自动识别 `gz64:` 压缩格式并透明兼容历史明文缓存。
  static String decodeCachePayload(String stored) {
    if (!stored.startsWith(gzipCachePrefix)) return stored;
    try {
      final bytes = base64Decode(stored.substring(gzipCachePrefix.length));
      return utf8.decode(gzip.decode(bytes));
    } catch (_) {
      return stored;
    }
  }

  Future<List<DanmakuComment>?> _readValidCache(int episodeId) async {
    final cached = await (_db.select(_db.danmakuCache)
          ..where((t) => t.dandanEpisodeId.equals(episodeId)))
        .getSingleOrNull();
    if (cached == null) return null;
    final age = DateTime.now().difference(cached.fetchedAt);
    if (age >= AppConstants.danmakuCacheTtl) {
      // 命中已过期缓存时顺手删除，避免僵尸行长期滞留
      await (_db.delete(_db.danmakuCache)
            ..where((t) => t.dandanEpisodeId.equals(episodeId)))
          .go();
      return null;
    }
    final decoded = decodeCachePayload(cached.commentsJson);
    return DanmakuParser.parseCommentsAuto(decoded);
  }

  Future<(List<DanmakuComment>, bool)> loadCommentsByEpisodeId(
    int episodeId, {
    int? cacheKey,
    bool forceRefresh = false,
  }) async {
    final effectiveKey = cacheKey ?? episodeId;
    if (!forceRefresh) {
      final cached = await _readValidCache(effectiveKey);
      if (cached != null && cached.isNotEmpty) {
        return (cached, true);
      }
    }

    final rawContent = await _apiService.fetchCommentsRawJson(episodeId);
    final parsed = await DanmakuParser.parseCommentsAuto(rawContent);

    // 仅在获取到有效弹幕时才写入 24h 压缩缓存，防止 Serverless 冷启动空响应污染缓存。
    if (parsed.isNotEmpty) {
      final payload = encodeCachePayload(rawContent);
      await _db.into(_db.danmakuCache).insertOnConflictUpdate(
            DanmakuCacheCompanion.insert(
              dandanEpisodeId: Value(effectiveKey),
              commentsJson: payload,
              commentCount: parsed.length,
              fetchedAt: Value(DateTime.now()),
            ),
          );
      unawaited(_trimExcessCacheEntries());
    }

    return (parsed, false);
  }

  Future<int> _trimExcessCacheEntries({
    int maxEntries = AppConstants.danmakuCacheMaxEntries,
  }) async {
    try {
      final all = await (_db.select(_db.danmakuCache)
            ..orderBy([(t) => OrderingTerm.desc(t.fetchedAt)]))
          .get();
      if (all.length <= maxEntries) return 0;
      final staleIds = [
        for (final row in all.skip(maxEntries)) row.dandanEpisodeId,
      ];
      return await (_db.delete(_db.danmakuCache)
            ..where((t) => t.dandanEpisodeId.isIn(staleIds)))
          .go();
    } catch (_) {
      return 0;
    }
  }

  /// 应用启动后在后台空闲期执行的自动维护任务：
  /// 1. 清理已超过 24 小时 TTL 的过期弹幕缓存；
  /// 2. 若仍超出上限（默认 100 条弹幕池），按最近拉取时间淘汰最旧条目；
  /// 3. 将尚未过期的历史明文弹幕缓存平滑压缩为 gzip 格式；
  /// 4. 清理超过 7 天已完成同步的 `sync_queue` 历史记录；
  /// 5. 启用 SQLite 增量空间回收（`auto_vacuum = INCREMENTAL`）并回收空闲页。
  Future<DanmakuCacheMaintenanceReport> runCacheMaintenance({
    DateTime? nowOverride,
    int maxEntries = AppConstants.danmakuCacheMaxEntries,
  }) async {
    final now = nowOverride ?? DateTime.now();
    var expiredDeleted = 0;
    var excessDeleted = 0;
    var migratedCompressed = 0;
    var staleSyncDeleted = 0;
    var vacuumed = false;

    try {
      final cutoff = now.subtract(AppConstants.danmakuCacheTtl);
      expiredDeleted = await (_db.delete(_db.danmakuCache)
            ..where((t) => t.fetchedAt.isSmallerOrEqualValue(cutoff)))
          .go();

      // 若使用自定义 danmu_api 代理，同步清理旧版本以临时顺序号 (10000..99999) 落盘的易撞号缓存
      if (await _isCustomProxyActive()) {
        expiredDeleted += await (_db.delete(_db.danmakuCache)
              ..where(
                (t) =>
                    t.dandanEpisodeId.isBiggerThanValue(0) &
                    t.dandanEpisodeId.isSmallerThanValue(100000),
              ))
            .go();
      }

      excessDeleted = await _trimExcessCacheEntries(maxEntries: maxEntries);

      // 将未过期的历史明文缓存平滑压缩为 gzip
      final surviving = await _db.select(_db.danmakuCache).get();
      for (final row in surviving) {
        if (row.commentsJson.startsWith(gzipCachePrefix)) continue;
        final compressed = encodeCachePayload(row.commentsJson);
        if (compressed != row.commentsJson) {
          await (_db.update(_db.danmakuCache)
                ..where(
                  (t) => t.dandanEpisodeId.equals(row.dandanEpisodeId),
                ))
              .write(DanmakuCacheCompanion(commentsJson: Value(compressed)));
          migratedCompressed += 1;
        }
      }

      // 顺手清理超过 7 天且已完成的 sync_queue 历史行
      final syncCutoff = now.subtract(const Duration(days: 7));
      staleSyncDeleted = await (_db.delete(_db.syncQueue)
            ..where(
              (t) =>
                  t.status.equals('done') &
                  t.createdAt.isSmallerOrEqualValue(syncCutoff),
            ))
          .go();

      // 回收 SQLite 空闲碎片页：首次自动开启增量回收并压缩一次，后续仅轻量执行 incremental_vacuum
      final freelistRow =
          await _db.customSelect('PRAGMA freelist_count').getSingleOrNull();
      final freelistPages =
          freelistRow?.read<int>('freelist_count') ?? 0;
      final autoVacuumRow =
          await _db.customSelect('PRAGMA auto_vacuum').getSingleOrNull();
      final autoVacuumMode =
          autoVacuumRow?.read<int>('auto_vacuum') ?? 0;

      final mutated = expiredDeleted > 0 ||
          excessDeleted > 0 ||
          migratedCompressed > 0 ||
          staleSyncDeleted > 0;

      if (autoVacuumMode != 2 && (mutated || freelistPages > 16)) {
        await _db.customStatement('PRAGMA auto_vacuum = INCREMENTAL');
        await _db.customStatement('VACUUM');
        vacuumed = true;
      } else if (freelistPages > 0) {
        await _db.customStatement('PRAGMA incremental_vacuum');
        vacuumed = true;
      }
    } catch (_) {}

    return DanmakuCacheMaintenanceReport(
      expiredDeleted: expiredDeleted,
      excessDeleted: excessDeleted,
      migratedCompressed: migratedCompressed,
      staleSyncDeleted: staleSyncDeleted,
      vacuumed: vacuumed,
    );
  }

  Future<void> _upsertLocalMediaFile({
    required String filePath,
    required String fileName,
    required int fileSize,
    required String fileHash16mb,
    required int durationMs,
    int? dandanAnimeId,
    int? dandanEpisodeId,
    double? episodeSort,
    String? matchSource,
  }) async {
    final existing = await (_db.select(_db.localMediaFiles)
          ..where((t) => t.filePath.equals(filePath)))
        .getSingleOrNull();

    if (existing == null) {
      await _db.into(_db.localMediaFiles).insert(
            LocalMediaFilesCompanion.insert(
              filePath: filePath,
              fileName: fileName,
              fileSize: fileSize,
              fileHash16mb: fileHash16mb,
              durationMs: Value(durationMs),
              dandanAnimeId: Value(dandanAnimeId),
              dandanEpisodeId: Value(dandanEpisodeId),
              episodeSort: Value(episodeSort),
              matchSource: Value(matchSource ?? 'auto'),
              lastPlayedAt: Value(DateTime.now()),
            ),
          );
      return;
    }

    final shouldUpdateBinding =
        matchSource == 'manual' || existing.matchSource != 'manual';

    await (_db.update(_db.localMediaFiles)
          ..where((t) => t.id.equals(existing.id)))
        .write(
      LocalMediaFilesCompanion(
        fileSize: fileSize > 0 ? Value(fileSize) : const Value.absent(),
        fileHash16mb: fileHash16mb.isNotEmpty
            ? Value(fileHash16mb)
            : const Value.absent(),
        durationMs: durationMs > 0 ? Value(durationMs) : const Value.absent(),
        episodeSort: (existing.episodeSort == null && episodeSort != null)
            ? Value(episodeSort)
            : const Value.absent(),
        dandanAnimeId: shouldUpdateBinding && dandanAnimeId != null
            ? Value(dandanAnimeId)
            : const Value.absent(),
        dandanEpisodeId: shouldUpdateBinding && dandanEpisodeId != null
            ? Value(dandanEpisodeId)
            : const Value.absent(),
        matchSource: shouldUpdateBinding && matchSource != null
            ? Value(matchSource)
            : const Value.absent(),
        lastPlayedAt: Value(DateTime.now()),
      ),
    );
  }
}

final danmakuRepositoryProvider = Provider<DanmakuRepository>((ref) {
  final bangumiApi = ref.watch(bangumiApiServiceProvider);
  return DanmakuRepository(
    db: ref.watch(appDatabaseProvider),
    apiService: ref.watch(dandanApiServiceProvider),
    authConfigLoader:
        ref.watch(settingsRepositoryProvider).loadDandanAuthConfig,
    titleHintResolver: (rawKeyword) async {
      final subjects = await bangumiApi.searchAnime(rawKeyword);
      if (subjects.isEmpty) return const [];
      final top = subjects.first;
      return [
        if (top.nameCn != null && top.nameCn!.trim().isNotEmpty)
          top.nameCn!.trim(),
        if (top.name.trim().isNotEmpty) top.name.trim(),
      ];
    },
  );
});
