import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/danmaku_repository.dart';
import '../domain/danmaku_models.dart';

class DanmakuState {
  const DanmakuState({
    this.comments = const [],
    this.tracks = const [],
    this.dandanEpisodeId,
    this.dandanAnimeId,
    this.animeTitle,
    this.episodeTitle,
    this.matchSource,
    this.fromCache = false,
    this.isLoading = false,
    this.pendingTrackTotal = 0,
    this.errorMessage,
    this.config = const DanmakuDisplayConfig(),
  });

  final List<DanmakuComment> comments;
  final List<DanmakuSourceTrack> tracks;
  final int? dandanEpisodeId;
  final int? dandanAnimeId;
  final String? animeTitle;
  final String? episodeTitle;
  final String? matchSource;
  final bool fromCache;
  final bool isLoading;
  final int pendingTrackTotal;
  final String? errorMessage;
  final DanmakuDisplayConfig config;

  int get enabledTrackCount => tracks.where((t) => t.enabled).length;

  DanmakuState copyWith({
    List<DanmakuComment>? comments,
    List<DanmakuSourceTrack>? tracks,
    int? dandanEpisodeId,
    bool clearEpisode = false,
    int? dandanAnimeId,
    String? animeTitle,
    String? episodeTitle,
    String? matchSource,
    bool? fromCache,
    bool? isLoading,
    int? pendingTrackTotal,
    String? errorMessage,
    bool clearError = false,
    DanmakuDisplayConfig? config,
  }) {
    return DanmakuState(
      comments: comments ?? this.comments,
      tracks: tracks ?? this.tracks,
      dandanEpisodeId:
          clearEpisode ? null : (dandanEpisodeId ?? this.dandanEpisodeId),
      dandanAnimeId:
          clearEpisode ? null : (dandanAnimeId ?? this.dandanAnimeId),
      animeTitle: clearEpisode ? null : (animeTitle ?? this.animeTitle),
      episodeTitle: clearEpisode ? null : (episodeTitle ?? this.episodeTitle),
      matchSource: clearEpisode ? null : (matchSource ?? this.matchSource),
      fromCache: fromCache ?? this.fromCache,
      isLoading: isLoading ?? this.isLoading,
      pendingTrackTotal: pendingTrackTotal ?? this.pendingTrackTotal,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      config: config ?? this.config,
    );
  }
}

final danmakuControllerProvider =
    NotifierProvider<DanmakuControllerNotifier, DanmakuState>(
  DanmakuControllerNotifier.new,
);

class DanmakuControllerNotifier extends Notifier<DanmakuState> {
  String? _activeFilePath;
  String? _activeFileHash;
  int _activeDurationSeconds = 0;
  double? _activeParsedEpisode;

  @override
  DanmakuState build() => const DanmakuState();

  void resetForNewFile() {
    _activeFilePath = null;
    _activeFileHash = null;
    _activeDurationSeconds = 0;
    _activeParsedEpisode = null;
    state = DanmakuState(config: state.config);
  }

  /// 追加挂载本地 `.xml` / `.json` 弹幕作为一个独立来源轨道，并与现有已启用源自动合并。
  Future<int> loadExternalDanmakuFile(String danmakuFilePath) async {
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      final repo = ref.read(danmakuRepositoryProvider);
      final result = await repo.loadExternalDanmakuFile(danmakuFilePath);
      final newTrack = result.tracks.first;
      final updatedTracks = [
        newTrack,
        ...state.tracks.where((t) => t.id != newTrack.id),
      ];
      state = state.copyWith(
        isLoading: false,
        tracks: updatedTracks,
        comments: DanmakuLoadResult.mergeEnabledTracks(updatedTracks),
        dandanEpisodeId: state.dandanEpisodeId ?? 0,
        animeTitle: state.animeTitle ?? result.animeTitle,
        episodeTitle: state.episodeTitle ?? result.episodeTitle,
        matchSource: state.matchSource ?? result.matchSource,
        clearError: true,
      );
      return newTrack.comments.length;
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        errorMessage: '读取本地弹幕文件失败: $e',
      );
      return 0;
    }
  }

  Future<void> loadForFile({
    required String filePath,
    required String fileHash16mb,
    required int durationSeconds,
    double? parsedEpisode,
    bool forceRefresh = false,
  }) async {
    _activeFilePath = filePath;
    _activeFileHash = fileHash16mb;
    _activeDurationSeconds = durationSeconds;
    _activeParsedEpisode = parsedEpisode;

    state = state.copyWith(
      isLoading: true,
      pendingTrackTotal: 0,
      clearError: true,
      comments: forceRefresh ? state.comments : const [],
      tracks: forceRefresh ? state.tracks : const [],
    );

    try {
      final repo = ref.read(danmakuRepositoryProvider);
      final result = await repo.loadForLocalFile(
        filePath: filePath,
        fileHash16mb: fileHash16mb,
        durationSeconds: durationSeconds,
        parsedEpisode: parsedEpisode,
        forceRefreshComments: forceRefresh,
        onProgress: ({
          required tracks,
          required totalCandidates,
          animeTitle,
          episodeTitle,
        }) {
          if (_activeFilePath != filePath) return;
          // 保留用户在增量加载期间已手动切换过的单源启用状态
          final prevEnabledById = {
            for (final t in state.tracks) t.id: t.enabled,
          };
          final mergedTracks = [
            for (final t in tracks)
              if (prevEnabledById.containsKey(t.id) &&
                  prevEnabledById[t.id] != t.enabled)
                t.copyWith(enabled: prevEnabledById[t.id])
              else
                t,
          ];
          final primary = mergedTracks.firstOrNull;
          state = state.copyWith(
            isLoading: true,
            pendingTrackTotal: totalCandidates,
            tracks: mergedTracks,
            comments: DanmakuLoadResult.mergeEnabledTracks(mergedTracks),
            dandanEpisodeId: primary?.episodeId,
            dandanAnimeId: primary?.animeId,
            animeTitle: animeTitle ?? state.animeTitle,
            episodeTitle: episodeTitle ?? state.episodeTitle,
            clearError: true,
          );
        },
      );

      if (_activeFilePath != filePath) return;

      if (result == null) {
        state = state.copyWith(
          isLoading: false,
          pendingTrackTotal: 0,
          clearEpisode: true,
          comments: const [],
          tracks: const [],
          errorMessage: '未自动匹配到弹幕，可在右侧「+ 搜索添加源」手动添加，或拖入本地 .xml 弹幕',
        );
        return;
      }

      if (result.skippedUnconfigured) {
        state = state.copyWith(
          isLoading: false,
          pendingTrackTotal: 0,
          clearEpisode: true,
          comments: const [],
          tracks: const [],
          clearError: true,
        );
        return;
      }

      final prevEnabledById = {
        for (final t in state.tracks) t.id: t.enabled,
      };
      final finalTracks = [
        for (final t in result.tracks)
          if (prevEnabledById.containsKey(t.id) &&
              prevEnabledById[t.id] != t.enabled)
            t.copyWith(enabled: prevEnabledById[t.id])
          else
            t,
      ];

      state = state.copyWith(
        isLoading: false,
        pendingTrackTotal: finalTracks.length,
        comments: DanmakuLoadResult.mergeEnabledTracks(finalTracks),
        tracks: finalTracks,
        dandanEpisodeId: result.dandanEpisodeId,
        dandanAnimeId: result.dandanAnimeId,
        animeTitle: result.animeTitle,
        episodeTitle: result.episodeTitle,
        matchSource: result.matchSource,
        fromCache: result.fromCache,
        clearError: true,
      );
    } catch (e) {
      if (_activeFilePath != filePath) return;
      state = state.copyWith(
        isLoading: false,
        pendingTrackTotal: 0,
        errorMessage: '弹幕加载失败（请检查弹幕服务或网络配置）: $e',
      );
    }
  }

  /// 切换某个弹幕源的启用/停用状态，并实时重算合并弹幕池。
  void toggleTrackEnabled(String trackId, bool enabled) {
    final updated = [
      for (final track in state.tracks)
        if (track.id == trackId) track.copyWith(enabled: enabled) else track,
    ];
    state = state.copyWith(
      tracks: updated,
      comments: DanmakuLoadResult.mergeEnabledTracks(updated),
    );
  }

  /// 从当前剧集的弹幕源列表中移除指定弹幕源，并实时重算合并弹幕池。
  void removeTrack(String trackId) {
    final updated = state.tracks.where((t) => t.id != trackId).toList();
    state = state.copyWith(
      tracks: updated,
      comments: DanmakuLoadResult.mergeEnabledTracks(updated),
    );
  }

  /// 从搜索弹窗将某个弹幕源追加合并到当前弹幕源列表中（默认启用）。
  Future<void> addSearchSourceTrack(DandanSearchEpisodeItem item) async {
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      final repo = ref.read(danmakuRepositoryProvider);
      final newTrack = await repo.loadTrackForSearchItem(item);
      final updated = [
        ...state.tracks.where((t) => t.id != newTrack.id),
        newTrack,
      ];
      state = state.copyWith(
        isLoading: false,
        tracks: updated,
        comments: DanmakuLoadResult.mergeEnabledTracks(updated),
        dandanEpisodeId: state.dandanEpisodeId ?? item.episodeId,
        animeTitle: state.animeTitle ?? newTrack.animeTitle,
        episodeTitle: state.episodeTitle ?? newTrack.episodeTitle,
        clearError: true,
      );
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        errorMessage: '添加弹幕源失败: $e',
      );
    }
  }

  /// 手动替换为单一指定弹幕源（写入数据库 manual 保护标记）。
  Future<void> manualBindEpisode(DandanSearchEpisodeItem item) async {
    final filePath = _activeFilePath;
    final fileHash = _activeFileHash ?? '';
    if (filePath == null) return;

    state = state.copyWith(isLoading: true, clearError: true);
    try {
      final repo = ref.read(danmakuRepositoryProvider);
      final result = await repo.manualBindEpisode(
        filePath: filePath,
        fileHash16mb: fileHash,
        durationSeconds: _activeDurationSeconds,
        selected: item,
      );

      if (_activeFilePath != filePath) return;
      state = state.copyWith(
        isLoading: false,
        comments: result.comments,
        tracks: result.tracks,
        dandanEpisodeId: result.dandanEpisodeId,
        dandanAnimeId: result.dandanAnimeId,
        animeTitle: result.animeTitle,
        episodeTitle: result.episodeTitle,
        matchSource: result.matchSource,
        fromCache: result.fromCache,
        clearError: true,
      );
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        errorMessage: '手动绑定弹幕失败: $e',
      );
    }
  }

  Future<void> refreshComments() async {
    final activePath = _activeFilePath;
    if (activePath != null && _activeFileHash != null) {
      await loadForFile(
        filePath: activePath,
        fileHash16mb: _activeFileHash!,
        durationSeconds: _activeDurationSeconds,
        parsedEpisode: _activeParsedEpisode,
        forceRefresh: true,
      );
      return;
    }
    final epId = state.dandanEpisodeId;
    if (epId == null || epId <= 0) return;
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      final repo = ref.read(danmakuRepositoryProvider);
      final (comments, fromCache) = await repo.loadCommentsByEpisodeId(
        epId,
        forceRefresh: true,
      );
      state = state.copyWith(
        isLoading: false,
        comments: comments,
        fromCache: fromCache,
        clearError: true,
      );
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        errorMessage: '刷新弹幕失败: $e',
      );
    }
  }

  void toggleEnabled() {
    state = state.copyWith(
      config: state.config.copyWith(enabled: !state.config.enabled),
    );
  }

  void toggleColorBySource() {
    state = state.copyWith(
      config: state.config.copyWith(colorBySource: !state.config.colorBySource),
    );
  }

  void updateConfig(DanmakuDisplayConfig config) {
    state = state.copyWith(config: config);
  }
}
