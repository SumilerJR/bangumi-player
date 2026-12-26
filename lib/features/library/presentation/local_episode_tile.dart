import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../../app/bangumi_theme.dart';
import '../../../core/database/app_database.dart';

/// 格式化视频播放时间（超过 1 小时显示 `H:MM:SS`，否则 `MM:SS`）。
String formatPlaybackDuration(int ms) {
  final totalSec = (ms / 1000).floor().clamp(0, 864000);
  final hours = totalSec ~/ 3600;
  final minutes = (totalSec % 3600) ~/ 60;
  final seconds = totalSec % 60;
  if (hours > 0) {
    return '$hours:${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
  }
  return '${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
}

/// 格式化剩余时长文案（如「剩 11 分钟」或「剩 42 秒」）。
String formatRemainingDuration(int remainingMs) {
  if (remainingMs <= 0) return '';
  final totalSec = (remainingMs / 1000).ceil();
  if (totalSec >= 3600) {
    final h = totalSec ~/ 3600;
    final m = (totalSec % 3600) ~/ 60;
    return m > 0 ? '剩 $h 小时 $m 分钟' : '剩 $h 小时';
  }
  if (totalSec >= 60) {
    return '剩 ${(totalSec / 60).ceil()} 分钟';
  }
  return '剩 $totalSec 秒';
}

/// 本地视频文件的观看进度快照（用于行背景进度填充、进度百分比与续播推荐）。
class LocalMediaProgress {
  const LocalMediaProgress({
    required this.lastPositionMs,
    required this.durationMs,
    required this.ratio,
    required this.hasStarted,
    required this.isCompleted,
  });

  factory LocalMediaProgress.of(LocalMediaFile file) {
    final pos = file.lastPositionMs;
    final dur = file.durationMs;
    final hasStarted = pos > 3000;
    final double? ratio =
        (dur > 0 && hasStarted) ? (pos / dur).clamp(0.0, 1.0) : null;
    final isCompleted = ratio != null && ratio >= 0.90;
    return LocalMediaProgress(
      lastPositionMs: pos,
      durationMs: dur,
      ratio: ratio,
      hasStarted: hasStarted,
      isCompleted: isCompleted,
    );
  }

  final int lastPositionMs;
  final int durationMs;

  /// `0.0 ~ 1.0` 的观看比例；未开始播放或暂无时长信息时为 `null`。
  final double? ratio;
  final bool hasStarted;
  final bool isCompleted;

  bool get isInProgress => hasStarted && !isCompleted;

  int? get percent => ratio == null ? null : (ratio! * 100).round().clamp(0, 100);

  int get remainingMs =>
      (durationMs > 0 && durationMs > lastPositionMs)
          ? durationMs - lastPositionMs
          : 0;

  /// 单行展示的简洁进度文案。
  String get summaryLabel {
    if (isCompleted) {
      return durationMs > 0
          ? '已看完 · ${formatPlaybackDuration(durationMs)}'
          : '已看完';
    }
    if (hasStarted && ratio != null) {
      final remain = formatRemainingDuration(remainingMs);
      final base =
          '已看 $percent% · ${formatPlaybackDuration(lastPositionMs)} / ${formatPlaybackDuration(durationMs)}';
      return remain.isNotEmpty ? '$base · $remain' : base;
    }
    if (hasStarted) {
      return '继续播放 ${formatPlaybackDuration(lastPositionMs)}';
    }
    if (durationMs > 0) {
      return '未播放 · ${formatPlaybackDuration(durationMs)}';
    }
    return '未播放';
  }
}

/// 从常见字幕组 / BDRip 文件名中提取轻量规格胶囊（最多 4 个，避免视觉拥挤）。
List<String> extractVideoMediaTags(String fileName) {
  final tags = <String>[];
  final upper = fileName.toUpperCase();

  void addOnce(String tag) {
    if (!tags.contains(tag)) tags.add(tag);
  }

  // 1. 分辨率
  if (RegExp(r'(^|[^0-9])(2160P|4K)([^A-Z0-9]|$)').hasMatch(upper)) {
    addOnce('4K');
  } else if (RegExp(r'(^|[^0-9])1080P([^A-Z0-9]|$)').hasMatch(upper)) {
    addOnce('1080p');
  } else if (RegExp(r'(^|[^0-9])720P([^A-Z0-9]|$)').hasMatch(upper)) {
    addOnce('720p');
  }

  // 2. 片源类型
  if (RegExp(r'(BDRIP|BLU-?RAY)').hasMatch(upper)) {
    addOnce('BDRip');
  } else if (RegExp(r'(WEBRIP|WEB-?DL)').hasMatch(upper)) {
    addOnce('WebRip');
  }

  // 3. 编码 / 位深
  if (RegExp(r'(10-?BIT|MA10P|HI10P)').hasMatch(upper)) {
    addOnce('10bit');
  }
  if (RegExp(r'(HEVC|X265|H\.?265)').hasMatch(upper)) {
    addOnce('HEVC');
  } else if (RegExp(r'(^|[^A-Z0-9])AV1([^A-Z0-9]|$)').hasMatch(upper)) {
    addOnce('AV1');
  }

  // 4. 字幕语种 / 无损音频
  if (fileName.contains('简日') ||
      RegExp(r'(CHS[&_+\-]JPN|SC[&_+\-]JP)').hasMatch(upper)) {
    addOnce('简日');
  } else if (fileName.contains('繁日') ||
      RegExp(r'(CHT[&_+\-]JPN|TC[&_+\-]JP)').hasMatch(upper)) {
    addOnce('繁日');
  } else if (fileName.contains('简中') ||
      fileName.contains('简体') ||
      RegExp(r'[\[\(\s._\-](CHS|SC|GB)[\]\)\s._\-]').hasMatch(upper)) {
    addOnce('简中');
  } else if (fileName.contains('繁中') ||
      fileName.contains('繁体') ||
      RegExp(r'[\[\(\s._\-](CHT|TC|BIG5)[\]\)\s._\-]').hasMatch(upper)) {
    addOnce('繁中');
  } else if (RegExp(r'[\[\(\s._\-]FLAC[\]\)\s._\-]').hasMatch(upper)) {
    addOnce('FLAC');
  }

  // 若未能提取足够信息，补充封装格式
  if (tags.length < 2) {
    final ext = p.extension(fileName).replaceFirst('.', '').toUpperCase();
    if (ext.isNotEmpty && ext.length <= 5) {
      addOnce(ext);
    }
  }

  return tags.take(4).toList(growable: false);
}

/// 整行背景水彩进度填充容器：
/// 根据本地播放百分比从左向右填充柔和底色，并在底部叠加细进度线。
class RowProgressFillBackdrop extends StatelessWidget {
  const RowProgressFillBackdrop({
    super.key,
    required this.ratio,
    required this.isCompleted,
    required this.child,
  });

  final double? ratio;
  final bool isCompleted;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final clamped = ratio?.clamp(0.0, 1.0);
    return Stack(
      children: [
        if (clamped != null && clamped > 0)
          Positioned.fill(
            child: IgnorePointer(
              child: Align(
                alignment: Alignment.centerLeft,
                child: FractionallySizedBox(
                  widthFactor: clamped,
                  heightFactor: 1.0,
                  child: DecoratedBox(
                    key: ValueKey('row_progress_fill_${(clamped * 100).round()}'),
                    decoration: BoxDecoration(
                      color: isCompleted
                          ? const Color(0x14369E68)
                          : const Color(0x1CF09199),
                      border: Border(
                        bottom: BorderSide(
                          color: isCompleted
                              ? const Color(0x88369E68)
                              : BangumiTheme.brandPink,
                          width: 2.5,
                        ),
                        right: !isCompleted && clamped < 0.995
                            ? const BorderSide(
                                color: Color(0x45D96472),
                                width: 1.0,
                              )
                            : BorderSide.none,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        child,
      ],
    );
  }
}

/// 本地视频条目行：完整折行展示文件名、规格标签与整行背景观看进度。
class LocalEpisodeTile extends StatelessWidget {
  const LocalEpisodeTile({
    super.key,
    required this.file,
    required this.onTap,
    this.trailing,
    this.showPath = false,
  });

  final LocalMediaFile file;
  final VoidCallback onTap;
  final Widget? trailing;

  /// 是否在副标题中附带文件所在目录路径，方便区分不同目录的同名视频。
  final bool showPath;

  @override
  Widget build(BuildContext context) {
    final progress = LocalMediaProgress.of(file);
    final tags = extractVideoMediaTags(file.fileName);
    final sort = file.episodeSort;
    final subtitleParts = <String>[
      if (sort != null && sort.isFinite && sort >= 0)
        '第 ${sort == sort.truncateToDouble() ? sort.toInt() : sort} 话',
      progress.summaryLabel,
      if (file.bgmSynced) 'Bangumi 已点格子',
      if (showPath) p.dirname(file.filePath),
    ];

    final leadingIcon = progress.isCompleted
        ? Icons.check_circle_rounded
        : (progress.isInProgress
            ? Icons.play_circle_filled_rounded
            : Icons.play_circle_outline_rounded);
    final leadingColor = progress.isCompleted
        ? const Color(0xFF2E8E5B)
        : (progress.isInProgress || file.bgmSynced
            ? BangumiTheme.primaryPink
            : Theme.of(context).colorScheme.onSurfaceVariant);

    return Tooltip(
      message: file.filePath,
      waitDuration: const Duration(milliseconds: 500),
      child: RowProgressFillBackdrop(
        ratio: progress.ratio,
        isCompleted: progress.isCompleted,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Icon(leadingIcon, size: 22, color: leadingColor),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        file.fileName,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w500,
                          height: 1.35,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            subtitleParts.join(' · '),
                            style: Theme.of(context)
                                .textTheme
                                .bodySmall
                                ?.copyWith(
                                  color: progress.isInProgress
                                      ? BangumiTheme.onSakuraDark
                                      : null,
                                  fontWeight: progress.isInProgress
                                      ? FontWeight.w600
                                      : null,
                                ),
                          ),
                          for (final tag in tags)
                            DecoratedBox(
                              decoration: BoxDecoration(
                                color: BangumiTheme.mutedCardBg,
                                borderRadius: BorderRadius.circular(5),
                                border: Border.all(
                                  color: BangumiTheme.divider,
                                ),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 5.5,
                                  vertical: 1,
                                ),
                                child: Text(
                                  tag,
                                  style: const TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w600,
                                    color: Color(0xFF6E5B5F),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                if (trailing != null) ...[
                  const SizedBox(width: 10),
                  trailing!,
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
