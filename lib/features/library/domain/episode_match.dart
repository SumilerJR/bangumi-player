import 'package:path/path.dart' as p;

import '../../bangumi/domain/bangumi_models.dart';
import '../data/library_scanner.dart';

/// 同名不同季或同一目录下不同作品分别预览。纯数字文件只继承所在目录的规则。
typedef SeriesKey = ({String directory, String series});

class VideoGroup {
  VideoGroup(this.key, this.keyword);
  final SeriesKey key;
  final String keyword;
  final List<ScannedVideoFile> files = [];

  static final _extra = RegExp(
    r'(?:^|[\s._\-\[【(])(?:NC)?(?:OP|ED|PV|SP|OVA|OAD|CM|MENU|TRAILER|EXTRAS?)\d*(?:$|[\s._\-\]】)])|特典|预告',
    caseSensitive: false,
  );
  static final _extrasDirName = RegExp(
    r'^(?:sps?|extras?|bonus|specials?|menus?|pv|cm|ncop|nced|特典|附赠)$',
    caseSensitive: false,
  );
  static final _range = RegExp(
    r'(?:^|[\s\[【]|[Ee])\d{1,3}\s*[-~+&]\s*(?:[Ee])?\d{1,3}(?:$|[\s\]】])',
  );

  /// 判断文件名是否命中特典（NCOP/NCED/SP/OVA/PV 等）或合并集区间（如 01-02）。
  static bool isExtraOrRangeFileName(String fileName) {
    final base = p.basenameWithoutExtension(fileName);
    return _extra.hasMatch(base) || _range.hasMatch(base);
  }

  /// 判断视频文件是否属于 BDRip 附带的特典 / OP / ED（位于 `SPs/` 等特典子目录或文件名命中特典标记）。
  static bool isExtraMediaPath(String filePath) {
    final dirName = p.basename(p.dirname(filePath)).trim();
    if (_extrasDirName.hasMatch(dirName)) return true;
    final base = p.basenameWithoutExtension(filePath);
    return _extra.hasMatch(base);
  }

  /// 当前分组内是否至少包含一个可走自动正片匹配的常规剧集文件（非特典、非合并集且有有效集号）。
  bool get hasAutoMatchableFile => files.any((f) {
    final num = f.parsedEpisode;
    return num != null &&
        num.isFinite &&
        num >= 0 &&
        !isExtraOrRangeFileName(f.fileName);
  });

  /// 当前分组内是否含有带 `SPnn` 编号的特典文件（可尝试自动对应 Bangumi SP 章节）。
  bool get hasSpNumberedFile =>
      files.any((f) => spNumberOf(f.fileName) != null);

  static final _spNumber = RegExp(
    r'(?:^|[\s._\-\[【(])SP\s*0*(\d{1,3})(?:v\d+)?(?:$|[\s._\-\]】)])',
    caseSensitive: false,
  );

  /// 解析文件名中的 `SP01` / `[SP 2]` 编号（不含 NCOP/NCED/PV 等无编号特典）。
  static int? spNumberOf(String fileName) {
    final match = _spNumber.firstMatch(p.basenameWithoutExtension(fileName));
    return match == null ? null : int.tryParse(match.group(1)!);
  }

  static final _season = RegExp(
    r'(?:^|[\s._\[【(-])S(?:eason\s*)?(\d{1,2})(?=E\d|\b|_)|第\s*([一二三四五六七八九十\d]+)\s*季',
    caseSensitive: false,
  );
  static final _episode = RegExp(
    r'(^|[\s._\-])(?:S\d{1,2})?(?:EP?|Episode)\s*\d+|第\s*\d+(?:\.\d+)?\s*[集话話回]|[\[【]\s*\d+(?:\.\d+)?(?:v\d+)?\s*[\]】]|(?:^|[\s._-])\d{1,4}(?:\.\d+)?(?:v\d+)?(?=$|\s*[\[【])',
    caseSensitive: false,
  );

  static String _clean(String text) => text
      .replaceAll(RegExp(r'\[[^\]]*\]|【[^】]*】|\([^)]*\)'), ' ')
      .replaceAll(
        RegExp(
          r'\b(?:\d{3,4}p|x26[45]|HEVC|BluRay|BDRip|WEB-DL)\b.*',
          caseSensitive: false,
        ),
        '',
      )
      .replaceAll(RegExp(r'[._/\\]+'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .replaceAll(RegExp(r'^[\s-]+|[\s-]+$'), '');

  static List<VideoGroup> split(Iterable<ScannedVideoFile> videos) {
    final groups = <SeriesKey, VideoGroup>{};
    for (final file in videos) {
      final dir = p.dirname(file.filePath);
      final base = p.basenameWithoutExtension(file.fileName);
      final season = _season.firstMatch(base);
      final marker = _episode.firstMatch(base);
      final prefix = marker == null ? base : base.substring(0, marker.start);
      var stem = _clean(prefix);
      // 有些发布组连片名也包在方括号中，不能让不同作品都落入纯数字组。
      if (stem.isEmpty) {
        final tags = RegExp(r'[\[【]([^\]】]+)[\]】]').allMatches(prefix);
        for (final tag in tags) {
          final text = _clean(tag.group(1)!);
          if (text.isNotEmpty && !_season.hasMatch(text)) stem = text;
        }
      }
      var keyword = stem.isEmpty ? _clean(p.basename(dir)) : stem;
      if (RegExp(
        r'^(?:season\s*|s)\d+$',
        caseSensitive: false,
      ).hasMatch(keyword)) {
        keyword = _clean(p.basename(p.dirname(dir)));
      }
      final key = (
        directory: dir,
        series: [stem.toLowerCase(), season?[1] ?? season?[2] ?? ''].join('#'),
      );
      groups.putIfAbsent(key, () => VideoGroup(key, keyword)).files.add(file);
    }
    return groups.values.toList();
  }

  /// 自动匹配仅面向正片（`type == 0`），对特典、合并集、重复话数和无可靠集号的文件保持保守跳过；
  /// 当用户在预览弹窗中通过 [manualSelections] 显式指定目标剧集（支持正片与 SP）或手动跳过时，优先采用用户选择。
  List<EpisodeMatch> preview(
    List<BangumiEpisode> episodes,
    int offset, {
    Map<String, BangumiEpisode?> manualSelections = const {},
  }) {
    final bySort = <double, List<BangumiEpisode>>{};
    final bySpSort = <double, List<BangumiEpisode>>{};
    final byId = <int, BangumiEpisode>{};
    for (final episode in episodes) {
      if (episode.id <= 0) continue;
      if (episode.type == 0 || episode.type == 1) {
        byId[episode.id] = episode;
      }
      if (episode.type == 0) {
        (bySort[episode.sort] ??= []).add(episode);
      } else if (episode.type == 1) {
        (bySpSort[episode.sort] ??= []).add(episode);
      }
    }
    final matches = <EpisodeMatch>[];
    for (final file in files) {
      if (manualSelections.containsKey(file.filePath)) {
        final chosen = manualSelections[file.filePath];
        if (chosen == null) {
          matches.add(EpisodeMatch(file, null, '已手动跳过', isManual: true));
        } else {
          final valid = byId[chosen.id];
          matches.add(
            EpisodeMatch(
              file,
              valid,
              valid == null ? '所选剧集不属于当前条目' : '',
              isManual: true,
            ),
          );
        }
        continue;
      }

      final base = p.basenameWithoutExtension(file.fileName);
      final number = file.parsedEpisode;
      final spNumber = spNumberOf(file.fileName);
      if (spNumber != null) {
        // `SPnn` 特典仅在 Bangumi SP 章节存在唯一同编号时自动对应（不叠加正片集数偏移）
        final candidates = bySpSort[spNumber.toDouble()];
        final hit = candidates?.length == 1 ? candidates!.single : null;
        matches.add(
          EpisodeMatch(file, hit, hit == null ? '没有唯一对应的 SP 章节' : ''),
        );
      } else if (_extra.hasMatch(base) || _range.hasMatch(base)) {
        matches.add(EpisodeMatch(file, null, '特典或多集文件'));
      } else if (number == null || !number.isFinite || number < 0) {
        matches.add(EpisodeMatch(file, null, '未识别话数'));
      } else {
        final candidates = bySort[number + offset];
        final hit = candidates?.length == 1 ? candidates!.single : null;
        matches.add(EpisodeMatch(file, hit, hit == null ? '没有唯一对应的正片' : ''));
      }
    }
    return matches;
  }
}

class EpisodeMatch {
  const EpisodeMatch(
    this.file,
    this.episode,
    this.reason, {
    this.isManual = false,
  });
  final ScannedVideoFile file;
  final BangumiEpisode? episode;
  final String reason;
  final bool isManual;
}
