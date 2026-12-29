import 'dart:io';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../../app/bangumi_theme.dart';
import '../../../app/bangumi_toast.dart';
import '../../../core/database/app_database.dart';
import '../../../core/utils/episode_parser.dart';
import '../../../core/utils/external_url_launcher.dart';
import '../../bangumi/domain/bangumi_models.dart';
import '../data/library_repository.dart';
import '../data/library_scanner.dart';
import '../domain/episode_match.dart';
import 'library_controller.dart';

String _formatEpisodeSort(double sort) =>
    sort == sort.truncateToDouble() ? '${sort.toInt()}' : '$sort';

String _formatEpisodeOption(BangumiEpisode ep) {
  final sortStr = _formatEpisodeSort(ep.sort);
  final prefix = switch (ep.type) {
    0 => '第 $sortStr 话',
    1 => 'SP $sortStr',
    2 => 'OP $sortStr',
    3 => 'ED $sortStr',
    4 => 'PV $sortStr',
    5 => 'MAD $sortStr',
    _ => '其它 $sortStr',
  };
  final title = (ep.nameCn != null && ep.nameCn!.trim().isNotEmpty)
      ? ep.nameCn!.trim()
      : ep.name.trim();
  return title.isEmpty ? prefix : '$prefix  $title';
}

int? _extractDirectSubjectId(String input) {
  final trimmed = input.trim();
  if (RegExp(r'^\d{1,9}$').hasMatch(trimmed)) {
    return int.tryParse(trimmed);
  }
  final urlMatch = RegExp(
    r'(?:bgm\.tv|bangumi\.tv|chii\.in)/subject/(\d+)',
    caseSensitive: false,
  ).firstMatch(trimmed);
  if (urlMatch != null) {
    return int.tryParse(urlMatch.group(1)!);
  }
  return null;
}

/// 场景 1：将某一个本地视频文件手动匹配到指定 Bangumi 作品的指定某一集（支持正片与 SP，支持解绑）。
Future<bool> showSingleFileBindDialog(
  BuildContext context,
  WidgetRef ref, {
  required LocalMediaFile file,
  String? initialSubjectTitle,
}) async {
  final changed = await showDialog<bool>(
    context: context,
    useRootNavigator: false,
    builder: (_) => _SingleFileBindDialog(
      file: file,
      initialSubjectTitle: initialSubjectTitle,
    ),
  );
  if (changed == true && ref.read(libraryControllerProvider.exists)) {
    await ref.read(libraryControllerProvider.notifier).reload();
  }
  return changed == true;
}

/// 场景 2：从作品详情页打开某一集，直接为这一集绑定（或更换）某一个本地视频文件。
Future<bool> showBindFileToEpisodeDialog(
  BuildContext context,
  WidgetRef ref, {
  required BangumiSubject subject,
  required BangumiEpisode episode,
  LocalMediaFile? currentFile,
}) async {
  final changed = await showDialog<bool>(
    context: context,
    useRootNavigator: false,
    builder: (_) => _BindFileToEpisodeDialog(
      subject: subject,
      episode: episode,
      currentFile: currentFile,
    ),
  );
  if (changed == true && ref.read(libraryControllerProvider.exists)) {
    await ref.read(libraryControllerProvider.notifier).reload();
  }
  return changed == true;
}

class _SingleFileBindDialog extends ConsumerStatefulWidget {
  const _SingleFileBindDialog({
    required this.file,
    this.initialSubjectTitle,
  });

  final LocalMediaFile file;
  final String? initialSubjectTitle;

  @override
  ConsumerState<_SingleFileBindDialog> createState() =>
      _SingleFileBindDialogState();
}

class _SingleFileBindDialogState extends ConsumerState<_SingleFileBindDialog> {
  final _queryController = TextEditingController();
  List<BangumiSubject> _subjects = const [];
  BangumiSubject? _selectedSubject;
  List<BangumiEpisode> _episodes = const [];
  BangumiEpisode? _selectedEpisode;
  bool _loading = false;
  bool _saving = false;
  String? _error;

  LibraryRepository get _repo => ref.read(libraryRepositoryProvider);

  @override
  void initState() {
    super.initState();
    final initialTitle = widget.initialSubjectTitle?.trim() ?? '';
    if (initialTitle.isNotEmpty) {
      _queryController.text = initialTitle;
    } else {
      final groups = VideoGroup.split([
        ScannedVideoFile(
          filePath: widget.file.filePath,
          fileName: widget.file.fileName,
          fileSize: widget.file.fileSize,
          parsedEpisode: EpisodeParser.parse(widget.file.fileName),
        ),
      ]);
      final kw = groups.firstOrNull?.keyword.trim() ?? '';
      // 跳过纯 OVA / Movies 等无意义关键词，方便用户直接输入想绑定的番名
      if (kw.length >= 2 &&
          !RegExp(r'^(?:ova|oad|sp|movies|downloads|anime)$', caseSensitive: false)
              .hasMatch(kw)) {
        _queryController.text = kw;
      }
    }

    if (widget.file.bgmSubjectId != null) {
      _loadInitialBoundSubject(widget.file.bgmSubjectId!);
    } else if (_queryController.text.isNotEmpty) {
      _search();
    }
  }

  @override
  void dispose() {
    _queryController.dispose();
    super.dispose();
  }

  Future<void> _loadInitialBoundSubject(int subjectId) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final subj = await _repo.catalog.getSubject(subjectId);
      if (!mounted) return;
      _subjects = [subj];
      if (_queryController.text.isEmpty) {
        _queryController.text = subj.displayTitle;
      }
      await _selectSubject(subj, preferredEpisodeId: widget.file.bgmEpisodeId);
    } catch (_) {
      if (_queryController.text.isNotEmpty) {
        await _search();
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _search() async {
    final raw = _queryController.text.trim();
    if (raw.isEmpty || _saving) return;
    setState(() {
      _loading = true;
      _error = null;
      _subjects = const [];
      _selectedSubject = null;
      _episodes = const [];
      _selectedEpisode = null;
    });
    try {
      final directId = _extractDirectSubjectId(raw);
      final List<BangumiSubject> found;
      if (directId != null && directId > 0) {
        found = [await _repo.catalog.getSubject(directId)];
      } else {
        found = await _repo.catalog.searchAnime(raw);
      }
      if (!mounted) return;
      _subjects = found;
      if (found.isEmpty) {
        _error = '未找到匹配的 Bangumi 动画，请换关键词或直接输入条目编号（如 77756）';
      } else {
        await _selectSubject(found.first);
      }
    } on FormatException catch (e) {
      if (mounted) _error = e.message;
    } catch (_) {
      if (mounted) _error = '检索失败，请检查网络连接后重试';
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _selectSubject(
    BangumiSubject subject, {
    int? preferredEpisodeId,
  }) async {
    setState(() {
      _selectedSubject = subject;
      _loading = true;
      _error = null;
      _episodes = const [];
      _selectedEpisode = null;
    });
    try {
      final mainEps = await _repo.catalog.getMainEpisodes(subject.id);
      var spEps = const <BangumiEpisode>[];
      try {
        spEps = await _repo.catalog.getSpecialEpisodes(subject.id);
      } catch (_) {}
      if (!mounted) return;
      final combined = [...mainEps, ...spEps];
      BangumiEpisode? picked;
      if (preferredEpisodeId != null) {
        picked = combined
            .where((e) => e.id == preferredEpisodeId)
            .firstOrNull;
      }
      if (picked == null) {
        final parsed =
            widget.file.episodeSort ?? EpisodeParser.parse(widget.file.fileName);
        if (parsed != null) {
          picked = mainEps
              .where((e) => (e.sort - parsed).abs() < 1e-4)
              .firstOrNull;
        }
      }
      picked ??= combined.length == 1 ? combined.single : combined.firstOrNull;

      setState(() {
        _episodes = combined;
        _selectedEpisode = picked;
        if (combined.isEmpty) {
          _error = '该作品暂无可关联剧集';
        }
      });
    } catch (_) {
      if (mounted) _error = '拉取剧集列表失败，请重试';
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _save() async {
    final subject = _selectedSubject;
    final episode = _selectedEpisode;
    if (subject == null || episode == null || _saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await _repo.bindSingleFileToEpisode(
        filePath: widget.file.filePath,
        subject: subject,
        episode: episode,
      );
      if (!mounted) return;
      BangumiToast.show(
        context,
        '已将 ${widget.file.fileName} 关联到 ${subject.displayTitle} ${_formatEpisodeOption(episode)}',
        type: BangumiToastType.success,
      );
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = e is FormatException
            ? e.message
            : (e is StateError ? e.message : '保存关联失败：$e');
      });
    }
  }

  Future<void> _unbind() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await _repo.unbindSingleFile(widget.file.filePath);
      if (!mounted) return;
      BangumiToast.show(
        context,
        '已解除 ${widget.file.fileName} 的作品关联',
        type: BangumiToastType.info,
      );
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = '解除关联失败：$e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final busy = _loading || _saving;
    return AlertDialog(
      titlePadding: const EdgeInsets.fromLTRB(22, 20, 16, 8),
      contentPadding: const EdgeInsets.fromLTRB(22, 8, 22, 16),
      actionsPadding: const EdgeInsets.fromLTRB(18, 0, 18, 16),
      title: Row(
        children: [
          const Expanded(
            child: Text(
              '手动关联单个视频',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
            ),
          ),
          IconButton(
            tooltip: '关闭',
            onPressed: _saving ? null : () => Navigator.of(context).pop(false),
            icon: const Icon(Icons.close_rounded),
          ),
        ],
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 420, maxWidth: 540),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DecoratedBox(
                decoration: BoxDecoration(
                  color: BangumiTheme.sakuraSoft,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: BangumiTheme.sakuraBorder),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.file.fileName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          color: BangumiTheme.onSakuraDark,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        p.dirname(widget.file.filePath),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 11.5,
                          color: Color(0xFF7B5159),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _queryController,
                enabled: !busy,
                onSubmitted: (_) => _search(),
                decoration: InputDecoration(
                  labelText: '搜索 Bangumi 作品名或条目编号',
                  hintText: '例如：学生会的一己之见 或 77756',
                  border: const OutlineInputBorder(),
                  suffixIcon: IconButton(
                    tooltip: '搜索作品',
                    onPressed: busy ? null : _search,
                    icon: const Icon(Icons.search_rounded),
                  ),
                ),
              ),
              if (_loading) ...[
                const SizedBox(height: 10),
                const LinearProgressIndicator(),
              ],
              if (_subjects.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(
                  '选择作品',
                  style: Theme.of(context).textTheme.labelMedium,
                ),
                const SizedBox(height: 6),
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: const Color(0xFFFDFAFA),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: BangumiTheme.divider),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: DropdownButtonHideUnderline(
                      child: DropdownButton<BangumiSubject>(
                        isExpanded: true,
                        value: _selectedSubject,
                        dropdownColor: const Color(0xFFFFFCFD),
                        borderRadius: BorderRadius.circular(14),
                        onChanged: busy
                            ? null
                            : (subj) {
                                if (subj != null) _selectSubject(subj);
                              },
                        items: [
                          for (final s in _subjects)
                            DropdownMenuItem(
                              value: s,
                              child: Text(
                                [s.displayTitle, ?s.date, '#${s.id}']
                                    .join(' · '),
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
              if (_episodes.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(
                  '选择对应剧集（含正片与 SP）',
                  style: Theme.of(context).textTheme.labelMedium,
                ),
                const SizedBox(height: 6),
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: const Color(0xFFFDFAFA),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: BangumiTheme.divider),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: DropdownButtonHideUnderline(
                      child: DropdownButton<BangumiEpisode>(
                        isExpanded: true,
                        value: _selectedEpisode,
                        dropdownColor: const Color(0xFFFFFCFD),
                        borderRadius: BorderRadius.circular(14),
                        onChanged: busy
                            ? null
                            : (ep) => setState(() => _selectedEpisode = ep),
                        items: [
                          for (final ep in _episodes)
                            DropdownMenuItem(
                              value: ep,
                              child: Text(
                                _formatEpisodeOption(ep),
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
              if (_error != null) ...[
                const SizedBox(height: 10),
                Text(
                  _error!,
                  style: TextStyle(
                    fontSize: 12.5,
                    color: Theme.of(context).colorScheme.error,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        if (widget.file.bgmSubjectId != null)
          TextButton(
            onPressed: busy ? null : _unbind,
            child: const Text('解除关联'),
          ),
        OutlinedButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(false),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: busy || _selectedSubject == null || _selectedEpisode == null
              ? null
              : _save,
          child: Text(_saving ? '保存中…' : '确认绑定'),
        ),
      ],
    );
  }
}

class _BindFileToEpisodeDialog extends ConsumerStatefulWidget {
  const _BindFileToEpisodeDialog({
    required this.subject,
    required this.episode,
    this.currentFile,
  });

  final BangumiSubject subject;
  final BangumiEpisode episode;
  final LocalMediaFile? currentFile;

  @override
  ConsumerState<_BindFileToEpisodeDialog> createState() =>
      _BindFileToEpisodeDialogState();
}

class _BindFileToEpisodeDialogState
    extends ConsumerState<_BindFileToEpisodeDialog> {
  final _pathController = TextEditingController();
  final _filterController = TextEditingController();
  List<LocalMediaFile> _libraryFiles = const [];
  bool _loadingFiles = true;
  bool _saving = false;
  String? _error;

  LibraryRepository get _repo => ref.read(libraryRepositoryProvider);

  @override
  void initState() {
    super.initState();
    if (widget.currentFile != null) {
      _pathController.text = widget.currentFile!.filePath;
    }
    _loadLibraryFiles();
  }

  @override
  void dispose() {
    _pathController.dispose();
    _filterController.dispose();
    super.dispose();
  }

  Future<void> _loadLibraryFiles() async {
    try {
      final snap = await _repo.loadSnapshot();
      if (!mounted) return;
      // 优先列出未关联视频，其次列出现有库内文件方便改绑
      final all = <LocalMediaFile>[
        ...snap.unmatchedFiles,
        for (final g in snap.animeGroups) ...g.episodes,
      ];
      setState(() {
        _libraryFiles = all;
        _loadingFiles = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loadingFiles = false);
    }
  }

  Future<void> _pickFileFromOs() async {
    final picked = await ExternalUrlLauncher.pickLocalVideoFile(
      prompt: '选择要绑定到 ${_formatEpisodeOption(widget.episode)} 的视频文件',
    );
    if (!mounted || picked == null) return;
    setState(() {
      _pathController.text = picked;
      _error = null;
    });
  }

  Future<void> _save() async {
    final path = _pathController.text.trim();
    if (path.isEmpty || _saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      // 若正在为同一集更换文件，先解除旧文件的绑定
      final oldFile = widget.currentFile;
      if (oldFile != null && p.normalize(oldFile.filePath) != p.normalize(path)) {
        await _repo.unbindSingleFile(oldFile.filePath);
      }
      await _repo.bindSingleFileToEpisode(
        filePath: path,
        subject: widget.subject,
        episode: widget.episode,
      );
      if (!mounted) return;
      BangumiToast.show(
        context,
        '已将 ${p.basename(path)} 绑定到 ${_formatEpisodeOption(widget.episode)}',
        type: BangumiToastType.success,
      );
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = e is FormatException
            ? e.message
            : (e is StateError ? e.message : '绑定失败：$e');
      });
    }
  }

  Future<void> _unbindCurrent() async {
    final cur = widget.currentFile;
    if (cur == null || _saving) return;
    setState(() => _saving = true);
    try {
      await _repo.unbindSingleFile(cur.filePath);
      if (!mounted) return;
      BangumiToast.show(
        context,
        '已解除本集的本地视频绑定',
        type: BangumiToastType.info,
      );
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = '解绑失败：$e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final filter = _filterController.text.trim().toLowerCase();
    final filtered = filter.isEmpty
        ? _libraryFiles
        : _libraryFiles
            .where(
              (f) =>
                  f.fileName.toLowerCase().contains(filter) ||
                  f.filePath.toLowerCase().contains(filter),
            )
            .toList();
    final selectedPath = _pathController.text.trim();

    return Dialog(
      insetPadding: const EdgeInsets.all(16),
      child: DropTarget(
        enabled: !_saving,
        acceptedKinds: const {DropItemKind.file},
        onDrop: (details) {
          final item = details.items.firstOrNull;
          final droppedPath = item is DropFileItem ? item.localPath : null;
          if (droppedPath != null && droppedPath.isNotEmpty) {
            setState(() {
              _pathController.text = droppedPath;
              _error = null;
            });
          }
        },
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 620, maxHeight: 620),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        '为本集绑定本地视频',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: '关闭',
                      onPressed: _saving
                          ? null
                          : () => Navigator.of(context).pop(false),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: BangumiTheme.sakuraSoft,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: BangumiTheme.sakuraBorder),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    child: Text(
                      '${widget.subject.displayTitle}  ·  ${_formatEpisodeOption(widget.episode)}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: BangumiTheme.onSakuraDark,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _pathController,
                        enabled: !_saving,
                        onChanged: (_) => setState(() => _error = null),
                        decoration: const InputDecoration(
                          labelText: '拖入视频、浏览选择或粘贴绝对路径',
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton.tonalIcon(
                      onPressed: _saving ? null : _pickFileFromOs,
                      icon: const Icon(Icons.folder_open_rounded, size: 17),
                      label: const Text('浏览文件'),
                    ),
                  ],
                ),
                if (_error != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    _error!,
                    style: TextStyle(
                      fontSize: 12.5,
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ],
                const SizedBox(height: 14),
                Row(
                  children: [
                    Text(
                      '或从本地媒体库直接点选',
                      style: Theme.of(context).textTheme.labelMedium,
                    ),
                    const Spacer(),
                    if (_libraryFiles.isNotEmpty)
                      SizedBox(
                        width: 210,
                        child: TextField(
                          controller: _filterController,
                          enabled: !_saving,
                          onChanged: (_) => setState(() {}),
                          decoration: const InputDecoration(
                            hintText: '筛选文件名…',
                            isDense: true,
                            prefixIcon: Icon(Icons.search_rounded, size: 16),
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: Material(
                    color: const Color(0xFFFDFAFA),
                    clipBehavior: Clip.antiAlias,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                      side: const BorderSide(color: BangumiTheme.divider),
                    ),
                    child: _loadingFiles
                        ? const Center(child: CircularProgressIndicator())
                        : filtered.isEmpty
                            ? const Center(
                                child: Text(
                                  '暂无可选的已扫描视频，可直接拖入文件或点击上方「浏览文件」',
                                  textAlign: TextAlign.center,
                                ),
                              )
                            : ListView.separated(
                                itemCount: filtered.length,
                                separatorBuilder: (_, _) =>
                                    const Divider(height: 1),
                                itemBuilder: (context, index) {
                                  final item = filtered[index];
                                  final isSelected = selectedPath.isNotEmpty &&
                                      p.normalize(selectedPath) ==
                                          p.normalize(item.filePath);
                                  final exists = File(item.filePath).existsSync();
                                  return ListTile(
                                    dense: true,
                                    selected: isSelected,
                                    selectedTileColor: BangumiTheme.sakuraSoft,
                                    leading: Icon(
                                      isSelected
                                          ? Icons.check_circle_rounded
                                          : (item.bgmSubjectId == null
                                              ? Icons.video_file_outlined
                                              : Icons.link_rounded),
                                      size: 20,
                                      color: isSelected
                                          ? BangumiTheme.primaryPink
                                          : null,
                                    ),
                                    title: Text(
                                      item.fileName,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    subtitle: Text(
                                      [
                                        if (item.bgmSubjectId == null)
                                          '未关联'
                                        else
                                          '已关联其他条目',
                                        p.dirname(item.filePath),
                                        if (!exists) '文件不存在',
                                      ].join(' · '),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    onTap: _saving
                                        ? null
                                        : () => setState(() {
                                              _pathController.text =
                                                  item.filePath;
                                              _error = null;
                                            }),
                                  );
                                },
                              ),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    if (widget.currentFile != null)
                      TextButton(
                        onPressed: _saving ? null : _unbindCurrent,
                        child: const Text('解除当前绑定'),
                      ),
                    const Spacer(),
                    OutlinedButton(
                      onPressed: _saving
                          ? null
                          : () => Navigator.of(context).pop(false),
                      child: const Text('取消'),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      onPressed:
                          _saving || selectedPath.isEmpty ? null : _save,
                      child: Text(_saving ? '保存中…' : '确认绑定'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
