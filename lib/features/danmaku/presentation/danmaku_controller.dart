import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/danmaku_repository.dart';
import '../domain/danmaku_models.dart';

class DanmakuState {
  const DanmakuState({
    this.comments = const [],
    this.dandanEpisodeId,
    this.dandanAnimeId,
    this.animeTitle,
    this.episodeTitle,
    this.matchSource,
    this.fromCache = false,
    this.isLoading = false,
    this.errorMessage,
    this.config = const DanmakuDisplayConfig(),
  });

  final List<DanmakuComment> comments;
  final int? dandanEpisodeId;
  final int? dandanAnimeId;
  final String? animeTitle;
  final String? episodeTitle;
  final String? matchSource;
  final bool fromCache;
  final bool isLoading;
  final String? errorMessage;
  final DanmakuDisplayConfig config;

  DanmakuState copyWith({
    List<DanmakuComment>? comments,
    int? dandanEpisodeId,
    bool clearEpisode = false,
    int? dandanAnimeId,
    String? animeTitle,
    String? episodeTitle,
    String? matchSource,
    bool? fromCache,
    bool? isLoading,
    String? errorMessage,
    bool clearError = false,
    DanmakuDisplayConfig? config,
  }) {
    return DanmakuState(
      comments: comments ?? this.comments,
      dandanEpisodeId:
          clearEpisode ? null : (dandanEpisodeId ?? this.dandanEpisodeId),
      dandanAnimeId:
          clearEpisode ? null : (dandanAnimeId ?? this.dandanAnimeId),
      animeTitle: clearEpisode ? null : (animeTitle ?? this.animeTitle),
      episodeTitle: clearEpisode ? null : (episodeTitle ?? this.episodeTitle),
      matchSource: clearEpisode ? null : (matchSource ?? this.matchSource),
      fromCache: fromCache ?? this.fromCache,
      isLoading: isLoading ?? this.isLoading,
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

  @override
  DanmakuState build() => const DanmakuState();

  void resetForNewFile() {
    _activeFilePath = null;
    _activeFileHash = null;
    _activeDurationSeconds = 0;
    state = DanmakuState(config: state.config);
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

    state = state.copyWith(
      isLoading: true,
      clearError: true,
      comments: forceRefresh ? state.comments : const [],
    );

    try {
      final repo = ref.read(danmakuRepositoryProvider);
      final result = await repo.loadForLocalFile(
        filePath: filePath,
        fileHash16mb: fileHash16mb,
        durationSeconds: durationSeconds,
        parsedEpisode: parsedEpisode,
        forceRefreshComments: forceRefresh,
      );

      if (_activeFilePath != filePath) return;

      if (result == null) {
        state = state.copyWith(
          isLoading: false,
          clearEpisode: true,
          comments: const [],
          errorMessage: '未自动匹配到弹幕，可点击顶部搜索图标手动绑定',
        );
        return;
      }

      state = state.copyWith(
        isLoading: false,
        comments: result.comments,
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
        errorMessage: '弹幕加载失败（请检查弹弹play 密钥或代理配置）: $e',
      );
    }
  }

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
    final epId = state.dandanEpisodeId;
    if (epId == null) return;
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

  void updateConfig(DanmakuDisplayConfig config) {
    state = state.copyWith(config: config);
  }
}
