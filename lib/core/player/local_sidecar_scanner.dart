import 'dart:io';

import 'package:path/path.dart' as p;

import '../../features/library/data/library_scanner.dart';
import '../../features/library/domain/episode_match.dart';
import '../constants/app_constants.dart';
import '../utils/episode_parser.dart';

class DiscoveredSubtitleFile {
  const DiscoveredSubtitleFile({
    required this.filePath,
    required this.fileName,
    required this.displayLabel,
    required this.languageCode,
    required this.priority,
    required this.exactStemMatch,
  });

  final String filePath;
  final String fileName;
  final String displayLabel;
  final String languageCode;

  /// 数值越小优先级越高（0 = 简中，1 = 通用中字，2 = 繁中，3 = 其它 ASS，4 = 其它 SRT）。
  final int priority;
  final bool exactStemMatch;
}

class LocalSidecarBundle {
  const LocalSidecarBundle({
    this.subtitles = const [],
    this.danmakuFiles = const [],
    this.fontsDirPath,
  });

  final List<DiscoveredSubtitleFile> subtitles;
  final List<String> danmakuFiles;
  final String? fontsDirPath;
}

/// 本地视频旁置资源扫描器：
/// 不依赖子目录命名，直接按文件格式递归扫描视频所在目录及其「不含视频文件」的子目录（最多 2 层），
/// 发现外挂 `.ass/.ssa/.srt/.vtt/.sup/.sub` 字幕与 `.xml/.json` 弹幕，再按同主干 / 同番同集规则精准匹配。
///
/// 匹配规则：
/// - 任意位置：文件名以视频主干开头（如 `video.sc&jp.ass`）直接命中；
/// - 视频同目录：同集号且作品名一致（跨字幕组同番同集）；
/// - 子目录：若视频目录仅含单部作品，则只需集号一致（兼容 `Yojouhan [01].sc.ass` 这类异语种片名的字幕组目录），
///   否则仍要求作品名一致，避免在 `Movies/` 等公共目录误挂其它番剧字幕。
abstract final class LocalSidecarScanner {
  static const Set<String> supportedSubtitleExtensions = {
    '.ass',
    '.ssa',
    '.srt',
    '.vtt',
    '.sup',
    '.sub',
  };

  static const Set<String> _danmakuExtensions = {'.xml', '.json'};

  static const Set<String> _fontSubfolderNames = {'fonts', 'font', '字体'};

  /// 子目录递归最大深度（视频目录为第 0 层）。
  static const int _maxSubfolderDepth = 2;

  /// 单次扫描最多访问的子目录数量，防止误把超大公共目录整体遍历。
  static const int _maxVisitedSubfolders = 48;

  static bool isSupportedSubtitleFile(String filePath) {
    return supportedSubtitleExtensions.contains(
      p.extension(filePath).toLowerCase(),
    );
  }

  static LocalSidecarBundle scan(String videoFilePath) {
    final videoFile = File(videoFilePath);
    final dirPath = p.dirname(videoFilePath);
    final dir = Directory(dirPath);
    if (!dir.existsSync()) {
      return const LocalSidecarBundle();
    }

    final videoFileName = p.basename(videoFilePath);
    final videoStem = p.basenameWithoutExtension(videoFilePath);
    final videoStemLower = videoStem.toLowerCase();
    final videoEp = EpisodeParser.parse(videoFileName);
    final videoSeriesNorm = _normalizeSeriesKey(
      _extractSeriesKeyword(videoFilePath, videoEp),
    );

    final walk = _walkSidecarFiles(dir);
    final fontsDirPath = walk.fontsDirPath;
    final singleSeriesDir = _isSingleSeriesDirectory(walk.rootVideoFiles);
    final videoIsExtra = VideoGroup.isExtraOrRangeFileName(videoFileName);

    final seenSubPaths = <String>{};
    final subtitles = <DiscoveredSubtitleFile>[];

    for (final candidate in walk.files) {
      final entity = candidate.file;
      if (entity.path == videoFile.path) continue;
      final ext = p.extension(entity.path).toLowerCase();
      if (!supportedSubtitleExtensions.contains(ext)) continue;

      final fileName = p.basename(entity.path);
      final matchKind = _matchCandidateToVideo(
        candidatePath: entity.path,
        candidateName: fileName,
        videoStemLower: videoStemLower,
        videoEpisode: videoEp,
        videoSeriesNorm: videoSeriesNorm,
        allowEpisodeOnly:
            candidate.inSubfolder && singleSeriesDir && !videoIsExtra,
      );
      if (matchKind == _MatchKind.none) continue;
      if (!seenSubPaths.add(entity.path)) continue;

      final langMeta = classifySubtitleLanguage(
        fileName: fileName,
        videoStem: videoStem,
        extension: ext,
      );
      final folderTag = candidate.inSubfolder
          ? subtitleFolderTag(p.basename(p.dirname(entity.path)))
          : null;
      subtitles.add(
        DiscoveredSubtitleFile(
          filePath: entity.path,
          fileName: fileName,
          displayLabel: folderTag == null
              ? langMeta.label
              : langMeta.label.replaceFirst('外挂 · ', '外挂 · $folderTag · '),
          languageCode: langMeta.code,
          priority: langMeta.priority,
          exactStemMatch: matchKind == _MatchKind.exactStem,
        ),
      );
    }

    subtitles.sort((a, b) {
      if (a.exactStemMatch != b.exactStemMatch) {
        return a.exactStemMatch ? -1 : 1;
      }
      if (a.priority != b.priority) {
        return a.priority.compareTo(b.priority);
      }
      return a.fileName.compareTo(b.fileName);
    });

    final seenDanmakuPaths = <String>{};
    final matchedDanmaku = <({String path, bool exact})>[];

    for (final candidate in walk.files) {
      final entity = candidate.file;
      final ext = p.extension(entity.path).toLowerCase();
      if (!_danmakuExtensions.contains(ext)) continue;

      final fileName = p.basename(entity.path);
      final lowerName = fileName.toLowerCase();

      // 对 .json 文件做额外特征过滤，避免误把目录中的普通配置/元数据 JSON 当成弹幕
      if (ext == '.json' &&
          !lowerName.endsWith('.danmaku.json') &&
          !lowerName.endsWith('.danmu.json') &&
          !_looksLikeDanmakuJson(entity)) {
        continue;
      }

      final matchKind = _matchCandidateToVideo(
        candidatePath: entity.path,
        candidateName: fileName,
        videoStemLower: videoStemLower,
        videoEpisode: videoEp,
        videoSeriesNorm: videoSeriesNorm,
        allowEpisodeOnly:
            candidate.inSubfolder && singleSeriesDir && !videoIsExtra,
      );
      if (matchKind == _MatchKind.none) continue;
      if (!seenDanmakuPaths.add(entity.path)) continue;

      matchedDanmaku.add((
        path: entity.path,
        exact: matchKind == _MatchKind.exactStem,
      ));
    }

    matchedDanmaku.sort((a, b) {
      if (a.exact != b.exact) return a.exact ? -1 : 1;
      return a.path.compareTo(b.path);
    });

    return LocalSidecarBundle(
      subtitles: subtitles,
      danmakuFiles: matchedDanmaku.map((e) => e.path).toList(growable: false),
      fontsDirPath: fontsDirPath,
    );
  }

  /// 广度优先遍历视频目录：收集根目录文件，以及不含视频文件的子目录（最多 [_maxSubfolderDepth] 层）中的文件；
  /// 含视频的子目录（如 `SPs/`、其它番剧目录）整体跳过，隐藏目录与字体目录不参与字幕匹配。
  static ({
    List<({File file, bool inSubfolder})> files,
    List<String> rootVideoFiles,
    String? fontsDirPath,
  })
  _walkSidecarFiles(Directory root) {
    final files = <({File file, bool inSubfolder})>[];
    final rootVideoFiles = <String>[];
    String? fontsDirPath;
    var visited = 0;

    final queue = <(Directory, int)>[(root, 0)];
    var head = 0;
    while (head < queue.length) {
      final (current, depth) = queue[head++];
      List<FileSystemEntity> entries;
      try {
        entries = current.listSync(followLinks: false);
      } catch (_) {
        // 只读或受限目录枚举失败时安全降级
        continue;
      }

      final isRoot = depth == 0;
      if (!isRoot &&
          entries.any(
            (e) =>
                e is File &&
                AppConstants.supportedVideoExtensions.contains(
                  p.extension(e.path).toLowerCase(),
                ),
          )) {
        continue;
      }

      final childDirs = <Directory>[];
      for (final entity in entries) {
        if (entity is File) {
          if (isRoot &&
              AppConstants.supportedVideoExtensions.contains(
                p.extension(entity.path).toLowerCase(),
              )) {
            rootVideoFiles.add(entity.path);
          }
          files.add((file: entity, inSubfolder: !isRoot));
        } else if (entity is Directory) {
          final name = p.basename(entity.path);
          if (name.startsWith('.')) continue;
          if (_fontSubfolderNames.contains(name.toLowerCase())) {
            fontsDirPath ??= entity.path;
            continue;
          }
          childDirs.add(entity);
        }
      }

      if (depth >= _maxSubfolderDepth) continue;
      childDirs.sort((a, b) => a.path.compareTo(b.path));
      for (final child in childDirs) {
        if (visited >= _maxVisitedSubfolders) break;
        visited++;
        queue.add((child, depth + 1));
      }
    }

    return (
      files: files,
      rootVideoFiles: rootVideoFiles,
      fontsDirPath: fontsDirPath,
    );
  }

  /// 视频目录内的正片（排除特典 / 合并集）是否只属于同一部作品。
  static bool _isSingleSeriesDirectory(List<String> videoPaths) {
    final mainVideos = videoPaths
        .where((path) => !VideoGroup.isExtraOrRangeFileName(p.basename(path)))
        .map(
          (path) => ScannedVideoFile(
            filePath: path,
            fileName: p.basename(path),
            fileSize: 0,
            parsedEpisode: EpisodeParser.parse(p.basename(path)),
          ),
        );
    final groups = VideoGroup.split(mainVideos);
    return groups.map((g) => g.key.series).toSet().length <= 1;
  }

  /// 从字幕所在子目录名提取字幕组标签（如 `外挂字幕 华盟` → `华盟`），
  /// 纯通用目录名（如 `Subs`、`字幕`）返回 `null`。
  static String? subtitleFolderTag(String folderName) {
    final stripped = folderName
        .replaceFirst(
          RegExp(r'^(?:外挂字幕|外掛字幕|字幕|subtitles?|subs?)', caseSensitive: false),
          '',
        )
        .replaceAll(RegExp(r'^[\s._\-\[\]【】()（）]+|[\s._\-\[\]【】()（）]+$'), '')
        .trim();
    if (stripped.isEmpty) return null;
    return stripped.length > 16 ? '${stripped.substring(0, 16)}…' : stripped;
  }

  static bool _looksLikeDanmakuJson(File file) {
    try {
      final raf = file.openSync();
      try {
        final bytes = raf.readSync(512);
        final head = String.fromCharCodes(bytes);
        return head.contains('"comments"') || head.contains('"p"');
      } finally {
        raf.closeSync();
      }
    } catch (_) {
      return false;
    }
  }

  static _MatchKind _matchCandidateToVideo({
    required String candidatePath,
    required String candidateName,
    required String videoStemLower,
    required double? videoEpisode,
    required String videoSeriesNorm,
    required bool allowEpisodeOnly,
  }) {
    final candLower = candidateName.toLowerCase();

    // 1. 同主干前缀匹配：如 `video.ass`, `video.sc.ass`, `video.chs&jpn.ass`, `video.danmaku.xml`
    if (candLower.startsWith(videoStemLower) &&
        candLower.length > videoStemLower.length) {
      final sep = candLower[videoStemLower.length];
      if (sep == '.' || sep == '_' || sep == '-' || sep == ' ' || sep == '[') {
        return _MatchKind.exactStem;
      }
    }

    // 2. 字幕组模糊同集匹配（如不同字幕组压制的外挂字幕 `[Nekomoe] Jujutsu Kaisen [01][CHS].ass` 或 `Subs/01.sc.ass`）
    final candStemWithoutLang = _stripTrailingSubtitleTags(
      p.basenameWithoutExtension(candidateName),
    );
    // 补一个虚拟扩展名，防止 `[A.I.R.nesSub][Yojouhan][01]` 这类含点号的主干被二次截断扩展名
    final candProbeName = '$candStemWithoutLang.sub';
    final candEp = EpisodeParser.parse(candProbeName);

    if (videoEpisode != null && videoEpisode.isFinite) {
      if (candEp == null || (candEp - videoEpisode).abs() > 1e-6) {
        return _MatchKind.none;
      }
      // 单作品目录下的纯字幕子目录：集号一致即可（排除 EX / SP / NCOP 等特典字幕串到正片）
      if (allowEpisodeOnly) {
        return VideoGroup.isExtraOrRangeFileName(candProbeName) ||
                _extraTag(candStemWithoutLang) != null
            ? _MatchKind.none
            : _MatchKind.episodeFuzzy;
      }
      final candSeriesNorm = _normalizeSeriesKey(
        _extractSeriesKeywordFromNameOnly(candStemWithoutLang),
      );
      if (candSeriesNorm.isEmpty) return _MatchKind.none;
      if (videoSeriesNorm.isNotEmpty &&
          (candSeriesNorm == videoSeriesNorm ||
              (candSeriesNorm.length >= 3 &&
                  videoSeriesNorm.contains(candSeriesNorm)) ||
              (videoSeriesNorm.length >= 3 &&
                  candSeriesNorm.contains(videoSeriesNorm)))) {
        return _MatchKind.episodeFuzzy;
      }
      return _MatchKind.none;
    }

    // 3. 无集号单剧场版 / OVA / SP：要求双方均无集号、归一化作品名一致，且特典标记（如 SP01 / NCOP）一致
    if (candEp == null && videoSeriesNorm.length >= 3) {
      if (_extraTag(videoStemLower) != _extraTag(candStemWithoutLang)) {
        return _MatchKind.none;
      }
      final candSeriesNorm = _normalizeSeriesKey(
        _extractSeriesKeywordFromNameOnly(candStemWithoutLang),
      );
      if (candSeriesNorm == videoSeriesNorm) {
        return _MatchKind.episodeFuzzy;
      }
    }

    return _MatchKind.none;
  }

  static final RegExp _extraTagRegex = RegExp(
    r'(?:^|[\s._\-\[【(])((?:NC)?(?:OP|ED|PV|SP|OVA|OAD|CM|MENU|EX|TRAILER))[\s_]*(\d*)(?:$|[\s._\-\]】)])',
    caseSensitive: false,
  );

  /// 提取规范化的特典标记（如 `SP01` → `SP1`、`NCOP` → `NCOP`），无特典标记时返回 `null`。
  static String? _extraTag(String stem) {
    final match = _extraTagRegex.firstMatch(stem);
    if (match == null) return null;
    final digits = match.group(2) ?? '';
    final number = digits.isEmpty ? '' : '${int.tryParse(digits) ?? digits}';
    return '${match.group(1)!.toUpperCase()}$number';
  }

  static String _stripTrailingSubtitleTags(String stem) {
    return stem.replaceFirst(
      RegExp(
        r'(?:[._\-](?:sc|tc|chs|cht|jpn|jap|en|eng|zh(?:[\-_]?(?:cn|tw|hk|hans|hant))?|gb|big5|jpsc|jptc|chs&jpn|cht&jpn|danmaku|danmu))+$',
        caseSensitive: false,
      ),
      '',
    );
  }

  static String _extractSeriesKeyword(String filePath, double? parsedEp) {
    final groups = VideoGroup.split([
      ScannedVideoFile(
        filePath: filePath,
        fileName: p.basename(filePath),
        fileSize: 0,
        parsedEpisode: parsedEp,
      ),
    ]);
    return groups.isNotEmpty ? groups.first.keyword : '';
  }

  static String _extractSeriesKeywordFromNameOnly(String cleanStem) {
    final fakeName = '$cleanStem.mkv';
    final ep = EpisodeParser.parse(fakeName);
    final groups = VideoGroup.split([
      ScannedVideoFile(
        filePath: fakeName,
        fileName: fakeName,
        fileSize: 0,
        parsedEpisode: ep,
      ),
    ]);
    if (groups.isEmpty) return '';
    final kw = groups.first.keyword.trim();
    return kw == '.' ? '' : kw;
  }

  static String _normalizeSeriesKey(String raw) {
    return raw.toLowerCase().replaceAll(
      RegExp(r'[\s._\-:：·･~～!！?？()（）\[\]【】]+'),
      '',
    );
  }

  /// 识别字幕语言标签并打分（简中优先自动挂载）。
  static ({String label, String code, int priority}) classifySubtitleLanguage({
    required String fileName,
    String? videoStem,
    required String extension,
  }) {
    var suffix = p.basenameWithoutExtension(fileName);
    if (videoStem != null &&
        suffix.toLowerCase().startsWith(videoStem.toLowerCase())) {
      suffix = suffix.substring(videoStem.length);
    }
    final probe = '$suffix $fileName'.toLowerCase();
    final extUpper = extension.replaceFirst('.', '').toUpperCase();
    final isAss = extension == '.ass' || extension == '.ssa';

    final isSimplified = RegExp(
      r'(?:^|[._\-\[\]【】()&\s])(?:sc|chs|jpsc|scjp|zh[\-_]?cn|zh[\-_]?hans|gb|简体|简中|简日|中字|简繁)(?:$|[._\-\[\]【】()&\s])',
    ).hasMatch(probe);
    if (isSimplified) {
      return (
        label: '外挂 · 简中 ($extUpper)',
        code: 'zh-Hans',
        priority: isAss ? 0 : 1,
      );
    }

    final isTraditional = RegExp(
      r'(?:^|[._\-\[\]【】()&\s])(?:tc|cht|jptc|tcjp|zh[\-_]?tw|zh[\-_]?hk|zh[\-_]?hant|big5|繁体|繁中|繁日|正體)(?:$|[._\-\[\]【】()&\s])',
    ).hasMatch(probe);
    if (isTraditional) {
      return (
        label: '外挂 · 繁中 ($extUpper)',
        code: 'zh-Hant',
        priority: isAss ? 2 : 3,
      );
    }

    final isGenericZh = RegExp(
      r'(?:^|[._\-\[\]【】()&\s])(?:zh|chi|zho|中文)(?:$|[._\-\[\]【】()&\s])',
    ).hasMatch(probe);
    if (isGenericZh) {
      return (
        label: '外挂 · 中文 ($extUpper)',
        code: 'zh',
        priority: isAss ? 1 : 2,
      );
    }

    final isJapanese = RegExp(
      r'(?:^|[._\-\[\]【】()&\s])(?:jp|jpn|ja|jap|日文|日语)(?:$|[._\-\[\]【】()&\s])',
    ).hasMatch(probe);
    if (isJapanese) {
      return (
        label: '外挂 · 日语 ($extUpper)',
        code: 'ja',
        priority: isAss ? 4 : 5,
      );
    }

    final cleanTail = suffix.replaceFirst(RegExp(r'^[._\-\s]+'), '').trim();
    final shortName = cleanTail.isEmpty
        ? extUpper
        : (cleanTail.length <= 24 ? cleanTail : p.basename(fileName));
    return (label: '外挂 · $shortName', code: 'und', priority: isAss ? 3 : 4);
  }
}

enum _MatchKind { none, exactStem, episodeFuzzy }
