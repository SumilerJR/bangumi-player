import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../data/danmaku_repository.dart';
import '../domain/danmaku_models.dart';
import 'danmaku_controller.dart';

class DanmakuSearchDialog extends ConsumerStatefulWidget {
  const DanmakuSearchDialog({
    super.key,
    this.initialKeyword = '',
    this.initialEpisode = '',
  });

  final String initialKeyword;
  final String initialEpisode;

  @override
  ConsumerState<DanmakuSearchDialog> createState() =>
      _DanmakuSearchDialogState();
}

class _DanmakuSearchDialogState extends ConsumerState<DanmakuSearchDialog> {
  late final TextEditingController _animeController;
  late final TextEditingController _episodeController;

  List<DandanSearchEpisodeItem> _results = const [];
  bool _isSearching = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _animeController = TextEditingController(text: widget.initialKeyword);
    _episodeController = TextEditingController(text: widget.initialEpisode);
    if (widget.initialKeyword.trim().isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _search();
      });
    }
  }

  @override
  void dispose() {
    _animeController.dispose();
    _episodeController.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final keyword = _animeController.text.trim();
    if (keyword.isEmpty) return;

    setState(() {
      _isSearching = true;
      _error = null;
    });

    try {
      final repo = ref.read(danmakuRepositoryProvider);
      final items = await repo.searchEpisodes(
        anime: keyword,
        episode: _episodeController.text.trim(),
      );
      if (!mounted) return;
      setState(() {
        _results = items;
        _isSearching = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isSearching = false;
        _error = '搜索失败：$e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('搜索并添加 / 绑定弹幕源'),
      content: SizedBox(
        width: 620,
        height: 440,
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  flex: 3,
                  child: TextField(
                    controller: _animeController,
                    decoration: const InputDecoration(
                      labelText: '番剧名称',
                      hintText: '例如：咒术回战',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    onSubmitted: (_) => _search(),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _episodeController,
                    decoration: const InputDecoration(
                      labelText: '集数（可选）',
                      hintText: '如 1',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    onSubmitted: (_) => _search(),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: _isSearching ? null : _search,
                  child: const Text('搜索'),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  _error!,
                  style: TextStyle(color: Colors.red.shade700, fontSize: 12),
                ),
              ),
            Expanded(
              child: _isSearching
                  ? const Center(child: CircularProgressIndicator())
                  : _results.isEmpty
                      ? const Center(
                          child: Text('搜索后可将任意平台弹幕源「+ 合并」到当前池，或「仅用此源」'),
                        )
                      : ListView.separated(
                          itemCount: _results.length,
                          separatorBuilder: (_, _) => const Divider(height: 1),
                          itemBuilder: (context, index) {
                            final item = _results[index];
                            final platform = DanmakuPlatformMeta.detect(
                              animeTitle: item.animeTitle,
                              episodeTitle: item.episodeTitle,
                            );
                            final dotColor = Color(platform.signatureColorValue);
                            return ListTile(
                              dense: true,
                              leading: Container(
                                width: 10,
                                height: 10,
                                decoration: BoxDecoration(
                                  color: dotColor,
                                  shape: BoxShape.circle,
                                ),
                              ),
                              title: Text(
                                '[${platform.label}] ${item.animeTitle}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              subtitle: Text(
                                item.episodeTitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              trailing: Wrap(
                                spacing: 6,
                                children: [
                                  FilledButton.tonal(
                                    onPressed: () async {
                                      Navigator.of(context).pop();
                                      await ref
                                          .read(
                                            danmakuControllerProvider.notifier,
                                          )
                                          .addSearchSourceTrack(item);
                                    },
                                    child: const Text('+ 合并'),
                                  ),
                                  OutlinedButton(
                                    onPressed: () async {
                                      Navigator.of(context).pop();
                                      await ref
                                          .read(
                                            danmakuControllerProvider.notifier,
                                          )
                                          .manualBindEpisode(item);
                                    },
                                    child: const Text('仅用此源'),
                                  ),
                                ],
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
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('关闭'),
        ),
      ],
    );
  }
}
