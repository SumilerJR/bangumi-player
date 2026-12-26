import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../../app/bangumi_popup_menu.dart';
import '../../../app/bangumi_theme.dart';
import '../../../app/bangumi_toast.dart';
import '../../../core/utils/external_url_launcher.dart';
import '../../bangumi/domain/bangumi_models.dart';
import '../data/library_repository.dart';
import '../domain/episode_match.dart';
import 'library_controller.dart';

/// 从追番进入时作品已确定，从媒体库进入时根据作品名搜索候选。
Future<void> showBindingDialog(
  BuildContext context,
  WidgetRef ref, {
  BangumiSubject? subject,
  List<VideoGroup>? groups,
}) async {
  final count = await showDialog<int>(
    context: context,
    useRootNavigator: false,
    barrierDismissible: false,
    builder: (_) => _BindingDialog(subject: subject, initial: groups),
  );
  if (!context.mounted || count == null) return;
  BangumiToast.show(
    context,
    '已关联 $count 个本地文件，重扫时将补齐同组新集',
    type: BangumiToastType.success,
  );
  // 追番页的索引会自动刷新，避免仅为更新本地列表而初始化离线同步。
  if (ref.read(libraryControllerProvider.exists)) {
    await ref.read(libraryControllerProvider.notifier).reload();
  }
}

class _BindingDialog extends ConsumerStatefulWidget {
  const _BindingDialog({this.subject, this.initial});
  final BangumiSubject? subject;
  final List<VideoGroup>? initial;

  @override
  ConsumerState<_BindingDialog> createState() => _BindingDialogState();
}

class _BindingDialogState extends ConsumerState<_BindingDialog> {
  final _path = TextEditingController();
  final _query = TextEditingController();
  final _offset = TextEditingController(text: '0');
  List<VideoGroup> _groups = [];
  VideoGroup? _group;
  List<BangumiSubject> _choices = [];
  BangumiSubject? _subject;
  List<BangumiEpisode> _episodes = [];
  final Map<String, BangumiEpisode?> _manualSelections = {};
  bool _loading = false;
  bool _saving = false;
  String? _error;

  LibraryRepository get _repo => ref.read(libraryRepositoryProvider);

  @override
  void initState() {
    super.initState();
    _load(() async {
      final groups = widget.initial ?? (await _repo.loadSnapshot()).pending;
      if (mounted) await _setGroups(groups);
    });
  }

  @override
  void dispose() {
    _path.dispose();
    _query.dispose();
    _offset.dispose();
    super.dispose();
  }

  Future<void> _load(Future<void> Function() action) async {
    if (_loading || _saving) return;
    setState(() {
      _error = null;
      _loading = true;
      _episodes = [];
    });
    try {
      await action();
    } on FormatException catch (e) {
      _error = e.message;
    } catch (_) {
      _error = '读取失败，请检查目录权限或 Bangumi 网络连接后重试';
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _inspect() => _load(() async {
    _group = null;
    _groups = [];
    final groups = await _repo.inspect(_path.text);
    if (mounted) await _setGroups(groups);
  });

  Future<void> _browseDirectory() async {
    final picked = await ExternalUrlLauncher.pickLocalDirectory(
      prompt: '选择要关联到当前作品的番剧文件夹',
    );
    if (!mounted || picked == null) return;
    _path.text = picked;
    await _inspect();
  }

  Future<void> _setGroups(List<VideoGroup> groups) async {
    // 优先展示有正片编号的文件组，避免第一个结果是附带的 OP、ED。
    _groups = [
      ...groups.where((g) => g.files.any((f) => f.parsedEpisode != null)),
      ...groups.where((g) => g.files.every((f) => f.parsedEpisode == null)),
    ];
    if (groups.isEmpty) {
      _error = '没有待关联的视频，可以拖入其他目录';
      return;
    }
    if (widget.subject == null || groups.length == 1) {
      await _select(_groups.first);
    }
  }

  Future<void> _select(VideoGroup group) async {
    _group = group;
    _manualSelections.clear();
    _offset.text = '0';
    _query.text = group.keyword;
    if (widget.subject != null) {
      await _preview(widget.subject!);
    } else {
      await _search();
    }
  }

  Future<void> _search() async {
    _choices = [];
    _subject = null;
    _manualSelections.clear();
    final results = await _repo.catalog.searchAnime(_query.text);
    if (!mounted) return;
    _choices = results;
    if (results.isEmpty) {
      _error = '没有找到动画，请修改作品名再搜索';
      return;
    }
    // 首项只用于展示建议。新规则必须由用户核对作品、季度和对应话数后保存。
    await _preview(results.first);
  }

  Future<void> _preview(BangumiSubject subject) async {
    _subject = subject;
    _manualSelections.clear();
    final mainEps = await _repo.catalog.getMainEpisodes(subject.id);
    var spEps = const <BangumiEpisode>[];
    try {
      spEps = await _repo.catalog.getSpecialEpisodes(subject.id);
    } catch (_) {
      // SP 拉取失败或测试替身未实现时，仅保留正片列表继续工作。
    }
    _episodes = [...mainEps, ...spEps];
    if (_episodes.isEmpty) _error = '此条目暂无可关联的剧集数据，请检查所选作品';
  }

  Future<void> _confirm(int offset) async {
    setState(() => _saving = true);
    try {
      final count = await _repo.confirm(
        _group!,
        _subject!,
        _episodes,
        offset,
        manualSelections: Map<String, BangumiEpisode?>.from(_manualSelections),
      );
      if (mounted) Navigator.pop(context, count);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = e is StateError ? e.message : '关联失败，请检查本地文件后重试';
      });
    }
  }

  String _title(BangumiSubject subject) =>
      [subject.displayTitle, ?subject.date, '#${subject.id}'].join(' · ');

  @override
  Widget build(BuildContext context) {
    final busy = _loading || _saving;
    final offset = int.tryParse(_offset.text);
    final valid = offset != null && offset.abs() <= 9999;
    final matches = valid && _episodes.isNotEmpty
        ? _group!.preview(
            _episodes,
            offset,
            manualSelections: _manualSelections,
          )
        : const <EpisodeMatch>[];
    final matchedItems = matches.where((m) => m.episode != null).toList();
    final count = matchedItems.length;
    final allManual =
        matchedItems.isNotEmpty && matchedItems.every((m) => m.isManual);
    final colors = Theme.of(context).colorScheme;
    return PopScope(
      canPop: !_saving,
      child: Dialog(
        insetPadding: const EdgeInsets.all(16),
        child: DropTarget(
          enabled: !busy,
          acceptedKinds: const {DropItemKind.directory, DropItemKind.file},
          onDrop: (details) async {
            final item = details.items.firstOrNull;
            final path = switch (item) {
              DropDirectoryItem() => item.localPath,
              DropFileItem() => item.localPath,
              _ => null,
            };
            if (path == null) return;
            _path.text = path;
            await _inspect();
          },
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720, maxHeight: 660),
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          widget.subject == null ? '自动刮削预览' : '关联本地目录',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                      ),
                      IconButton(
                        tooltip: '关闭',
                        onPressed: _saving
                            ? null
                            : () => Navigator.pop(context),
                        icon: const Icon(Icons.close_rounded),
                      ),
                    ],
                  ),
                  if (_loading) const LinearProgressIndicator(),
                  Expanded(
                    child: ListView(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      children: [
                        if (widget.subject != null)
                          Text(
                            _title(widget.subject!),
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                        if (widget.initial == null || _groups.isEmpty) ...[
                          const SizedBox(height: 12),
                          TextField(
                            controller: _path,
                            enabled: !busy,
                            onSubmitted: (_) => _inspect(),
                            onChanged: (_) => setState(() {
                              _episodes = [];
                              _manualSelections.clear();
                              _group = null;
                              _groups = [];
                            }),
                            decoration: InputDecoration(
                              labelText: '拖入文件夹或输入绝对路径',
                              border: const OutlineInputBorder(),
                              suffixIcon: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                    tooltip: '浏览文件夹',
                                    onPressed: busy ? null : _browseDirectory,
                                    icon: const Icon(
                                      Icons.folder_open_rounded,
                                      size: 20,
                                    ),
                                  ),
                                  TextButton(
                                    onPressed: busy ? null : _inspect,
                                    child: const Text('扫描'),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                        if (_groups.isNotEmpty) ...[
                          const SizedBox(height: 12),
                          DecoratedBox(
                            decoration: BoxDecoration(
                              color: const Color(0xFFFDFAFA),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: BangumiTheme.divider),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                              ),
                              child: DropdownButtonHideUnderline(
                                child: DropdownButton<VideoGroup>(
                                  isExpanded: true,
                                  value: _group,
                                  dropdownColor: const Color(0xFFFFFCFD),
                                  borderRadius: BorderRadius.circular(14),
                                  icon: const Icon(
                                    Icons.keyboard_arrow_down_rounded,
                                    color: BangumiTheme.primaryPink,
                                  ),
                                  style: const TextStyle(
                                    fontSize: 13.5,
                                    color: Color(0xFF2B2023),
                                  ),
                                  hint: const Text('从本地库选择要关联的文件组'),
                                  onChanged: busy
                                      ? null
                                      : (g) => _load(() => _select(g!)),
                                  items: [
                                    for (final group in _groups)
                                      DropdownMenuItem(
                                        value: group,
                                        child: Text(
                                          '${group.files.length} 个 · ${p.basename(group.key.directory)} / ${group.files.first.fileName}',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                        if (_group != null) ...[
                          Text(
                            _group!.key.directory,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                          if (widget.subject == null) ...[
                            const SizedBox(height: 16),
                            TextField(
                              enabled: !busy,
                              controller: _query,
                              onSubmitted: (_) => _load(_search),
                              onChanged: (_) => setState(() {
                                _choices = [];
                                _episodes = [];
                                _manualSelections.clear();
                                _subject = null;
                              }),
                              decoration: InputDecoration(
                                labelText: 'Bangumi 作品名',
                                border: const OutlineInputBorder(),
                                suffixIcon: IconButton(
                                  tooltip: '重新搜索',
                                  icon: const Icon(Icons.search),
                                  onPressed: busy ? null : () => _load(_search),
                                ),
                              ),
                            ),
                            if (_choices.isNotEmpty) ...[
                              const SizedBox(height: 10),
                              DecoratedBox(
                                decoration: BoxDecoration(
                                  color: const Color(0xFFFDFAFA),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: BangumiTheme.divider,
                                  ),
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                  ),
                                  child: DropdownButtonHideUnderline(
                                    child: DropdownButton<BangumiSubject>(
                                      isExpanded: true,
                                      value: _subject,
                                      dropdownColor: const Color(0xFFFFFCFD),
                                      borderRadius: BorderRadius.circular(14),
                                      icon: const Icon(
                                        Icons.keyboard_arrow_down_rounded,
                                        color: BangumiTheme.primaryPink,
                                      ),
                                      style: const TextStyle(
                                        fontSize: 13.5,
                                        color: Color(0xFF2B2023),
                                      ),
                                      onChanged: busy
                                          ? null
                                          : (s) => _load(() => _preview(s!)),
                                      items: [
                                        for (final s in _choices)
                                          DropdownMenuItem(
                                            value: s,
                                            child: Text(
                                              _title(s),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ],
                        if (_error != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 12),
                            child: Text(
                              _error!,
                              style: TextStyle(color: colors.error),
                            ),
                          ),
                        if (_episodes.isNotEmpty) ...[
                          const SizedBox(height: 14),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Text(
                                          '匹配 $count / ${matches.length} 个文件',
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                        if (_manualSelections.isNotEmpty) ...[
                                          const SizedBox(width: 8),
                                          TextButton(
                                            style: TextButton.styleFrom(
                                              visualDensity:
                                                  VisualDensity.compact,
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                horizontal: 8,
                                              ),
                                              minimumSize: Size.zero,
                                              tapTargetSize:
                                                  MaterialTapTargetSize
                                                      .shrinkWrap,
                                            ),
                                            onPressed: busy
                                                ? null
                                                : () => setState(
                                                      _manualSelections.clear,
                                                    ),
                                            child: const Text('重置手动'),
                                          ),
                                        ],
                                      ],
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      '请核对作品、季度和话数；未自动命中的文件可点右侧手动选集',
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodySmall,
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 12),
                              SizedBox(
                                width: 112,
                                child: TextField(
                                  enabled: !busy,
                                  controller: _offset,
                                  onChanged: (_) => setState(() {}),
                                  decoration: InputDecoration(
                                    isDense: true,
                                    labelText: '集数偏移',
                                    border: const OutlineInputBorder(),
                                    errorText: valid ? null : '请输入整数',
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          for (final match in matches)
                            _PreviewRow(
                              match: match,
                              episodes: _episodes,
                              enabled: !busy,
                              onSelectEpisode: (ep) => setState(() {
                                _manualSelections[match.file.filePath] = ep;
                              }),
                              onResetAuto: () => setState(() {
                                _manualSelections.remove(match.file.filePath);
                              }),
                            ),
                        ],
                      ],
                    ),
                  ),
                  const Divider(),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          allManual
                              ? '手动指定仅保存到本机，不会锁死同目录其他视频。'
                              : '只保存到本机，重扫时自动补齐同组新集。',
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton(
                        onPressed: busy || count == 0 || !valid
                            ? null
                            : () => _confirm(offset),
                        child: Text(_saving ? '保存中…' : '确认关联 $count 个'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PreviewRow extends StatelessWidget {
  const _PreviewRow({
    required this.match,
    required this.episodes,
    required this.enabled,
    required this.onSelectEpisode,
    required this.onResetAuto,
  });

  static const int _actionResetAuto = -1;
  static const int _actionSkip = 0;

  final EpisodeMatch match;
  final List<BangumiEpisode> episodes;
  final bool enabled;
  final ValueChanged<BangumiEpisode?> onSelectEpisode;
  final VoidCallback onResetAuto;

  static String _formatSort(double sort) =>
      sort == sort.truncateToDouble() ? '${sort.toInt()}' : '$sort';

  static String _formatEpisodeLabel(BangumiEpisode ep) {
    final prefix = ep.type == 1 ? 'SP ${_formatSort(ep.sort)}' : '第 ${_formatSort(ep.sort)} 话';
    final title = (ep.nameCn != null && ep.nameCn!.trim().isNotEmpty)
        ? ep.nameCn!.trim()
        : ep.name.trim();
    return title.isEmpty ? prefix : '$prefix  $title';
  }

  @override
  Widget build(BuildContext context) {
    final ep = match.episode;
    final color = Theme.of(context).colorScheme;
    final episodeById = <int, BangumiEpisode>{
      for (final item in episodes) item.id: item,
    };

    final statusText = ep == null
        ? '跳过 · ${match.reason}'
        : (match.isManual ? '手动指定' : '自动匹配');

    final pillLabel = ep == null ? '手动选择剧集' : _formatEpisodeLabel(ep);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                ep == null ? Icons.remove_circle_outline : Icons.check_circle,
                size: 20,
                color: ep == null ? color.outline : color.primary,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Tooltip(
                  message: match.file.fileName,
                  child: Text(
                    match.file.fileName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Padding(
            padding: const EdgeInsets.only(left: 30),
            child: Row(
              children: [
                Text(
                  statusText,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: ep == null
                        ? color.onSurfaceVariant
                        : (match.isManual
                            ? BangumiTheme.primaryPink
                            : BangumiTheme.successText),
                    fontWeight:
                        ep != null ? FontWeight.w600 : FontWeight.w400,
                  ),
                ),
                const SizedBox(width: 10),
                Flexible(
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: PopupMenuButton<int>(
                      enabled: enabled,
                      tooltip: '为 ${match.file.fileName} 选择对应剧集',
                      constraints: const BoxConstraints(
                        minWidth: 200,
                        maxWidth: 340,
                        maxHeight: 360,
                      ),
                      onSelected: (value) {
                        if (value == _actionResetAuto) {
                          onResetAuto();
                        } else if (value == _actionSkip) {
                          onSelectEpisode(null);
                        } else {
                          final picked = episodeById[value];
                          if (picked != null) onSelectEpisode(picked);
                        }
                      },
                      itemBuilder: (context) => [
                        if (match.isManual)
                          const BangumiPopupItem<int>(
                            value: _actionResetAuto,
                            label: '恢复自动匹配',
                            leadingIcon: Icons.auto_fix_high_rounded,
                          ),
                        BangumiPopupItem<int>(
                          value: _actionSkip,
                          label: '跳过（不关联）',
                          checked: ep == null,
                          leadingIcon: Icons.block_rounded,
                        ),
                        for (final candidate in episodes)
                          BangumiPopupItem<int>(
                            value: candidate.id,
                            label: _formatEpisodeLabel(candidate),
                            checked: ep?.id == candidate.id,
                            leadingIcon: candidate.type == 1
                                ? Icons.star_outline_rounded
                                : Icons.play_circle_outline_rounded,
                          ),
                      ],
                      child: BangumiDropdownPill(
                        label: pillLabel,
                        icon: ep == null
                            ? Icons.playlist_add_rounded
                            : Icons.edit_outlined,
                        highlighted: ep == null || match.isManual,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
