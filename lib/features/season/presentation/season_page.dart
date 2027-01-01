import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/bangumi_popup_menu.dart';
import '../../../app/bangumi_theme.dart';
import '../../../app/bangumi_toast.dart';
import '../../../core/database/app_database.dart';
import '../../bangumi/presentation/collection_providers.dart';
import '../../library/data/local_anime_index.dart';
import '../../library/presentation/library_drop_target.dart';
import '../domain/anime_season.dart';
import 'season_controller.dart';
import 'seasonal_anime_card.dart';

/// 新番放送与历年季度索引主页面：
/// - 「每日放送」：对齐 `bgm.tv/calendar`，支持整周周一至周日分组总览与单日聚焦；
/// - 「季度索引」：支持按年份 + 1月冬/4月春/7月夏/10月秋四季筛选历年新番，
///   可叠加 TV/WEB/剧场版/OVA 载体过滤、热度/排名/评分排序、季末先行开关与分页加载。
class SeasonPage extends ConsumerStatefulWidget {
  const SeasonPage({super.key});

  @override
  ConsumerState<SeasonPage> createState() => _SeasonPageState();
}

class _SeasonPageState extends ConsumerState<SeasonPage> {
  final TextEditingController _calendarSearchCtrl = TextEditingController();
  final TextEditingController _archiveSearchCtrl = TextEditingController();

  @override
  void dispose() {
    _calendarSearchCtrl.dispose();
    _archiveSearchCtrl.dispose();
    super.dispose();
  }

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

  static IconData _sortOrderIcon(SeasonSortOrder option) => switch (option) {
        SeasonSortOrder.heat => Icons.local_fire_department_outlined,
        SeasonSortOrder.rank => Icons.emoji_events_outlined,
        SeasonSortOrder.score => Icons.star_border_rounded,
      };

  void _refreshActiveView(SeasonBrowseMode mode) {
    ref.invalidate(accountAllCollectionsSyncProvider);
    if (mode == SeasonBrowseMode.calendar) {
      ref.invalidate(dailyCalendarProvider);
    } else {
      ref.invalidate(seasonArchiveProvider);
    }
  }

  Future<void> _pickYear({
    required BuildContext context,
    required int currentYear,
    required int maxYear,
  }) async {
    final years = <int>[
      for (var y = maxYear; y >= AnimeSeason.minYear; y--) y,
    ];
    final chosen = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('选择番剧年份'),
        content: SizedBox(
          width: 360,
          height: 340,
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
                  foregroundColor:
                      selected ? Colors.white : BangumiTheme.onSakuraDark,
                ),
                onPressed: () => Navigator.pop(ctx, year),
                child: Text(
                  '$year',
                  style: TextStyle(
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
              );
            },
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
    ref.read(seasonFilterProvider.notifier).selectYear(chosen);
  }

  @override
  Widget build(BuildContext context) {
    final filter = ref.watch(seasonFilterProvider);
    final filterCtrl = ref.read(seasonFilterProvider.notifier);
    final now = ref.watch(seasonClockProvider)();
    final currentSeason = AnimeSeason.fromDate(now);
    final maxYear = AnimeSeason.maxYearFor(now);

    final localIndex =
        ref.watch(localAnimeIndexProvider).asData?.value ??
        const <int, List<LocalMediaFile>>{};
    final statusMap = ref.watch(userSubjectStatusesProvider);

    final isCalendar = filter.mode == SeasonBrowseMode.calendar;
    final activeCalendar = isCalendar ? ref.watch(dailyCalendarProvider) : null;
    final activeArchive = !isCalendar ? ref.watch(seasonArchiveProvider) : null;
    final isLoadingActive = isCalendar
        ? activeCalendar!.isLoading
        : activeArchive!.isLoading;
    final isBackgroundRefreshing = isCalendar
        ? (activeCalendar!.isRefreshing && activeCalendar.hasValue)
        : (activeArchive!.isRefreshing && activeArchive.hasValue);

    ref.listen<AsyncValue<DailyBroadcastSchedule>>(dailyCalendarProvider, (
      prev,
      next,
    ) {
      if (isCalendar &&
          next.hasError &&
          next.hasValue &&
          !next.isLoading &&
          (prev?.isLoading == true || prev?.hasError != true)) {
        BangumiToast.show(
          context,
          '刷新每日放送失败，已保留当前缓存',
          type: BangumiToastType.warning,
        );
      }
    });
    ref.listen<AsyncValue<SeasonArchiveViewState>>(seasonArchiveProvider, (
      prev,
      next,
    ) {
      if (!isCalendar &&
          next.hasError &&
          next.hasValue &&
          !next.isLoading &&
          (prev?.isLoading == true || prev?.hasError != true)) {
        BangumiToast.show(
          context,
          '刷新季度索引失败，已保留当前缓存',
          type: BangumiToastType.warning,
        );
      }
    });

    final width = MediaQuery.sizeOf(context).width;
    final compact = width < 670;
    final inset = compact ? 16.0 : 32.0;

    return Scaffold(
      body: LibraryDropTarget(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildTopHeader(
              context: context,
              filter: filter,
              filterCtrl: filterCtrl,
              isLoading: isLoadingActive,
              isBackgroundRefreshing: isBackgroundRefreshing,
              compact: compact,
              inset: inset,
            ),
            if (isCalendar)
              _buildCalendarToolbar(
                context: context,
                filter: filter,
                filterCtrl: filterCtrl,
                todayWeekday: now.weekday,
                currentSeason: currentSeason,
                compact: compact,
                inset: inset,
              )
            else
              _buildArchiveToolbar(
                context: context,
                filter: filter,
                filterCtrl: filterCtrl,
                currentSeason: currentSeason,
                maxYear: maxYear,
                compact: compact,
                inset: inset,
              ),
            const Divider(height: 1),
            Expanded(
              child: isCalendar
                  ? _buildCalendarBody(
                      context: context,
                      filter: filter,
                      filterCtrl: filterCtrl,
                      todayWeekday: now.weekday,
                      localIndex: localIndex,
                      statusMap: statusMap,
                      inset: inset,
                    )
                  : _buildArchiveBody(
                      context: context,
                      filter: filter,
                      filterCtrl: filterCtrl,
                      localIndex: localIndex,
                      statusMap: statusMap,
                      inset: inset,
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTopHeader({
    required BuildContext context,
    required SeasonFilterState filter,
    required SeasonFilterNotifier filterCtrl,
    required bool isLoading,
    required bool isBackgroundRefreshing,
    required bool compact,
    required double inset,
  }) {
    return Padding(
      padding: EdgeInsets.fromLTRB(inset, compact ? 14 : 24, inset, 10),
      child: Wrap(
        spacing: 12,
        runSpacing: 10,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '新番放送',
                style: TextStyle(
                  fontSize: compact ? 23 : 29,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(width: 14),
              SegmentedButton<SeasonBrowseMode>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(
                    value: SeasonBrowseMode.calendar,
                    icon: Icon(Icons.today_rounded, size: 17),
                    label: Text('每日放送'),
                  ),
                  ButtonSegment(
                    value: SeasonBrowseMode.archive,
                    icon: Icon(Icons.date_range_rounded, size: 17),
                    label: Text('季度索引'),
                  ),
                ],
                selected: {filter.mode},
                onSelectionChanged: (selection) {
                  filterCtrl.setMode(selection.first);
                },
              ),
            ],
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              PopupMenuButton<SeasonCollectionFilter>(
                key: const ValueKey('season_collection_filter_button'),
                tooltip: '按我的收藏状态筛选',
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
                  icon: Icons.bookmarks_outlined,
                  highlighted:
                      filter.collectionFilter != SeasonCollectionFilter.all,
                ),
              ),
              const SizedBox(width: 8),
              FilterChip(
                selected: filter.localOnly,
                showCheckmark: false,
                avatar: Icon(
                  Icons.folder_special_rounded,
                  size: 16,
                  color: filter.localOnly
                      ? BangumiTheme.primaryPink
                      : Theme.of(context).colorScheme.onSurfaceVariant,
                ),
                label: const Text('仅看本地'),
                onSelected: (_) => filterCtrl.toggleLocalOnly(),
              ),
              const SizedBox(width: 6),
              if (isBackgroundRefreshing)
                const Padding(
                  padding: EdgeInsets.all(10),
                  child: SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                )
              else
                IconButton(
                  tooltip: '刷新新番数据',
                  onPressed:
                      isLoading ? null : () => _refreshActiveView(filter.mode),
                  icon: const Icon(Icons.refresh_rounded),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildCalendarToolbar({
    required BuildContext context,
    required SeasonFilterState filter,
    required SeasonFilterNotifier filterCtrl,
    required int todayWeekday,
    required AnimeSeason currentSeason,
    required bool compact,
    required double inset,
  }) {
    final schedule = ref.watch(dailyCalendarProvider).asData?.value;

    return Padding(
      padding: EdgeInsets.fromLTRB(inset, 2, inset, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _WeekdayPill(
                  key: const ValueKey('weekday_0'),
                  label: schedule == null
                      ? '整周总览'
                      : '整周 (${schedule.totalUniqueSubjects})',
                  selected: filter.selectedWeekday == 0,
                  isToday: false,
                  onTap: () => filterCtrl.selectWeekday(0),
                ),
                for (var day = 1; day <= 7; day++) ...[
                  const SizedBox(width: 8),
                  _WeekdayPill(
                    key: ValueKey('weekday_$day'),
                    label: _shortWeekdayName(day),
                    count: schedule?.groupOf(day).items.length,
                    selected: filter.selectedWeekday == day,
                    isToday: day == todayWeekday,
                    onTap: () => filterCtrl.selectWeekday(day),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 10,
            runSpacing: 8,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SizedBox(
                    width: compact ? 220 : 270,
                    height: 38,
                    child: TextField(
                      key: const ValueKey('calendar_keyword_field'),
                      controller: _calendarSearchCtrl,
                      onChanged: filterCtrl.setCalendarKeyword,
                      style: const TextStyle(fontSize: 13.5),
                      decoration: InputDecoration(
                        hintText: '搜索当季放送番剧...',
                        prefixIcon: const Icon(Icons.search_rounded, size: 18),
                        contentPadding:
                            const EdgeInsets.symmetric(horizontal: 10),
                        suffixIcon: filter.calendarKeyword.isEmpty
                            ? null
                            : IconButton(
                                tooltip: '清空搜索',
                                icon: const Icon(Icons.close_rounded, size: 16),
                                onPressed: () {
                                  _calendarSearchCtrl.clear();
                                  filterCtrl.setCalendarKeyword('');
                                },
                              ),
                      ),
                    ),
                  ),
                  PopupMenuButton<SeasonSortOrder>(
                    key: const ValueKey('calendar_sort_button'),
                    tooltip: '切换每日放送排序方式',
                    offset: const Offset(0, 6),
                    onSelected: filterCtrl.setCalendarSort,
                    itemBuilder: (_) => [
                      for (final option in SeasonSortOrder.values)
                        BangumiPopupItem<SeasonSortOrder>(
                          value: option,
                          label: option.label,
                          checked: filter.calendarSort == option,
                          leadingIcon: _sortOrderIcon(option),
                        ),
                    ],
                    child: BangumiDropdownPill(
                      label: filter.calendarSort.label,
                      icon: Icons.sort_rounded,
                      iconColor: BangumiTheme.primaryPink,
                    ),
                  ),
                ],
              ),
              TextButton.icon(
                onPressed: () => filterCtrl.selectSeason(currentSeason),
                icon: const Icon(Icons.history_edu_rounded, size: 18),
                label: const Text('翻阅历年 1 / 4 / 7 / 10 月旧番'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildArchiveToolbar({
    required BuildContext context,
    required SeasonFilterState filter,
    required SeasonFilterNotifier filterCtrl,
    required AnimeSeason currentSeason,
    required int maxYear,
    required bool compact,
    required double inset,
  }) {
    final season = filter.selectedSeason;
    final canPrev = season.canGoPrevious();
    final canNext = season.canGoNext(maxSupportedYear: maxYear);
    final (startDate, endDate) = season.airDateBounds(
      includeEarlyPremieres: filter.includeEarlyPremieres,
    );

    return Padding(
      padding: EdgeInsets.fromLTRB(inset, 2, inset, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                IconButton.outlined(
                  tooltip: '上一季度',
                  visualDensity: VisualDensity.compact,
                  onPressed: canPrev ? () => filterCtrl.stepSeason(-1) : null,
                  icon: const Icon(Icons.chevron_left_rounded, size: 20),
                ),
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  key: const ValueKey('season_year_picker_button'),
                  onPressed: () => _pickYear(
                    context: context,
                    currentYear: season.year,
                    maxYear: maxYear,
                  ),
                  icon: const Icon(Icons.calendar_today_rounded, size: 16),
                  label: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '${season.year} 年',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(width: 2),
                      const Icon(Icons.arrow_drop_down_rounded, size: 18),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                for (final cour in AnimeCour.values) ...[
                  _CourChip(
                    key: ValueKey('cour_${cour.name}'),
                    cour: cour,
                    selected: season.cour == cour,
                    onTap: () => filterCtrl.selectCour(cour),
                  ),
                  const SizedBox(width: 6),
                ],
                const SizedBox(width: 2),
                IconButton.outlined(
                  tooltip: '下一季度',
                  visualDensity: VisualDensity.compact,
                  onPressed: canNext ? () => filterCtrl.stepSeason(1) : null,
                  icon: const Icon(Icons.chevron_right_rounded, size: 20),
                ),
                if (season != currentSeason) ...[
                  const SizedBox(width: 10),
                  TextButton.icon(
                    onPressed: filterCtrl.jumpToCurrentSeason,
                    icon: const Icon(Icons.restore_rounded, size: 17),
                    label: const Text('回到当季'),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Wrap(
                spacing: 6,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  for (final fmt in SeasonMediaFormat.values)
                    ChoiceChip(
                      key: ValueKey('format_${fmt.name}'),
                      label: Text(fmt.label),
                      selected: filter.format == fmt,
                      showCheckmark: false,
                      visualDensity: VisualDensity.compact,
                      onSelected: (_) => filterCtrl.setFormat(fmt),
                    ),
                  const SizedBox(width: 4),
                  PopupMenuButton<SeasonSortOrder>(
                    key: const ValueKey('season_sort_button'),
                    tooltip: '切换排序方式',
                    offset: const Offset(0, 6),
                    onSelected: filterCtrl.setSort,
                    itemBuilder: (_) => [
                      for (final option in SeasonSortOrder.values)
                        BangumiPopupItem<SeasonSortOrder>(
                          value: option,
                          label: option.label,
                          checked: filter.sort == option,
                          leadingIcon: _sortOrderIcon(option),
                        ),
                    ],
                    child: BangumiDropdownPill(
                      label: filter.sort.label,
                      icon: Icons.sort_rounded,
                      iconColor: BangumiTheme.primaryPink,
                    ),
                  ),
                  Tooltip(
                    message: '首播窗口：$startDate 至 $endDate（含前季末 25 日起提前开播的新番）',
                    child: FilterChip(
                      key: const ValueKey('early_premiere_chip'),
                      label: const Text('含季末先行'),
                      selected: filter.includeEarlyPremieres,
                      visualDensity: VisualDensity.compact,
                      onSelected: (_) => filterCtrl.toggleEarlyPremieres(),
                    ),
                  ),
                ],
              ),
              SizedBox(
                width: compact ? 230 : 260,
                height: 36,
                child: TextField(
                  key: const ValueKey('archive_keyword_field'),
                  controller: _archiveSearchCtrl,
                  textInputAction: TextInputAction.search,
                  onSubmitted: filterCtrl.submitArchiveKeyword,
                  style: const TextStyle(fontSize: 13),
                  decoration: InputDecoration(
                    hintText: '在 ${season.compactLabel} 内搜索...',
                    prefixIcon: const Icon(Icons.search_rounded, size: 17),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 10),
                    suffixIcon: (filter.archiveKeyword.isNotEmpty ||
                            _archiveSearchCtrl.text.isNotEmpty)
                        ? IconButton(
                            tooltip: '清除季度搜索词',
                            icon: const Icon(Icons.close_rounded, size: 16),
                            onPressed: () {
                              _archiveSearchCtrl.clear();
                              filterCtrl.submitArchiveKeyword('');
                            },
                          )
                        : IconButton(
                            tooltip: '执行季度搜索',
                            icon: const Icon(
                              Icons.arrow_forward_rounded,
                              size: 16,
                            ),
                            onPressed: () => filterCtrl.submitArchiveKeyword(
                              _archiveSearchCtrl.text,
                            ),
                          ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildCalendarBody({
    required BuildContext context,
    required SeasonFilterState filter,
    required SeasonFilterNotifier filterCtrl,
    required int todayWeekday,
    required Map<int, List<LocalMediaFile>> localIndex,
    required Map<int, int> statusMap,
    required double inset,
  }) {
    final asyncSchedule = ref.watch(dailyCalendarProvider);
    return asyncSchedule.when(
      skipLoadingOnRefresh: asyncSchedule.hasValue,
      skipError: asyncSchedule.hasValue,
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (_, _) => _SeasonStatePrompt(
        icon: Icons.cloud_off_rounded,
        title: '暂时无法拉取 Bangumi 每日放送表',
        actionLabel: '重新加载',
        onAction: () => ref.invalidate(dailyCalendarProvider),
      ),
      data: (schedule) {
        final hasActiveFilter = filter.localOnly ||
            filter.collectionFilter != SeasonCollectionFilter.all ||
            filter.calendarKeyword.isNotEmpty;

        bool matchesFilters(SeasonalAnimeItem item) {
          if (filter.localOnly && !localIndex.containsKey(item.subjectId)) {
            return false;
          }
          if (!filter.collectionFilter.matches(statusMap[item.subjectId])) {
            return false;
          }
          return item.matchesKeyword(filter.calendarKeyword);
        }

        if (filter.selectedWeekday >= 1 && filter.selectedWeekday <= 7) {
          final group = schedule.groupOf(filter.selectedWeekday);
          final visible = filter.calendarSort.sortItems(
            group.items.where(matchesFilters).toList(),
          );
          if (visible.isEmpty) {
            return _SeasonStatePrompt(
              icon: Icons.event_busy_rounded,
              title: hasActiveFilter
                  ? '${group.cnFull}没有符合当前筛选条件的新番'
                  : '${group.cnFull}暂无放送记录',
              actionLabel: '重置筛选',
              onAction: () {
                _calendarSearchCtrl.clear();
                filterCtrl
                  ..setCalendarKeyword('')
                  ..setLocalOnly(false)
                  ..setCollectionFilter(SeasonCollectionFilter.all)
                  ..selectWeekday(0);
              },
            );
          }
          return _ResponsivePosterGrid(
            gridKey: ValueKey((
              'cal_single',
              filter.selectedWeekday,
              filter.calendarSort,
            )),
            items: visible,
            localIndex: localIndex,
            statusMap: statusMap,
            inset: inset,
          );
        }

        // 整周总览：按周一至周日分栏展示，各日内部同步应用当前排序，今日所在栏高亮置显樱花粉标识。
        final nonEmptyGroups = <WeekdayBroadcastGroup>[];
        for (final day in schedule.days) {
          final filtered = filter.calendarSort.sortItems(
            day.items.where(matchesFilters).toList(),
          );
          if (filtered.isNotEmpty) {
            nonEmptyGroups.add(
              WeekdayBroadcastGroup(weekday: day.weekday, items: filtered),
            );
          }
        }

        if (nonEmptyGroups.isEmpty) {
          return _SeasonStatePrompt(
            icon: Icons.search_off_rounded,
            title: hasActiveFilter
                ? '本周没有符合筛选条件的放送番剧'
                : '当季每日放送表暂为空',
            actionLabel: hasActiveFilter ? '清除筛选条件' : '刷新放送表',
            onAction: () {
              if (hasActiveFilter) {
                _calendarSearchCtrl.clear();
                filterCtrl
                  ..setCalendarKeyword('')
                  ..setLocalOnly(false)
                  ..setCollectionFilter(SeasonCollectionFilter.all);
              } else {
                ref.invalidate(dailyCalendarProvider);
              }
            },
          );
        }

        return LayoutBuilder(
          builder: (context, constraints) {
            final metrics = _GridMetrics.compute(constraints.maxWidth, inset);
            return CustomScrollView(
              scrollCacheExtent: const ScrollCacheExtent.pixels(500),
              slivers: [
                for (final group in nonEmptyGroups) ...[
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(inset, 18, inset, 10),
                    sliver: SliverToBoxAdapter(
                      child: _WeekdaySectionBanner(
                        group: group,
                        isToday: group.weekday == todayWeekday,
                        onFocusDay: () =>
                            filterCtrl.selectWeekday(group.weekday),
                      ),
                    ),
                  ),
                  SliverPadding(
                    padding: EdgeInsets.symmetric(horizontal: inset),
                    sliver: SliverGrid(
                      gridDelegate: metrics.delegate,
                      delegate: SliverChildBuilderDelegate(
                        (context, index) {
                          final item = group.items[index];
                          return SeasonalAnimeCard(
                            key: ValueKey('cal_${group.weekday}_${item.subjectId}'),
                            item: item,
                            localFiles: localIndex[item.subjectId],
                            collectionType: statusMap[item.subjectId],
                          );
                        },
                        childCount: group.items.length,
                      ),
                    ),
                  ),
                ],
                const SliverToBoxAdapter(child: SizedBox(height: 28)),
              ],
            );
          },
        );
      },
    );
  }

  Widget _buildArchiveBody({
    required BuildContext context,
    required SeasonFilterState filter,
    required SeasonFilterNotifier filterCtrl,
    required Map<int, List<LocalMediaFile>> localIndex,
    required Map<int, int> statusMap,
    required double inset,
  }) {
    final asyncArchive = ref.watch(seasonArchiveProvider);
    return asyncArchive.when(
      skipLoadingOnRefresh: asyncArchive.hasValue,
      skipError: asyncArchive.hasValue,
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (err, _) => _SeasonStatePrompt(
        icon: Icons.cloud_off_rounded,
        title: err is FormatException
            ? err.message
            : '暂时无法读取 ${filter.selectedSeason.label} 列表',
        actionLabel: '重新加载',
        onAction: () => ref.invalidate(seasonArchiveProvider),
      ),
      data: (viewState) {
        final hasClientFilter = filter.localOnly ||
            filter.collectionFilter != SeasonCollectionFilter.all;
        final visible = hasClientFilter
            ? viewState.items.where((item) {
                if (filter.localOnly &&
                    !localIndex.containsKey(item.subjectId)) {
                  return false;
                }
                return filter.collectionFilter
                    .matches(statusMap[item.subjectId]);
              }).toList()
            : viewState.items;

        if (visible.isEmpty) {
          final hasExtraFilter = hasClientFilter ||
              filter.format != SeasonMediaFormat.all ||
              filter.archiveKeyword.isNotEmpty;
          return _SeasonStatePrompt(
            icon: Icons.filter_alt_off_rounded,
            title: hasClientFilter && viewState.items.isNotEmpty
                ? '已加载的 ${viewState.items.length} 部当季番剧中暂无符合筛选条件的记录'
                : '${filter.selectedSeason.label} 暂无匹配的新番条目',
            actionLabel: hasClientFilter && viewState.hasMore
                ? '继续加载更多番剧'
                : (hasExtraFilter ? '清除筛选条件' : '重新加载'),
            onAction: () {
              if (hasClientFilter && viewState.hasMore) {
                ref.read(seasonArchiveProvider.notifier).loadMore();
              } else if (hasExtraFilter) {
                _archiveSearchCtrl.clear();
                filterCtrl
                  ..setLocalOnly(false)
                  ..setCollectionFilter(SeasonCollectionFilter.all)
                  ..setFormat(SeasonMediaFormat.all)
                  ..submitArchiveKeyword('');
              } else {
                ref.invalidate(seasonArchiveProvider);
              }
            },
          );
        }

        final (startDate, endDate) = filter.selectedSeason.airDateBounds(
          includeEarlyPremieres: filter.includeEarlyPremieres,
        );

        return NotificationListener<ScrollNotification>(
          onNotification: (notification) {
            if (notification.metrics.extentAfter < 280 &&
                viewState.hasMore &&
                !viewState.isLoadingMore &&
                viewState.loadMoreError == null) {
              ref.read(seasonArchiveProvider.notifier).loadMore();
            }
            return false;
          },
          child: LayoutBuilder(
            builder: (context, constraints) {
              final metrics = _GridMetrics.compute(constraints.maxWidth, inset);
              return CustomScrollView(
                key: ValueKey((
                  viewState.query,
                  filter.localOnly,
                  filter.collectionFilter,
                )),
                scrollCacheExtent: const ScrollCacheExtent.pixels(500),
                slivers: [
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(inset, 14, inset, 6),
                    sliver: SliverToBoxAdapter(
                      child: Row(
                        children: [
                          DecoratedBox(
                            decoration: BoxDecoration(
                              color: BangumiTheme.sakuraSoft,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                              child: Text(
                                filter.selectedSeason.label,
                                style: const TextStyle(
                                  color: BangumiTheme.onSakuraDark,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              hasClientFilter
                                  ? '符合条件 ${visible.length} 部（已扫描 ${viewState.items.length} / 共 ${viewState.total} 部）'
                                  : '共检索到 ${viewState.total} 部新番 · 首播区间 $startDate ~ $endDate',
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(
                      inset,
                      10,
                      inset,
                      16,
                    ),
                    sliver: SliverGrid(
                      gridDelegate: metrics.delegate,
                      delegate: SliverChildBuilderDelegate(
                        (context, index) {
                          final item = visible[index];
                          return SeasonalAnimeCard(
                            key: ValueKey('arc_${item.subjectId}'),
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
                      padding: EdgeInsets.fromLTRB(inset, 4, inset, 32),
                      child: _ArchivePaginationFooter(
                        viewState: viewState,
                        onLoadMore: () =>
                            ref.read(seasonArchiveProvider.notifier).loadMore(),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        );
      },
    );
  }

  static String _shortWeekdayName(int weekday) => switch (weekday) {
        1 => '周一',
        2 => '周二',
        3 => '周三',
        4 => '周四',
        5 => '周五',
        6 => '周六',
        _ => '周日',
      };
}

class _GridMetrics {
  const _GridMetrics({required this.delegate});

  final SliverGridDelegateWithFixedCrossAxisCount delegate;

  static _GridMetrics compute(double maxWidth, double inset) {
    final usable = (maxWidth - inset * 2).clamp(220.0, 4000.0);
    final gap = usable < 600 ? 12.0 : 20.0;
    final columns =
        ((usable + gap) / (usable < 600 ? 132 : 186)).floor().clamp(2, 10);
    final tileWidth = (usable - gap * (columns - 1)) / columns;
    return _GridMetrics(
      delegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: columns,
        crossAxisSpacing: gap,
        mainAxisSpacing: gap,
        mainAxisExtent: tileWidth * 1.42 + SeasonalAnimeCard.footerHeight,
      ),
    );
  }
}

class _ResponsivePosterGrid extends StatelessWidget {
  const _ResponsivePosterGrid({
    required this.gridKey,
    required this.items,
    required this.localIndex,
    required this.statusMap,
    required this.inset,
  });

  final Key gridKey;
  final List<SeasonalAnimeItem> items;
  final Map<int, List<LocalMediaFile>> localIndex;
  final Map<int, int> statusMap;
  final double inset;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final metrics = _GridMetrics.compute(constraints.maxWidth, inset);
        final gap = (constraints.maxWidth - inset * 2) < 600 ? 12.0 : 20.0;
        return GridView.builder(
          key: gridKey,
          scrollCacheExtent: const ScrollCacheExtent.pixels(500),
          padding: EdgeInsets.fromLTRB(inset, gap, inset, 28),
          gridDelegate: metrics.delegate,
          itemCount: items.length,
          itemBuilder: (context, index) {
            final item = items[index];
            return SeasonalAnimeCard(
              key: ValueKey(item.subjectId),
              item: item,
              localFiles: localIndex[item.subjectId],
              collectionType: statusMap[item.subjectId],
            );
          },
        );
      },
    );
  }
}

class _WeekdayPill extends StatelessWidget {
  const _WeekdayPill({
    super.key,
    required this.label,
    required this.selected,
    required this.isToday,
    required this.onTap,
    this.count,
  });

  final String label;
  final int? count;
  final bool selected;
  final bool isToday;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final bg = selected
        ? BangumiTheme.primaryPink
        : (isToday ? BangumiTheme.sakuraSoft : BangumiTheme.cardBg);
    final fg = selected
        ? Colors.white
        : (isToday ? BangumiTheme.onSakuraDark : const Color(0xFF4A383C));

    return Material(
      color: bg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(
          color: selected
              ? BangumiTheme.primaryPink
              : (isToday ? BangumiTheme.brandPink : BangumiTheme.divider),
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                isToday ? '$label · 今日' : label,
                style: TextStyle(
                  color: fg,
                  fontSize: 13,
                  fontWeight:
                      selected || isToday ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
              if (count != null) ...[
                const SizedBox(width: 5),
                Text(
                  '$count',
                  style: TextStyle(
                    color: selected
                        ? Colors.white.withValues(alpha: 0.88)
                        : Theme.of(context).colorScheme.onSurfaceVariant,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _CourChip extends StatelessWidget {
  const _CourChip({
    super.key,
    required this.cour,
    required this.selected,
    required this.onTap,
  });

  final AnimeCour cour;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? BangumiTheme.primaryPink : BangumiTheme.cardBg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: selected ? BangumiTheme.primaryPink : BangumiTheme.sakuraBorder,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
          child: Text(
            '${cour.monthLabel} · ${cour.shortLabel}番',
            style: TextStyle(
              color: selected ? Colors.white : BangumiTheme.onSakuraDark,
              fontSize: 13,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
        ),
      ),
    );
  }
}

class _WeekdaySectionBanner extends StatelessWidget {
  const _WeekdaySectionBanner({
    required this.group,
    required this.isToday,
    required this.onFocusDay,
  });

  final WeekdayBroadcastGroup group;
  final bool isToday;
  final VoidCallback onFocusDay;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 4,
          height: 20,
          decoration: BoxDecoration(
            color: isToday ? BangumiTheme.primaryPink : BangumiTheme.brandPink,
            borderRadius: BorderRadius.circular(4),
          ),
        ),
        const SizedBox(width: 10),
        Text(
          '${group.cnFull} · ${group.jaLabel}',
          style: const TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(width: 8),
        if (isToday)
          DecoratedBox(
            decoration: BoxDecoration(
              color: BangumiTheme.primaryPink,
              borderRadius: BorderRadius.circular(20),
            ),
            child: const Padding(
              padding: EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              child: Text(
                '今日放送',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        const Spacer(),
        TextButton(
          onPressed: onFocusDay,
          child: Text('仅看${group.cnShort} (${group.items.length})'),
        ),
      ],
    );
  }
}

class _ArchivePaginationFooter extends StatelessWidget {
  const _ArchivePaginationFooter({
    required this.viewState,
    required this.onLoadMore,
  });

  final SeasonArchiveViewState viewState;
  final VoidCallback onLoadMore;

  @override
  Widget build(BuildContext context) {
    if (viewState.isLoadingMore) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: 12),
          child: SizedBox.square(
            dimension: 24,
            child: CircularProgressIndicator(strokeWidth: 2.4),
          ),
        ),
      );
    }

    if (viewState.loadMoreError != null) {
      return Center(
        child: OutlinedButton.icon(
          onPressed: onLoadMore,
          icon: const Icon(Icons.refresh_rounded, size: 18),
          label: const Text('加载下一页失败，点击重试'),
        ),
      );
    }

    if (viewState.hasMore) {
      return Center(
        child: OutlinedButton.icon(
          key: const ValueKey('archive_load_more_button'),
          onPressed: onLoadMore,
          icon: const Icon(Icons.expand_more_rounded, size: 18),
          label: Text(
            '加载更多（已显示 ${viewState.items.length} / ${viewState.total} 部）',
          ),
        ),
      );
    }

    return Center(
      child: Text(
        '已加载该季度全部 ${viewState.items.length} 部番剧',
        style: Theme.of(context).textTheme.bodySmall,
      ),
    );
  }
}

class _SeasonStatePrompt extends StatelessWidget {
  const _SeasonStatePrompt({
    required this.icon,
    required this.title,
    required this.actionLabel,
    required this.onAction,
  });

  final IconData icon;
  final String title;
  final String actionLabel;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 48,
              color: Theme.of(context).colorScheme.primary,
            ),
            const SizedBox(height: 16),
            Text(
              title,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 18),
            FilledButton(
              onPressed: onAction,
              child: Text(actionLabel),
            ),
          ],
        ),
      ),
    );
  }
}
