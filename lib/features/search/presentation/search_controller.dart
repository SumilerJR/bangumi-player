import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../bangumi/data/bangumi_api_service.dart';
import '../../season/domain/anime_season.dart';
import '../../settings/presentation/settings_controller.dart';
import '../data/bangumi_search_repository.dart';
import '../domain/anime_search_models.dart';

final animeSearchRepositoryProvider = Provider<AnimeSearchRepository>((ref) {
  return BangumiSearchRepository(
    ref.watch(publicBangumiDioProvider),
    apiMode: ref.watch(bangumiApiModeProvider),
  );
});

final searchHistoryStoreProvider = Provider<SearchHistoryStore>((ref) {
  return SearchHistoryStore();
});

class SearchHistoryNotifier extends AsyncNotifier<List<String>> {
  @override
  Future<List<String>> build() {
    return ref.watch(searchHistoryStoreProvider).load();
  }

  Future<void> record(String term) async {
    final cleaned = term.trim();
    if (cleaned.isEmpty) return;
    final updated = await ref.read(searchHistoryStoreProvider).add(cleaned);
    state = AsyncData(updated);
  }

  Future<void> remove(String term) async {
    final updated = await ref.read(searchHistoryStoreProvider).remove(term);
    state = AsyncData(updated);
  }

  Future<void> clearAll() async {
    await ref.read(searchHistoryStoreProvider).clear();
    state = const AsyncData(<String>[]);
  }
}

final searchHistoryProvider =
    AsyncNotifierProvider<SearchHistoryNotifier, List<String>>(
  SearchHistoryNotifier.new,
);

/// 全局搜索筛选状态（包含服务端查询条件与前端即时状态过滤）。
class SearchFilterState {
  const SearchFilterState({
    this.submittedKeyword = '',
    this.sort = AnimeSearchSort.match,
    this.format = SeasonMediaFormat.all,
    this.year,
    this.collectionFilter = SeasonCollectionFilter.all,
    this.localOnly = false,
  });

  final String submittedKeyword;
  final AnimeSearchSort sort;
  final SeasonMediaFormat format;
  final int? year;
  final SeasonCollectionFilter collectionFilter;
  final bool localOnly;

  AnimeSearchQuery get query => AnimeSearchQuery(
        keyword: submittedKeyword,
        sort: sort,
        format: format,
        year: year,
      );

  SearchFilterState copyWith({
    String? submittedKeyword,
    AnimeSearchSort? sort,
    SeasonMediaFormat? format,
    int? year,
    bool clearYear = false,
    SeasonCollectionFilter? collectionFilter,
    bool? localOnly,
  }) {
    return SearchFilterState(
      submittedKeyword: submittedKeyword ?? this.submittedKeyword,
      sort: sort ?? this.sort,
      format: format ?? this.format,
      year: clearYear ? null : (year ?? this.year),
      collectionFilter: collectionFilter ?? this.collectionFilter,
      localOnly: localOnly ?? this.localOnly,
    );
  }
}

class SearchFilterNotifier extends Notifier<SearchFilterState> {
  @override
  SearchFilterState build() => const SearchFilterState();

  void submitKeyword(String raw) {
    final trimmed = raw.trim();
    if (state.submittedKeyword == trimmed) return;
    state = state.copyWith(submittedKeyword: trimmed);
  }

  void clearKeyword() {
    if (state.submittedKeyword.isEmpty) return;
    state = state.copyWith(submittedKeyword: '');
  }

  void setSort(AnimeSearchSort sort) {
    if (state.sort == sort) return;
    state = state.copyWith(sort: sort);
  }

  void setFormat(SeasonMediaFormat format) {
    if (state.format == format) return;
    state = state.copyWith(format: format);
  }

  void setYear(int? year) {
    if (state.year == year) return;
    state = state.copyWith(year: year, clearYear: year == null);
  }

  void setCollectionFilter(SeasonCollectionFilter filter) {
    if (state.collectionFilter == filter) return;
    state = state.copyWith(collectionFilter: filter);
  }

  void toggleLocalOnly() {
    state = state.copyWith(localOnly: !state.localOnly);
  }

  void resetFilters() {
    state = state.copyWith(
      sort: AnimeSearchSort.match,
      format: SeasonMediaFormat.all,
      clearYear: true,
      collectionFilter: SeasonCollectionFilter.all,
      localOnly: false,
    );
  }
}

final searchFilterProvider =
    NotifierProvider<SearchFilterNotifier, SearchFilterState>(
  SearchFilterNotifier.new,
);

/// 独立投影出影响后端请求的查询切片，切换「仅看本地」或「收藏状态」不会触发重复网络请求。
final activeSearchQueryProvider = Provider<AnimeSearchQuery>((ref) {
  return ref.watch(searchFilterProvider.select((s) => s.query));
});

/// 全局搜索分页结果视图状态。
class AnimeSearchViewState {
  const AnimeSearchViewState({
    required this.query,
    required this.items,
    required this.total,
    required this.nextOffset,
    required this.hasMore,
    this.isDirectSubjectLookup = false,
    this.isLoadingMore = false,
    this.loadMoreError,
  });

  final AnimeSearchQuery query;
  final List<SeasonalAnimeItem> items;
  final int total;
  final int nextOffset;
  final bool hasMore;
  final bool isDirectSubjectLookup;
  final bool isLoadingMore;
  final Object? loadMoreError;

  AnimeSearchViewState copyWith({
    List<SeasonalAnimeItem>? items,
    int? total,
    int? nextOffset,
    bool? hasMore,
    bool? isLoadingMore,
    bool clearLoadMoreError = false,
    Object? loadMoreError,
  }) {
    return AnimeSearchViewState(
      query: query,
      items: items ?? this.items,
      total: total ?? this.total,
      nextOffset: nextOffset ?? this.nextOffset,
      hasMore: hasMore ?? this.hasMore,
      isDirectSubjectLookup: isDirectSubjectLookup,
      isLoadingMore: isLoadingMore ?? this.isLoadingMore,
      loadMoreError:
          clearLoadMoreError ? null : (loadMoreError ?? this.loadMoreError),
    );
  }
}

class AnimeSearchResultsController extends AsyncNotifier<AnimeSearchViewState> {
  static const int pageSize = 24;
  int _epoch = 0;

  @override
  Future<AnimeSearchViewState> build() async {
    final query = ref.watch(activeSearchQueryProvider);
    final currentEpoch = ++_epoch;

    if (!query.hasKeyword) {
      return AnimeSearchViewState(
        query: query,
        items: const [],
        total: 0,
        nextOffset: 0,
        hasMore: false,
      );
    }

    final repo = ref.watch(animeSearchRepositoryProvider);
    final firstPage = await repo.searchSubjects(
      query,
      offset: 0,
      limit: pageSize,
    );
    if (currentEpoch != _epoch) {
      return AnimeSearchViewState(
        query: query,
        items: firstPage.items,
        total: firstPage.total,
        nextOffset: firstPage.rawCount,
        hasMore: firstPage.hasMore,
        isDirectSubjectLookup: firstPage.isDirectSubjectLookup,
      );
    }

    return AnimeSearchViewState(
      query: query,
      items: firstPage.items,
      total: firstPage.total,
      nextOffset: firstPage.rawCount,
      hasMore: firstPage.hasMore,
      isDirectSubjectLookup: firstPage.isDirectSubjectLookup,
    );
  }

  Future<void> loadMore() async {
    final current = state.asData?.value;
    if (current == null || !current.hasMore || current.isLoadingMore) return;

    final requestEpoch = _epoch;
    state = AsyncData(
      current.copyWith(isLoadingMore: true, clearLoadMoreError: true),
    );

    try {
      final repo = ref.read(animeSearchRepositoryProvider);
      final nextPage = await repo.searchSubjects(
        current.query,
        offset: current.nextOffset,
        limit: pageSize,
      );
      if (requestEpoch != _epoch) return;

      final latest = state.asData?.value ?? current;
      final merged = <int, SeasonalAnimeItem>{
        for (final existing in latest.items) existing.subjectId: existing,
      };
      for (final incoming in nextPage.items) {
        merged.putIfAbsent(incoming.subjectId, () => incoming);
      }

      state = AsyncData(
        latest.copyWith(
          items: List.unmodifiable(merged.values),
          total: nextPage.total > 0 ? nextPage.total : latest.total,
          nextOffset: latest.nextOffset + nextPage.rawCount,
          hasMore: nextPage.hasMore,
          isLoadingMore: false,
          clearLoadMoreError: true,
        ),
      );
    } catch (error) {
      if (requestEpoch != _epoch) return;
      final latest = state.asData?.value ?? current;
      state = AsyncData(
        latest.copyWith(
          isLoadingMore: false,
          loadMoreError: error,
        ),
      );
    }
  }
}

final animeSearchResultsProvider =
    AsyncNotifierProvider<AnimeSearchResultsController, AnimeSearchViewState>(
  AnimeSearchResultsController.new,
  retry: (_, _) => null,
);
