import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../settings/data/settings_repository.dart';
import '../data/danmaku_repository.dart';
import '../domain/danmaku_filter.dart';
import '../domain/danmaku_models.dart';

class DanmakuState {
  const DanmakuState({
    this.comments = const [],
    this.rawComments = const [],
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

  /// 经过过滤规则（彩色屏蔽 / 关键词 / 正则）后的可展示弹幕列表。
  final List<DanmakuComment> comments;

  /// 已启用弹幕源合并后的未过滤原始弹幕列表（供规则弹窗实时预览命中数与撤销规则时瞬间恢复）。
  final List<DanmakuComment> rawComments;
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

  /// 当前剧集被彩色 / 关键词 / 正则规则过滤掉的弹幕条数。
  int get blockedCommentCount {
    final diff = rawComments.length - comments.length;
    return diff > 0 ? diff : 0;
  }

  DanmakuState copyWith({
    List<DanmakuComment>? comments,
    List<DanmakuComment>? rawComments,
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
      rawComments: rawComments ?? this.rawComments,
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
  Timer? _persistTimer;
  bool _configMutatedLocally = false;
  bool _disposed = false;
  int _ruleIdSeq = 0;

  @override
  DanmakuState build() {
    _disposed = false;
    _configMutatedLocally = false;
    ref.onDispose(() {
      _disposed = true;
      _persistTimer?.cancel();
      _persistTimer = null;
    });
    unawaited(_restorePersistedConfig());
    return const DanmakuState();
  }

  Future<void> _restorePersistedConfig() async {
    if (Platform.environment.containsKey('FLUTTER_TEST')) {
      return;
    }
    try {
      final loaded = await ref
          .read(settingsRepositoryProvider)
          .loadDanmakuDisplayConfig();
      if (_disposed || _configMutatedLocally) return;
      final effective = loaded.copyWith(
        timeOffsetSeconds: state.config.timeOffsetSeconds,
      );
      if (effective == state.config) return;
      final filtered = _filterRawComments(state.rawComments, effective);
      state = state.copyWith(
        config: effective,
        comments: filtered,
      );
    } catch (_) {}
  }

  List<DanmakuComment> _filterRawComments(
    List<DanmakuComment> raw,
    DanmakuDisplayConfig config,
  ) {
    final filter = CompiledDanmakuFilter.fromConfig(config);
    return filter.filterComments(raw);
  }

  void _schedulePersistConfig(DanmakuDisplayConfig config) {
    _configMutatedLocally = true;
    _persistTimer?.cancel();
    _persistTimer = Timer(const Duration(milliseconds: 220), () {
      if (_disposed) return;
      unawaited(
        ref.read(settingsRepositoryProvider).saveDanmakuDisplayConfig(config),
      );
    });
  }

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
      final raw = DanmakuLoadResult.mergeEnabledTracks(updatedTracks);
      state = state.copyWith(
        isLoading: false,
        tracks: updatedTracks,
        rawComments: raw,
        comments: _filterRawComments(raw, state.config),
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
      rawComments: forceRefresh ? state.rawComments : const [],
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
          final raw = DanmakuLoadResult.mergeEnabledTracks(mergedTracks);
          state = state.copyWith(
            isLoading: true,
            pendingTrackTotal: totalCandidates,
            tracks: mergedTracks,
            rawComments: raw,
            comments: _filterRawComments(raw, state.config),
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
          rawComments: const [],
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
          rawComments: const [],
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
      final raw = DanmakuLoadResult.mergeEnabledTracks(finalTracks);

      state = state.copyWith(
        isLoading: false,
        pendingTrackTotal: finalTracks.length,
        rawComments: raw,
        comments: _filterRawComments(raw, state.config),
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
    final raw = DanmakuLoadResult.mergeEnabledTracks(updated);
    state = state.copyWith(
      tracks: updated,
      rawComments: raw,
      comments: _filterRawComments(raw, state.config),
    );
  }

  /// 从当前剧集的弹幕源列表中移除指定弹幕源，并实时重算合并弹幕池。
  void removeTrack(String trackId) {
    final updated = state.tracks.where((t) => t.id != trackId).toList();
    final raw = DanmakuLoadResult.mergeEnabledTracks(updated);
    state = state.copyWith(
      tracks: updated,
      rawComments: raw,
      comments: _filterRawComments(raw, state.config),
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
      final raw = DanmakuLoadResult.mergeEnabledTracks(updated);
      state = state.copyWith(
        isLoading: false,
        tracks: updated,
        rawComments: raw,
        comments: _filterRawComments(raw, state.config),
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
        rawComments: result.comments,
        comments: _filterRawComments(result.comments, state.config),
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
        rawComments: comments,
        comments: _filterRawComments(comments, state.config),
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
    updateConfig(state.config.copyWith(enabled: !state.config.enabled));
  }

  void toggleColorBySource() {
    updateConfig(
      state.config.copyWith(colorBySource: !state.config.colorBySource),
    );
  }

  void toggleHideColor() {
    updateConfig(state.config.copyWith(hideColor: !state.config.hideColor));
  }

  void toggleConvertToSimplified() {
    updateConfig(
      state.config.copyWith(
        convertToSimplified: !state.config.convertToSimplified,
      ),
    );
  }

  /// 添加一条关键词或正则过滤规则（若已存在相同类型与内容则自动去重并置为启用）。
  String? addBlockRule({
    required String pattern,
    required bool isRegex,
  }) {
    final cleaned = pattern.trim();
    if (cleaned.isEmpty) return '请输入要屏蔽的关键词或正则表达式';
    if (isRegex) {
      final err = CompiledDanmakuFilter.validateRegex(cleaned);
      if (err != null) return err;
    }

    final existingIndex = state.config.blockRules.indexWhere(
      (r) =>
          r.isRegex == isRegex &&
          (isRegex
              ? r.pattern == cleaned
              : r.pattern.toLowerCase() == cleaned.toLowerCase()),
    );

    final List<DanmakuBlockRule> nextRules;
    if (existingIndex >= 0) {
      nextRules = [
        for (var i = 0; i < state.config.blockRules.length; i++)
          if (i == existingIndex)
            state.config.blockRules[i].copyWith(enabled: true)
          else
            state.config.blockRules[i],
      ];
    } else {
      final id =
          'rule_${DateTime.now().microsecondsSinceEpoch}_${++_ruleIdSeq}';
      nextRules = [
        DanmakuBlockRule(id: id, pattern: cleaned, isRegex: isRegex),
        ...state.config.blockRules,
      ];
    }

    updateConfig(
      state.config.copyWith(
        blockRules: List<DanmakuBlockRule>.unmodifiable(nextRules),
      ),
    );
    return null;
  }

  void toggleBlockRule(String ruleId, bool enabled) {
    final nextRules = [
      for (final r in state.config.blockRules)
        if (r.id == ruleId) r.copyWith(enabled: enabled) else r,
    ];
    updateConfig(
      state.config.copyWith(
        blockRules: List<DanmakuBlockRule>.unmodifiable(nextRules),
      ),
    );
  }

  void removeBlockRule(String ruleId) {
    final nextRules = state.config.blockRules
        .where((r) => r.id != ruleId)
        .toList(growable: false);
    updateConfig(
      state.config.copyWith(
        blockRules: List<DanmakuBlockRule>.unmodifiable(nextRules),
      ),
    );
  }

  void clearBlockRules() {
    if (state.config.blockRules.isEmpty) return;
    updateConfig(state.config.copyWith(blockRules: const []));
  }

  void updateConfig(DanmakuDisplayConfig config) {
    final filterChanged = state.config.hideColor != config.hideColor ||
        state.config.blockRules != config.blockRules ||
        state.config.convertToSimplified != config.convertToSimplified;
    final nextComments = filterChanged
        ? _filterRawComments(state.rawComments, config)
        : state.comments;
    state = state.copyWith(
      config: config,
      comments: nextComments,
    );
    _schedulePersistConfig(config);
  }
}
