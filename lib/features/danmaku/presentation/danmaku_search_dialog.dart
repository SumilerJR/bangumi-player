import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../data/danmaku_repository.dart';
import '../domain/danmaku_models.dart';
import 'danmaku_controller.dart';

class DanmakuSearchDialog extends ConsumerStatefulWidget {
  const DanmakuSearchDialog({
    super.key,
    this.initialKeyword = '',
  });

  final String initialKeyword;

  @override
  ConsumerState<DanmakuSearchDialog> createState() =>
      _DanmakuSearchDialogState();
}

class _DanmakuSearchDialogState extends ConsumerState<DanmakuSearchDialog> {
  late final TextEditingController _animeController;
  final TextEditingController _episodeController = TextEditingController();

  List<DandanSearchEpisodeItem> _results = const [];
  bool _isSearching = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _animeController = TextEditingController(text: widget.initialKeyword);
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
      title: const Text('手动搜索并绑定弹幕'),
      content: SizedBox(
        width: 560,
        height: 420,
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
                      hintText: '例如：葬送的芙莉莲',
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
                  style: const TextStyle(color: Colors.redAccent, fontSize: 12),
                ),
              ),
            Expanded(
              child: _isSearching
                  ? const Center(child: CircularProgressIndicator())
                  : _results.isEmpty
                      ? const Center(
                          child: Text('输入番剧名搜索后，点击目标单集即可手动绑定（不会在重扫时被覆盖）'),
                        )
                      : ListView.separated(
                          itemCount: _results.length,
                          separatorBuilder: (_, _) => const Divider(height: 1),
                          itemBuilder: (context, index) {
                            final item = _results[index];
                            return ListTile(
                              title: Text(item.animeTitle),
                              subtitle: Text(
                                '${item.episodeTitle} (episodeId: ${item.episodeId})',
                              ),
                              trailing: const Icon(Icons.link_rounded),
                              onTap: () async {
                                Navigator.of(context).pop();
                                await ref
                                    .read(danmakuControllerProvider.notifier)
                                    .manualBindEpisode(item);
                              },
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
