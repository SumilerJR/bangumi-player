import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../../app/bangumi_theme.dart';
import '../../../app/bangumi_toast.dart';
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
    _episodes = await _repo.catalog.getMainEpisodes(subject.id);
    if (_episodes.isEmpty) _error = '此条目暂无正片数据，请检查所选作品';
  }

  Future<void> _confirm(int offset) async {
    setState(() => _saving = true);
    try {
      final count = await _repo.confirm(_group!, _subject!, _episodes, offset);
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
        ? _group!.preview(_episodes, offset)
        : const <EpisodeMatch>[];
    final count = matches.where((m) => m.episode != null).length;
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
                              _group = null;
                              _groups = [];
                            }),
                            decoration: InputDecoration(
                              labelText: '拖入文件夹或输入绝对路径',
                              border: const OutlineInputBorder(),
                              suffixIcon: TextButton(
                                onPressed: busy ? null : _inspect,
                                child: const Text('扫描'),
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
                            children: [
                              Expanded(
                                child: Text(
                                  '匹配 $count / ${matches.length} 个文件\n请核对作品、季度和话数',
                                ),
                              ),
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
                          const SizedBox(height: 12),
                          for (final match in matches)
                            _PreviewRow(match: match),
                        ],
                      ],
                    ),
                  ),
                  const Divider(),
                  Row(
                    children: [
                      const Expanded(child: Text('只保存到本机，重扫时自动补齐同组新集。')),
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
  const _PreviewRow({required this.match});
  final EpisodeMatch match;

  @override
  Widget build(BuildContext context) {
    final ep = match.episode;
    final color = Theme.of(context).colorScheme;
    return ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      leading: Icon(
        ep == null ? Icons.remove_circle_outline : Icons.check_circle,
        color: ep == null ? color.outline : color.primary,
      ),
      title: Tooltip(
        message: match.file.fileName,
        child: Text(
          match.file.fileName,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      subtitle: Text(
        ep == null
            ? '跳过 · ${match.reason}'
            : '第 ${ep.sort == ep.sort.truncateToDouble() ? ep.sort.toInt() : ep.sort} 话  ${ep.nameCn?.isNotEmpty == true ? ep.nameCn : ep.name}',
      ),
    );
  }
}
