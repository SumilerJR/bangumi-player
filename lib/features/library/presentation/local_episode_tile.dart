import 'package:material_ui/material_ui.dart';

import '../../../core/database/app_database.dart';

/// 本地续播位置属于文件，和追番卡片上的 Bangumi 已看集数分别显示。
class LocalEpisodeTile extends StatelessWidget {
  const LocalEpisodeTile({super.key, required this.file, required this.onTap});

  final LocalMediaFile file;
  final VoidCallback onTap;

  String _formatMs(int ms) {
    final totalSec = ms ~/ 1000;
    final m = (totalSec ~/ 60).toString().padLeft(2, '0');
    final s = (totalSec % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final sort = file.episodeSort;
    final progress = file.lastPositionMs > 3000
        ? '继续播放 ${_formatMs(file.lastPositionMs)}'
        : '播放';
    return ListTile(
      leading: Icon(
        file.bgmSynced
            ? Icons.check_circle_rounded
            : Icons.play_circle_outline_rounded,
        color: file.bgmSynced
            ? Theme.of(context).colorScheme.primary
            : Theme.of(context).colorScheme.onSurfaceVariant,
      ),
      title: Text(file.fileName, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        [
          if (sort != null && sort.isFinite && sort >= 0)
            '第 ${sort == sort.truncateToDouble() ? sort.toInt() : sort} 话',
          progress,
          if (file.bgmSynced) 'Bangumi 已点格子',
        ].join(' · '),
      ),
      onTap: onTap,
    );
  }
}
