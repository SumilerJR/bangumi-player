import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/bangumi_popup_menu.dart';
import '../../../app/bangumi_toast.dart';
import '../../../core/database/app_database.dart';
import '../../library/data/local_anime_index.dart';
import '../../library/presentation/library_drop_target.dart';
import '../../settings/presentation/settings_controller.dart';
import '../data/bangumi_collection_service.dart';
import '../domain/bangumi_models.dart';
import 'collection_poster.dart';
import 'collection_providers.dart';

enum _Availability {
  all('全部'),
  local('已关联'),
  missing('未关联');

  const _Availability(this.label);
  final String label;
}

class CollectionPage extends ConsumerStatefulWidget {
  const CollectionPage({super.key});

  @override
  ConsumerState<CollectionPage> createState() => _CollectionPageState();
}

class _CollectionPageState extends ConsumerState<CollectionPage> {
  static const _types = [
    BangumiCollectionType.doing,
    BangumiCollectionType.wish,
    BangumiCollectionType.collect,
    BangumiCollectionType.onHold,
    BangumiCollectionType.dropped,
  ];

  int _type = _types.first;
  _Availability _filter = _Availability.all;

  Future<void> _chooseAccount(String? username) async {
    final result = await showDialog<String>(
      context: context,
      builder: (_) => _AccountDialog(username: username),
    );
    if (!mounted || result == null) return;
    if (username == result) {
      ref.invalidate(collectionsProvider(_type));
      return;
    }
    try {
      await ref
          .read(collectionAccountProvider.notifier)
          .select(result.isEmpty ? null : result);
      if (!mounted) return;
      setState(() {
        _type = _types.first;
        _filter = _Availability.all;
      });
    } catch (_) {
      if (!mounted) return;
      BangumiToast.show(
        context,
        '未能保存公开用户名，请检查本机存储权限',
        type: BangumiToastType.error,
      );
    }
  }

  static bool _isTokenAuthError(Object? error) {
    if (error is BangumiTokenRequiredException) return true;
    if (error is DioException) {
      final code = error.response?.statusCode;
      return code == 401 || code == 403;
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final apiMode = ref.watch(bangumiApiModeProvider);
    final isP1 = apiMode.isP1;
    final account = ref.watch(collectionAccountProvider);
    final username = account.asData?.value;
    final canFetchList = isP1 || username != null;

    if (canFetchList) {
      // 后台静默同步全部五种收藏状态（在看/想看/看过/搁置/抛弃）至本地 SQLite 缓存。
      ref.watch(accountAllCollectionsSyncProvider);
    }
    final list = canFetchList ? ref.watch(collectionsProvider(_type)) : null;
    if (canFetchList) {
      ref.listen<AsyncValue<List<AnimeCollection>>>(
        collectionsProvider(_type),
        (prev, next) {
          if (next.hasError &&
              next.hasValue &&
              !next.isLoading &&
              (prev?.isLoading == true || prev?.hasError != true)) {
            BangumiToast.show(
              context,
              '刷新失败，已保留当前缓存列表',
              type: BangumiToastType.warning,
            );
          }
        },
      );
    }
    final p1TokenBlocked =
        isP1 &&
        list != null &&
        !list.hasValue &&
        !list.isLoading &&
        list.hasError &&
        _isTokenAuthError(list.error);

    final compact = MediaQuery.sizeOf(context).width < 670;
    final inset = compact ? 16.0 : 32.0;
    return Scaffold(
      body: LibraryDropTarget(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(inset, compact ? 14 : 24, inset, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '我的追番',
                      style: TextStyle(
                        fontSize: compact ? 23 : 29,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: '搜索全部番剧 (⌘K)',
                    icon: const Icon(Icons.search_rounded),
                    onPressed: () => context.go('/search'),
                  ),
                  if (isP1) ...[
                    TextButton.icon(
                      onPressed: () => context.go('/settings'),
                      icon: const Icon(Icons.bolt_rounded, size: 18),
                      label: Text(compact ? 'p1' : 'Next API p1'),
                    ),
                    if (!p1TokenBlocked)
                      IconButton(
                        tooltip: '刷新追番',
                        icon: const Icon(Icons.refresh_rounded),
                        onPressed: list!.isLoading
                            ? null
                            : () => ref.invalidate(collectionsProvider(_type)),
                      ),
                  ] else if (username != null) ...[
                    TextButton.icon(
                      onPressed: () => _chooseAccount(username),
                      icon: const Icon(Icons.account_circle_outlined, size: 20),
                      label: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          ConstrainedBox(
                            constraints: BoxConstraints(
                              maxWidth: compact ? 85 : 220,
                            ),
                            child: Text(
                              '@$username',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const Icon(Icons.expand_more_rounded, size: 18),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: '刷新追番',
                      icon: const Icon(Icons.refresh_rounded),
                      onPressed: list!.isLoading
                          ? null
                          : () => ref.invalidate(collectionsProvider(_type)),
                    ),
                  ],
                ],
              ),
            ),
            if (p1TokenBlocked)
              Expanded(
                child: _Message(
                  icon: Icons.key_rounded,
                  label: list.error is BangumiTokenRequiredException
                      ? 'Next API (p1) 模式查看追番列表需先配置 Bangumi 个人令牌 (PAT)'
                      : 'Bangumi 个人令牌 (PAT) 已失效或缺少权限，请前往设置重新填写',
                  action: '前往设置填写令牌',
                  onPressed: () => context.go('/settings'),
                ),
              )
            else if (canFetchList) ...[
              _toolbar(username ?? 'p1', list!, inset, compact),
              Expanded(
                child: list.when(
                  // 已有缓存列表时刷新保留旧画面可继续浏览；无缓存（首次或失败后重试）时主区域直接切到居中加载态，避免报错与右上角转圈并存。
                  skipLoadingOnRefresh: list.hasValue,
                  skipError: list.hasValue,
                  loading: _loading,
                  error: (error, _) => _Message(
                    label:
                        error is DioException &&
                            error.response?.statusCode == 404
                        ? '找不到该用户，请检查 Bangumi 用户名'
                        : '暂时无法读取 Bangumi 追番列表',
                    action: '重新加载',
                    onPressed: () => ref.invalidate(collectionsProvider(_type)),
                  ),
                  data: (items) => _grid(items, inset),
                ),
              ),
            ] else
              Expanded(
                child: account.isLoading
                    ? _loading()
                    : _Message(
                        icon: Icons.favorite_border_rounded,
                        label: account.hasError
                            ? '未能读取本机的追番账号'
                            : '连接你的 Bangumi 追番列表',
                        action: '输入用户名或链接',
                        onPressed: () => _chooseAccount(null),
                      ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _toolbar(
    String username,
    AsyncValue<List<AnimeCollection>> list,
    double inset,
    bool compact,
  ) {
    final items = list.asData?.value;
    final local = items == null
        ? null
        : ref.watch(localAnimeIndexProvider).asData?.value;
    final linked = local == null
        ? null
        : items!.where((item) => local.containsKey(item.subjectId)).length;
    String? count;
    if (items != null) {
      final total = items.length;
      count = linked == null
          ? '共 $total 部'
          : switch (_filter) {
              _Availability.all => '本地已关联 $linked 部 · 共 $total 部',
              _Availability.local => '显示 $linked / $total 部',
              _Availability.missing => '显示 ${total - linked} / $total 部',
            };
    }
    final tabs = DefaultTabController(
      key: ValueKey(username),
      length: _types.length,
      initialIndex: _types.indexOf(_type),
      child: TabBar(
        isScrollable: !compact,
        tabAlignment: compact ? TabAlignment.fill : TabAlignment.start,
        labelPadding: EdgeInsets.symmetric(horizontal: compact ? 0 : 16),
        indicatorSize: TabBarIndicatorSize.label,
        indicatorWeight: 3,
        dividerHeight: 0,
        labelStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
        onTap: (index) => setState(() {
          _type = _types[index];
          _filter = _Availability.all;
        }),
        tabs: [
          for (final type in _types)
            Tab(text: BangumiCollectionType.labelOf(type)),
        ],
      ),
    );
    return Column(
      children: [
        Padding(
          padding: EdgeInsets.only(
            left: compact ? 4 : inset - 16,
            right: compact ? 4 : inset,
          ),
          child: Row(
            children: [
              Expanded(child: tabs),
              // 仅在已有缓存列表进行后台静默刷新时在右上角展示轻量转圈；空态/失败重试时由主区域居中加载态统一承接。
              if (list.isRefreshing && list.hasValue)
                const SizedBox.square(
                  dimension: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              if (!compact && count != null)
                Padding(
                  padding: const EdgeInsets.only(left: 14),
                  child: Text(
                    count,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              const SizedBox(width: 8),
              PopupMenuButton<_Availability>(
                tooltip: '筛选本地关联',
                offset: const Offset(0, 6),
                onSelected: (value) => setState(() => _filter = value),
                itemBuilder: (_) => [
                  for (final option in _Availability.values)
                    BangumiPopupItem<_Availability>(
                      value: option,
                      label: option.label,
                      checked: _filter == option,
                      leadingIcon: switch (option) {
                        _Availability.all => Icons.apps_rounded,
                        _Availability.local => Icons.folder_special_outlined,
                        _Availability.missing => Icons.folder_off_outlined,
                      },
                    ),
                ],
                child: compact && _filter == _Availability.all
                    ? const Padding(
                        padding: EdgeInsets.all(8),
                        child: Icon(
                          Icons.tune_rounded,
                          size: 19,
                          color: Color(0xFFD96472),
                        ),
                      )
                    : BangumiDropdownPill(
                        label: _filter.label,
                        icon: Icons.tune_rounded,
                        highlighted: _filter != _Availability.all,
                      ),
              ),
            ],
          ),
        ),
        const Divider(height: 1),
      ],
    );
  }

  Widget _grid(List<AnimeCollection> items, double inset) {
    if (items.isEmpty) {
      return _Message(
        label: '暂无公开的「${BangumiCollectionType.labelOf(_type)}」动画',
        action: '去本地媒体库',
        onPressed: () => context.go('/library'),
      );
    }
    final index = ref.watch(localAnimeIndexProvider);
    if (index.hasError && _filter != _Availability.all) {
      return _Message(
        label: '暂时无法读取本地关联',
        action: '重试',
        onPressed: () => ref.invalidate(localAnimeIndexProvider),
      );
    }
    if (!index.hasValue && index.isLoading && _filter != _Availability.all) {
      return _loading();
    }
    final visible = items.where((item) {
      final linked = index.value?.containsKey(item.subjectId) ?? false;
      return switch (_filter) {
        _Availability.all => true,
        _Availability.local => linked,
        _Availability.missing => !linked,
      };
    }).toList();
    if (visible.isEmpty) {
      return _Message(
        label: '没有符合「${_filter.label}」的番剧',
        action: '显示全部',
        onPressed: () => setState(() => _filter = _Availability.all),
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth - inset * 2;
        final gap = width < 600 ? 12.0 : 20.0;
        final columns = ((width + gap) / (width < 600 ? 128 : 188))
            .floor()
            .clamp(2, 10);
        final tileWidth = (width - gap * (columns - 1)) / columns;
        return GridView.builder(
          key: ValueKey((_type, _filter)),
          scrollCacheExtent: const ScrollCacheExtent.pixels(500),
          padding: EdgeInsets.fromLTRB(inset, gap, inset, 28),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            crossAxisSpacing: gap,
            mainAxisSpacing: gap,
            mainAxisExtent: tileWidth * 1.42 + 84,
          ),
          itemCount: visible.length,
          itemBuilder: (context, i) {
            final item = visible[i];
            // 本地索引仍在读取时不把未知状态错误标为「未关联」。
            final files = index.hasValue
                ? index.value![item.subjectId] ?? const <LocalMediaFile>[]
                : null;
            return CollectionPoster(
              key: ValueKey(item.subjectId),
              item: item,
              files: files,
              localError: index.hasError,
              collectionType: _type,
            );
          },
        );
      },
    );
  }

  Widget _loading() => const Center(child: CircularProgressIndicator());
}

class _Message extends StatelessWidget {
  const _Message({
    required this.label,
    required this.action,
    required this.onPressed,
    this.icon = Icons.video_library_outlined,
  });
  final String label;
  final String action;
  final VoidCallback onPressed;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 48, color: Theme.of(context).colorScheme.primary),
            const SizedBox(height: 16),
            Text(label, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 18),
            FilledButton(onPressed: onPressed, child: Text(action)),
          ],
        ),
      ),
    );
  }
}

class _AccountDialog extends StatefulWidget {
  const _AccountDialog({required this.username});
  final String? username;

  @override
  State<_AccountDialog> createState() => _AccountDialogState();
}

class _AccountDialogState extends State<_AccountDialog> {
  late final _controller = TextEditingController(text: widget.username);
  bool _invalid = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final username = parseBangumiUsername(_controller.text);
    if (username != null) {
      Navigator.pop(context, username);
    } else {
      setState(() => _invalid = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Bangumi 公开追番'),
      content: SizedBox(
        width: 380,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('仅在本机记住用户名，读取公开的动画收藏。观看同步账号仍在设置中单独管理。'),
            const SizedBox(height: 20),
            TextField(
              controller: _controller,
              autofocus: true,
              onChanged: (_) {
                if (_invalid) setState(() => _invalid = false);
              },
              onSubmitted: (_) => _submit(),
              decoration: InputDecoration(
                labelText: '用户名或动画列表链接',
                hintText: 'bgm.tv/anime/list/用户名',
                errorText: _invalid ? '请输入有效的 Bangumi 用户名或链接' : null,
                border: const OutlineInputBorder(),
              ),
            ),
          ],
        ),
      ),
      actions: [
        if (widget.username != null)
          TextButton(
            onPressed: () => Navigator.pop(context, ''),
            child: const Text('忘记账号'),
          ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(onPressed: _submit, child: const Text('查看追番')),
      ],
    );
  }
}
