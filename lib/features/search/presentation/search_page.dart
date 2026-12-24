import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/bangumi_popup_menu.dart';
import '../../../app/bangumi_theme.dart';
import '../../../app/bangumi_toast.dart';
import '../../../core/database/app_database.dart';
import '../../bangumi/presentation/collection_providers.dart';
import '../../library/data/local_anime_index.dart';
import '../../library/presentation/library_drop_target.dart';
import '../../season/domain/anime_season.dart';
import '../../season/presentation/season_controller.dart';
import '../../season/presentation/seasonal_anime_card.dart';
import '../domain/anime_search_models.dart';
import 'search_controller.dart';

/// Bangumi 全局番剧搜索页面：
/// - 支持检索全年代 TV / WEB / 剧场版 / OVA 动画，以及直接输入 Bangumi 条目 ID 或官网链接；
/// - 叠加本地关联集数与个人五态收藏徽标，点击海报直达完整番剧详情页（可收藏、写吐槽、关联本地目录）。
class SearchPage extends ConsumerStatefulWidget {
  const SearchPage({super.key});

  @override
  ConsumerState<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends ConsumerState<SearchPage> {
  final TextEditingController _inputCtrl = TextEditingController();
  final FocusNode _inputFocusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    final initialKeyword = ref.read(searchFilterProvider).submittedKeyword;
    if (initialKeyword.isNotEmpty) {
      _inputCtrl.text = initialKeyword;
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _inputFocusNode.requestFocus();
      });
    }
  }

  @override
  void dispose() {
    _inputCtrl.dispose();
    _inputFocusNode.dispose();
    super.dispose();
  }

  void _triggerSearch(String raw) {
    final trimmed = raw.trim();
    if (_inputCtrl.text != trimmed) {
      _inputCtrl.text = trimmed;
      _inputCtrl.selection = TextSelection.collapsed(offset: trimmed.length);
    }
    final filterCtrl = ref.read(searchFilterProvider.notifier);
    final prev = ref.read(searchFilterProvider).submittedKeyword;
    if (trimmed.isEmpty) {
      filterCtrl.clearKeyword();
      return;
    }
    if (prev == trimmed) {
      ref.invalidate(animeSearchResultsProvider);
    } else {
      filterCtrl.submitKeyword(trimmed);
    }
    unawaited(ref.read(searchHistoryProvider.notifier).record(trimmed));
  }

  Future<void> _pickYear({
    required BuildContext context,
    required int? currentYear,
    required int maxYear,
  }) async {
    final years = <int>[
      for (var y = maxYear; y >= AnimeSeason.minYear; y--) y,
    ];
    final chosen = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('按首播年份筛选'),
        content: SizedBox(
          width: 360,
          height: 360,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              OutlinedButton.icon(
                onPressed: () => Navigator.pop(ctx, 0),
                icon: const Icon(Icons.all_inclusive_rounded, size: 17),
                label: const Text('全部年份（不限年代）'),
              ),
              const SizedBox(height: 10),
              Expanded(
                child: GridView.builder(
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 4,
                    mainAxisSpacing: 8,
                    crossAxisSpacing: 8,
                    mainAxisExtent: 40,
                  ),
                  itemCount: years.length,
                  itemBuilder: (ctx, index) {
                    final year = years[index];
                    final selected = year == currentYear;
                    return FilledButton.tonal(
                      style: FilledButton.styleFrom(
                        padding: EdgeInsets.zero,
                        backgroundColor: selected
                            ? BangumiTheme.primaryPink
                            : BangumiTheme.sakuraSoft,
                        foregroundColor: selected
                            ? Colors.white
                            : BangumiTheme.onSakuraDark,
                      ),
                      onPressed: () => Navigator.pop(ctx, year),
                      child: Text(
                        '$year',
                        style: TextStyle(
                          fontWeight:
                              selected ? FontWeight.w700 : FontWeight.w500,
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
        ],
      ),
    );
    if (!mounted || chosen == null) return;
    ref.read(searchFilterProvider.notifier).setYear(chosen == 0 ? null : chosen);
  }

  static IconData _sortIcon(AnimeSearchSort sort) => switch (sort) {
        AnimeSearchSort.match => Icons.auto_awesome_outlined,
        AnimeSearchSort.heat => Icons.local_fire_department_outlined,
        AnimeSearchSort.rank => Icons.emoji_events_outlined,
        AnimeSearchSort.score => Icons.star_border_rounded,
      };

  static IconData _collectionFilterIcon(SeasonCollectionFilter option) =>
      switch (option) {
        SeasonCollectionFilter.all => Icons.apps_rounded,
        SeasonCollectionFilter.doing => Icons.play_circle_outline_rounded,
        SeasonCollectionFilter.wish => Icons.favorite_border_rounded,
        SeasonCollectionFilter.collect => Icons.check_circle_outline_rounded,
        SeasonCollectionFilter.onHold => Icons.pause_circle_outline_rounded,
        SeasonCollectionFilter.dropped => Icons.remove_circle_outline_rounded,
        SeasonCollectionFilter.uncollected => Icons.bookmark_border_rounded,
      };

  @override
  Widget build(BuildContext context) {
    final filter = ref.watch(searchFilterProvider);
    final filterCtrl = ref.read(searchFilterProvider.notifier);
    final resultsAsync = ref.watch(animeSearchResultsProvider);
    ref.listen<AsyncValue<AnimeSearchViewState>>(animeSearchResultsProvider, (
      prev,
      next,
    ) {
      if (next.hasError &&
          next.hasValue &&
          !next.isLoading &&
          (prev?.isLoading == true || prev?.hasError != true)) {
        BangumiToast.show(
          context,
          '刷新搜索结果失败，已保留当前缓存',
          type: BangumiToastType.warning,
        );
      }
    });
    final historyAsync = ref.watch(searchHistoryProvider);
    final now = ref.watch(seasonClockProvider)();
    final maxYear = AnimeSeason.maxYearFor(now);

    final localIndex =
        ref.watch(localAnimeIndexProvider).asData?.value ??
        const <int, List<LocalMediaFile>>{};
    final statusMap = ref.watch(userSubjectStatusesProvider);
    // 后台保持收藏状态同步，保证搜出的任意老番卡片实时展示个人收藏徽标
    ref.watch(accountAllCollectionsSyncProvider);

    final width = MediaQuery.sizeOf(context).width;
    final compact = width < 670;
    final inset = compact ? 16.0 : 32.0;

    return Scaffold(
      body: LibraryDropTarget(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // 顶栏标题 + 搜索框
            Padding(
              padding: EdgeInsets.fromLTRB(inset, compact ? 14 : 24, inset, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        '番剧搜索',
                        style: TextStyle(
                          fontSize: compact ? 23 : 29,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(width: 12),
                      if (!compact)
                        Expanded(
                          child: Text(
                            '检索 Bangumi 全库动画 · 支持中文 / 原名 / 条目 ID 或 bgm.tv 链接直达',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        )
                      else
                        const Spacer(),
                      if (filter.submittedKeyword.isNotEmpty)
                        resultsAsync.isRefreshing && resultsAsync.hasValue
                            ? const Padding(
                                padding: EdgeInsets.all(10),
                                child: SizedBox.square(
                                  dimension: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                ),
                              )
                            : IconButton(
                                tooltip: '重新检索',
                                icon: const Icon(Icons.refresh_rounded),
                                onPressed: resultsAsync.isLoading
                                    ? null
                                    : () => ref.invalidate(
                                          animeSearchResultsProvider,
                                        ),
                              ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _inputCtrl,
                          focusNode: _inputFocusNode,
                          textInputAction: TextInputAction.search,
                          onSubmitted: _triggerSearch,
                          onChanged: (_) => setState(() {}),
                          decoration: InputDecoration(
                            hintText: '输入番剧名（如 凉宫春日 / 孤独摇滚），或粘贴 bgm.tv/subject/xxx',
                            prefixIcon: const Icon(
                              Icons.search_rounded,
                              color: BangumiTheme.primaryPink,
                            ),
                            suffixIcon: _inputCtrl.text.isNotEmpty
                                ? IconButton(
                                    tooltip: '清空',
                                    icon: const Icon(Icons.close_rounded, size: 18),
                                    onPressed: () {
                                      _inputCtrl.clear();
                                      filterCtrl.clearKeyword();
                                      setState(() {});
                                      _inputFocusNode.requestFocus();
                                    },
                                  )
                                : null,
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 12,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      FilledButton.icon(
                        onPressed: () => _triggerSearch(_inputCtrl.text),
                        style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 18,
                            vertical: 15,
                          ),
                        ),
                        icon: const Icon(Icons.search_rounded, size: 18),
                        label: const Text('搜索'),
                      ),
                    ],
                  ),
                ],
              ),
            ),

            // 多维排序与筛选条
            Padding(
              padding: EdgeInsets.fromLTRB(inset, 0, inset, 12),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  PopupMenuButton<AnimeSearchSort>(
                    tooltip: '排序方式',
                    offset: const Offset(0, 6),
                    onSelected: filterCtrl.setSort,
                    itemBuilder: (_) => [
                      for (final sort in AnimeSearchSort.values)
                        BangumiPopupItem<AnimeSearchSort>(
                          value: sort,
                          label: sort.label,
                          checked: filter.sort == sort,
                          leadingIcon: _sortIcon(sort),
                        ),
                    ],
                    child: BangumiDropdownPill(
                      label: '排序：${filter.sort.label}',
                      icon: _sortIcon(filter.sort),
                      highlighted: filter.sort != AnimeSearchSort.match,
                    ),
                  ),
                  PopupMenuButton<SeasonMediaFormat>(
                    tooltip: '载体分类',
                    offset: const Offset(0, 6),
                    onSelected: filterCtrl.setFormat,
                    itemBuilder: (_) => [
                      for (final fmt in SeasonMediaFormat.values)
                        BangumiPopupItem<SeasonMediaFormat>(
                          value: fmt,
                          label: fmt.label,
                          checked: filter.format == fmt,
                          leadingIcon: Icons.movie_filter_outlined,
                        ),
                    ],
                    child: BangumiDropdownPill(
                      label: filter.format == SeasonMediaFormat.all
                          ? '全部载体'
                          : filter.format.label,
                      icon: Icons.movie_filter_outlined,
                      highlighted: filter.format != SeasonMediaFormat.all,
                    ),
                  ),
                  ActionChip(
                    avatar: Icon(
                      Icons.calendar_today_rounded,
                      size: 15,
                      color: filter.year != null
                          ? BangumiTheme.primaryPink
                          : Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                    backgroundColor: filter.year != null
                        ? BangumiTheme.sakuraSoft
                        : BangumiTheme.cardBg,
                    side: BorderSide(
                      color: filter.year != null
                          ? BangumiTheme.sakuraBorder
                          : BangumiTheme.divider,
                    ),
                    label: Text(
                      filter.year != null ? '${filter.year} 年' : '全部年份',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: filter.year != null
                            ? FontWeight.w700
                            : FontWeight.w500,
                        color: filter.year != null
                            ? BangumiTheme.onSakuraDark
                            : null,
                      ),
                    ),
                    onPressed: () => _pickYear(
                      context: context,
                      currentYear: filter.year,
                      maxYear: maxYear,
                    ),
                  ),
                  PopupMenuButton<SeasonCollectionFilter>(
                    tooltip: '按我的收藏状态过滤',
                    offset: const Offset(0, 6),
                    onSelected: filterCtrl.setCollectionFilter,
                    itemBuilder: (_) => [
                      for (final option in SeasonCollectionFilter.values)
                        BangumiPopupItem<SeasonCollectionFilter>(
                          value: option,
                          label: option.label,
                          checked: filter.collectionFilter == option,
                          leadingIcon: _collectionFilterIcon(option),
                        ),
                    ],
                    child: BangumiDropdownPill(
                      label: filter.collectionFilter.label,
                      icon: _collectionFilterIcon(filter.collectionFilter),
                      highlighted:
                          filter.collectionFilter != SeasonCollectionFilter.all,
                    ),
                  ),
                  FilterChip(
                    label: const Text('仅看本地已关联'),
                    selected: filter.localOnly,
                    onSelected: (_) => filterCtrl.toggleLocalOnly(),
                  ),
                  if (filter.sort != AnimeSearchSort.match ||
                      filter.format != SeasonMediaFormat.all ||
                      filter.year != null ||
                      filter.collectionFilter != SeasonCollectionFilter.all ||
                      filter.localOnly)
                    TextButton(
                      onPressed: filterCtrl.resetFilters,
                      child: const Text('重置筛选'),
                    ),
                ],
              ),
            ),

            const Divider(height: 1),

            // 主内容区：引导 & 历史 / 搜索结果网格
            Expanded(
              child: !filter.query.hasKeyword
                  ? _buildIdleHistoryView(
                      context: context,
                      history: historyAsync.asData?.value ?? const [],
                      inset: inset,
                    )
                  : resultsAsync.when(
                      skipLoadingOnRefresh: resultsAsync.hasValue,
                      skipError: resultsAsync.hasValue,
                      loading: () => const Center(
                        child: CircularProgressIndicator(),
                      ),
                      error: (error, _) => _buildErrorView(
                        context: context,
                        error: error,
                        onRetry: () =>
                            ref.invalidate(animeSearchResultsProvider),
                      ),
                      data: (viewState) => _buildResultsBody(
                        context: context,
                        viewState: viewState,
                        filter: filter,
                        localIndex: localIndex,
                        statusMap: statusMap,
                        inset: inset,
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildIdleHistoryView({
    required BuildContext context,
    required List<String> history,
    required double inset,
  }) {
    final theme = Theme.of(context);
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(inset, 24, inset, 32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (history.isNotEmpty) ...[
            Row(
              children: [
                const Icon(
                  Icons.history_rounded,
                  size: 18,
                  color: BangumiTheme.primaryPink,
                ),
                const SizedBox(width: 6),
                Text(
                  '最近搜索',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const Spacer(),
                TextButton(
                  onPressed: () =>
                      ref.read(searchHistoryProvider.notifier).clearAll(),
                  child: const Text('清空历史'),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final term in history)
                  InputChip(
                    label: Text(term),
                    onPressed: () => _triggerSearch(term),
                    onDeleted: () =>
                        ref.read(searchHistoryProvider.notifier).remove(term),
                    deleteButtonTooltipMessage: '移除',
                  ),
              ],
            ),
            const SizedBox(height: 28),
          ],
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 28),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 58,
                      height: 58,
                      decoration: BoxDecoration(
                        color: BangumiTheme.sakuraSoft,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: BangumiTheme.sakuraBorder),
                      ),
                      child: const Icon(
                        Icons.travel_explore_rounded,
                        size: 30,
                        color: BangumiTheme.primaryPink,
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      '搜索 Bangumi 任意动画条目',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '支持按中文名、日文原名搜索老番、剧场版与 OVA，也支持直接粘贴条目编号或 bgm.tv/subject/xxx 链接直达详情页管理收藏与本地目录。',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodySmall?.copyWith(height: 1.55),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildErrorView({
    required BuildContext context,
    required Object error,
    required VoidCallback onRetry,
  }) {
    final String message;
    if (error is FormatException) {
      message = error.message;
    } else if (error is DioException) {
      message = '连接 Bangumi 搜索服务失败，请检查网络或代理设置';
    } else {
      message = '搜索番剧时发生错误：$error';
    }

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.error_outline_rounded,
              size: 42,
              color: BangumiTheme.primaryPink,
            ),
            const SizedBox(height: 12),
            Text(message, textAlign: TextAlign.center),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: const Text('重试'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildResultsBody({
    required BuildContext context,
    required AnimeSearchViewState viewState,
    required SearchFilterState filter,
    required Map<int, List<LocalMediaFile>> localIndex,
    required Map<int, int> statusMap,
    required double inset,
  }) {
    final visible = viewState.items.where((item) {
      if (filter.localOnly && !localIndex.containsKey(item.subjectId)) {
        return false;
      }
      if (!filter.collectionFilter.matches(statusMap[item.subjectId])) {
        return false;
      }
      return true;
    }).toList(growable: false);

    if (visible.isEmpty) {
      final hasClientFilter = filter.localOnly ||
          filter.collectionFilter != SeasonCollectionFilter.all;
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.search_off_rounded,
                size: 44,
                color: BangumiTheme.posterFallbackIcon,
              ),
              const SizedBox(height: 12),
              Text(
                hasClientFilter
                    ? '当前筛选条件下没有匹配的番剧（已拉取 ${viewState.items.length} 条结果）'
                    : '未找到与「${viewState.query.keyword}」匹配的动画条目',
                textAlign: TextAlign.center,
              ),
              if (hasClientFilter) ...[
                const SizedBox(height: 12),
                OutlinedButton(
                  onPressed: () =>
                      ref.read(searchFilterProvider.notifier).resetFilters(),
                  child: const Text('清除筛选条件'),
                ),
              ],
            ],
          ),
        ),
      );
    }

    final summaryText = viewState.isDirectSubjectLookup
        ? '已按 Bangumi 条目编号精准直达'
        : viewState.total > 0
            ? '共找到约 ${viewState.total} 部动画 · 当前展示 ${visible.length} 部'
            : '当前展示 ${visible.length} 部动画';

    return NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        if (viewState.hasMore &&
            !viewState.isLoadingMore &&
            notification.metrics.pixels >=
                notification.metrics.maxScrollExtent - 360) {
          unawaited(
            ref.read(animeSearchResultsProvider.notifier).loadMore(),
          );
        }
        return false;
      },
      child: CustomScrollView(
        slivers: [
          SliverPadding(
            padding: EdgeInsets.fromLTRB(inset, 14, inset, 10),
            sliver: SliverToBoxAdapter(
              child: Row(
                children: [
                  Text(
                    summaryText,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ),
          SliverPadding(
            padding: EdgeInsets.fromLTRB(inset, 2, inset, 16),
            sliver: SliverGrid(
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 204,
                mainAxisSpacing: 16,
                crossAxisSpacing: 16,
                childAspectRatio: 0.57,
              ),
              delegate: SliverChildBuilderDelegate(
                (context, index) {
                  final item = visible[index];
                  return SeasonalAnimeCard(
                    item: item,
                    localFiles: localIndex[item.subjectId],
                    collectionType: statusMap[item.subjectId],
                  );
                },
                childCount: visible.length,
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 28),
              child: Center(
                child: viewState.isLoadingMore
                    ? const Padding(
                        padding: EdgeInsets.all(16),
                        child: SizedBox.square(
                          dimension: 22,
                          child: CircularProgressIndicator(strokeWidth: 2.2),
                        ),
                      )
                    : viewState.loadMoreError != null
                        ? TextButton.icon(
                            onPressed: () => ref
                                .read(animeSearchResultsProvider.notifier)
                                .loadMore(),
                            icon: const Icon(Icons.refresh_rounded, size: 17),
                            label: const Text('加载更多失败，点击重试'),
                          )
                        : viewState.hasMore
                            ? OutlinedButton(
                                onPressed: () => ref
                                    .read(animeSearchResultsProvider.notifier)
                                    .loadMore(),
                                child: const Text('加载更多结果'),
                              )
                            : Text(
                                '已展示全部检索结果',
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
