import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../bangumi/data/bangumi_api_service.dart';
import '../../settings/presentation/settings_controller.dart';
import '../data/bangumi_season_repository.dart';
import '../domain/anime_season.dart';

/// 可注入时钟源，便于在测试中固定「当季」与「今日星期」判定。
final seasonClockProvider = Provider<DateTime Function()>((_) => DateTime.now);

final seasonRepositoryProvider = Provider<SeasonRepository>((ref) {
  return BangumiSeasonRepository(
    ref.watch(publicBangumiDioProvider),
    apiMode: ref.watch(bangumiApiModeProvider),
  );
});

/// 新番页面交互筛选状态（同时管理「每日放送」与「季度索引」两套子视图偏好）。
class SeasonFilterState {
  const SeasonFilterState({
    required this.mode,
    required this.selectedWeekday,
    required this.selectedSeason,
    this.calendarSort = SeasonSortOrder.heat,
    this.sort = SeasonSortOrder.heat,
    this.format = SeasonMediaFormat.all,
    this.collectionFilter = SeasonCollectionFilter.all,
    this.includeEarlyPremieres = true,
    this.localOnly = false,
    this.calendarKeyword = '',
    this.archiveKeyword = '',
  });

  final SeasonBrowseMode mode;

  /// `0` 表示整周周一至周日总览；`1..7` 表示单日视图（默认选中今日）。
  final int selectedWeekday;
  final AnimeSeason selectedSeason;
  final SeasonSortOrder calendarSort;
  final SeasonSortOrder sort;
  final SeasonMediaFormat format;
  final SeasonCollectionFilter collectionFilter;
  final bool includeEarlyPremieres;
  final bool localOnly;
  final String calendarKeyword;
  final String archiveKeyword;

  SeasonArchiveQuery get archiveQuery => SeasonArchiveQuery(
        season: selectedSeason,
        sort: sort,
        format: format,
        includeEarlyPremieres: includeEarlyPremieres,
        keyword: archiveKeyword,
      );

  SeasonFilterState copyWith({
    SeasonBrowseMode? mode,
    int? selectedWeekday,
    AnimeSeason? selectedSeason,
    SeasonSortOrder? calendarSort,
    SeasonSortOrder? sort,
    SeasonMediaFormat? format,
    SeasonCollectionFilter? collectionFilter,
    bool? includeEarlyPremieres,
    bool? localOnly,
    String? calendarKeyword,
    String? archiveKeyword,
  }) {
    return SeasonFilterState(
      mode: mode ?? this.mode,
      selectedWeekday: selectedWeekday ?? this.selectedWeekday,
      selectedSeason: selectedSeason ?? this.selectedSeason,
      calendarSort: calendarSort ?? this.calendarSort,
      sort: sort ?? this.sort,
      format: format ?? this.format,
      collectionFilter: collectionFilter ?? this.collectionFilter,
      includeEarlyPremieres:
          includeEarlyPremieres ?? this.includeEarlyPremieres,
      localOnly: localOnly ?? this.localOnly,
      calendarKeyword: calendarKeyword ?? this.calendarKeyword,
      archiveKeyword: archiveKeyword ?? this.archiveKeyword,
    );
  }
}

class SeasonFilterNotifier extends Notifier<SeasonFilterState> {
  @override
  SeasonFilterState build() {
    final now = ref.watch(seasonClockProvider)();
    return SeasonFilterState(
      mode: SeasonBrowseMode.calendar,
      selectedWeekday: now.weekday,
      selectedSeason: AnimeSeason.fromDate(now),
    );
  }

  DateTime get _now => ref.read(seasonClockProvider)();

  AnimeSeason get currentSeason => AnimeSeason.fromDate(_now);

  int get maxSelectableYear => AnimeSeason.maxYearFor(_now);

  void setMode(SeasonBrowseMode mode) {
    if (state.mode == mode) return;
    state = state.copyWith(mode: mode);
  }

  void selectWeekday(int weekday) {
    final safe = (weekday >= 1 && weekday <= 7) ? weekday : 0;
    if (state.selectedWeekday == safe) return;
    state = state.copyWith(selectedWeekday: safe);
  }

  void selectSeason(AnimeSeason season) {
    final clampedYear = season.year.clamp(
      AnimeSeason.minYear,
      maxSelectableYear,
    );
    final normalized = AnimeSeason(year: clampedYear, cour: season.cour);
    if (state.selectedSeason == normalized &&
        state.mode == SeasonBrowseMode.archive) {
      return;
    }
    state = state.copyWith(
      mode: SeasonBrowseMode.archive,
      selectedSeason: normalized,
    );
  }

  void selectYear(int year) {
    selectSeason(AnimeSeason(year: year, cour: state.selectedSeason.cour));
  }

  void selectCour(AnimeCour cour) {
    selectSeason(AnimeSeason(year: state.selectedSeason.year, cour: cour));
  }

  void stepSeason(int delta) {
    if (delta == 0) return;
    var target = state.selectedSeason;
    final steps = delta.abs();
    for (var i = 0; i < steps; i++) {
      target = delta < 0
          ? target.previous()
          : target.next(maxSupportedYear: maxSelectableYear);
    }
    selectSeason(target);
  }

  void jumpToCurrentSeason() {
    state = state.copyWith(
      selectedSeason: currentSeason,
      archiveKeyword: '',
    );
  }

  void setCalendarSort(SeasonSortOrder sort) {
    if (state.calendarSort == sort) return;
    state = state.copyWith(calendarSort: sort);
  }

  void setSort(SeasonSortOrder sort) {
    if (state.sort == sort) return;
    state = state.copyWith(sort: sort);
  }

  void setFormat(SeasonMediaFormat format) {
    if (state.format == format) return;
    state = state.copyWith(format: format);
  }

  void setCollectionFilter(SeasonCollectionFilter filter) {
    if (state.collectionFilter == filter) return;
    state = state.copyWith(collectionFilter: filter);
  }

  void toggleEarlyPremieres() {
    state = state.copyWith(
      includeEarlyPremieres: !state.includeEarlyPremieres,
    );
  }

  void toggleLocalOnly() {
    state = state.copyWith(localOnly: !state.localOnly);
  }

  void setLocalOnly(bool value) {
    if (state.localOnly == value) return;
    state = state.copyWith(localOnly: value);
  }

  void setCalendarKeyword(String keyword) {
    if (state.calendarKeyword == keyword) return;
    state = state.copyWith(calendarKeyword: keyword);
  }

  void submitArchiveKeyword(String rawKeyword) {
    final trimmed = rawKeyword.trim();
    if (state.archiveKeyword == trimmed) return;
    state = state.copyWith(archiveKeyword: trimmed);
  }
}

final seasonFilterProvider =
    NotifierProvider<SeasonFilterNotifier, SeasonFilterState>(
  SeasonFilterNotifier.new,
);

/// 独立投影出影响季度后端查询的参数切片，使切换「仅看本地」或「每日放送搜索词」不会误触发季度重拉。
final activeArchiveQueryProvider = Provider<SeasonArchiveQuery>((ref) {
  return ref.watch(seasonFilterProvider.select((s) => s.archiveQuery));
});

/// 当季每日放送时间表缓存（失败时不自动死循环重试，交由页面「重新加载」触发）。
final dailyCalendarProvider = FutureProvider<DailyBroadcastSchedule>(
  (ref) async {
    return ref.watch(seasonRepositoryProvider).fetchDailyCalendar();
  },
  retry: (_, _) => null,
);

/// 季度归档列表视图状态（支持增量分页加载与跨页去重）。
class SeasonArchiveViewState {
  const SeasonArchiveViewState({
    required this.query,
    required this.items,
    required this.total,
    required this.nextOffset,
    required this.hasMore,
    this.isLoadingMore = false,
    this.loadMoreError,
  });

  final SeasonArchiveQuery query;
  final List<SeasonalAnimeItem> items;
  final int total;
  final int nextOffset;
  final bool hasMore;
  final bool isLoadingMore;
  final Object? loadMoreError;

  SeasonArchiveViewState copyWith({
    List<SeasonalAnimeItem>? items,
    int? total,
    int? nextOffset,
    bool? hasMore,
    bool? isLoadingMore,
    bool clearLoadMoreError = false,
    Object? loadMoreError,
  }) {
    return SeasonArchiveViewState(
      query: query,
      items: items ?? this.items,
      total: total ?? this.total,
      nextOffset: nextOffset ?? this.nextOffset,
      hasMore: hasMore ?? this.hasMore,
      isLoadingMore: isLoadingMore ?? this.isLoadingMore,
      loadMoreError:
          clearLoadMoreError ? null : (loadMoreError ?? this.loadMoreError),
    );
  }
}

class SeasonArchiveController extends AsyncNotifier<SeasonArchiveViewState> {
  static const int pageSize = 24;
  int _epoch = 0;

  @override
  Future<SeasonArchiveViewState> build() async {
    final query = ref.watch(activeArchiveQueryProvider);
    final currentEpoch = ++_epoch;
    final repo = ref.watch(seasonRepositoryProvider);

    final firstPage = await repo.fetchSeasonArchive(
      query,
      offset: 0,
      limit: pageSize,
    );
    // 若在等待首屏响应期间查询已变更，当前构建会被 Riverpod 重建接管。
    if (currentEpoch != _epoch) {
      return SeasonArchiveViewState(
        query: query,
        items: firstPage.items,
        total: firstPage.total,
        nextOffset: firstPage.rawCount,
        hasMore: firstPage.hasMore,
      );
    }

    return SeasonArchiveViewState(
      query: query,
      items: firstPage.items,
      total: firstPage.total,
      nextOffset: firstPage.rawCount,
      hasMore: firstPage.hasMore,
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
      final repo = ref.read(seasonRepositoryProvider);
      final nextPage = await repo.fetchSeasonArchive(
        current.query,
        offset: current.nextOffset,
        limit: pageSize,
      );
      // 若用户在翻页请求飞行途中切换了季度或排序，直接丢弃过期分页结果。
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

final seasonArchiveProvider =
    AsyncNotifierProvider<SeasonArchiveController, SeasonArchiveViewState>(
  SeasonArchiveController.new,
  retry: (_, _) => null,
);
