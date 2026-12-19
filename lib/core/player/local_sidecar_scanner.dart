import 'dart:io';

import 'package:path/path.dart' as p;

import '../../features/library/data/library_scanner.dart';
import '../../features/library/domain/episode_match.dart';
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

/// 本地视频旁置资源扫描器（参考 mpv/IINA/Nipaplay 字幕组目录惯例）：
/// 自动发现同目录及常见字幕/弹幕/字体子目录中的外挂 `.ass/.ssa/.srt/.vtt/.sup` 字幕与 `.xml/.json` 弹幕。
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

  static const Set<String> _subtitleSubfolderNames = {
    'sub',
    'subs',
    'subtitle',
    'subtitles',
    'ass',
    'srt',
    '字幕',
    '外挂字幕',
  };

  static const Set<String> _danmakuSubfolderNames = {
    'danmaku',
    'danmu',
    '弹幕',
  };

  static const Set<String> _fontSubfolderNames = {
    'fonts',
    'font',
    '字体',
  };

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

    String? fontsDirPath;
    final subSearchDirs = <(Directory dir, bool isDedicatedSubfolder)>[(
      dir,
      false,
    )];
    final danmakuSearchDirs = <(Directory dir, bool isDedicatedSubfolder)>[(
      dir,
      false,
    )];

    try {
      for (final entity in dir.listSync(followLinks: false)) {
        if (entity is! Directory) continue;
        final folderLower = p.basename(entity.path).toLowerCase();
        if (fontsDirPath == null && _fontSubfolderNames.contains(folderLower)) {
          fontsDirPath = entity.path;
        }
        if (_subtitleSubfolderNames.contains(folderLower)) {
          subSearchDirs.add((entity, true));
          // 部分字幕组把本地弹幕也放在 Subs 子目录下
          danmakuSearchDirs.add((entity, true));
        }
        if (_danmakuSubfolderNames.contains(folderLower)) {
          danmakuSearchDirs.add((entity, true));
        }
      }
    } catch (_) {
      // 只读或受限目录枚举失败时安全降级
    }

    final seenSubPaths = <String>{};
    final subtitles = <DiscoveredSubtitleFile>[];

    for (final (scanDir, inSubfolder) in subSearchDirs) {
      List<FileSystemEntity> entries;
      try {
        entries = scanDir.listSync(followLinks: false);
      } catch (_) {
        continue;
      }

      for (final entity in entries) {
        if (entity is! File) continue;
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
          inDedicatedSubfolder: inSubfolder,
        );
        if (matchKind == _MatchKind.none) continue;
        if (!seenSubPaths.add(entity.path)) continue;

        final langMeta = classifySubtitleLanguage(
          fileName: fileName,
          videoStem: videoStem,
          extension: ext,
        );
        subtitles.add(
          DiscoveredSubtitleFile(
            filePath: entity.path,
            fileName: fileName,
            displayLabel: langMeta.label,
            languageCode: langMeta.code,
            priority: langMeta.priority,
            exactStemMatch: matchKind == _MatchKind.exactStem,
          ),
        );
      }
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

    for (final (scanDir, inSubfolder) in danmakuSearchDirs) {
      List<FileSystemEntity> entries;
      try {
        entries = scanDir.listSync(followLinks: false);
      } catch (_) {
        continue;
      }

      for (final entity in entries) {
        if (entity is! File) continue;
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
          inDedicatedSubfolder: inSubfolder,
        );
        if (matchKind == _MatchKind.none) continue;
        if (!seenDanmakuPaths.add(entity.path)) continue;

        matchedDanmaku.add((
          path: entity.path,
          exact: matchKind == _MatchKind.exactStem,
        ));
      }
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
    required bool inDedicatedSubfolder,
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
    final candEp = EpisodeParser.parse(candStemWithoutLang);

    if (videoEpisode != null && videoEpisode.isFinite) {
      if (candEp == null || (candEp - videoEpisode).abs() > 1e-6) {
        return _MatchKind.none;
      }
      final candSeriesNorm = _normalizeSeriesKey(
        _extractSeriesKeywordFromNameOnly(candStemWithoutLang),
      );
      // 若候选文件只包含纯集号（如 `Subs/01.sc.ass`），仅在位于该番剧专属目录/子目录时放行
      if (candSeriesNorm.isEmpty) {
        return inDedicatedSubfolder ? _MatchKind.episodeFuzzy : _MatchKind.none;
      }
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

    // 3. 无集号单剧场版 / OVA：要求双方均无集号且归一化作品名一致
    if (candEp == null && videoSeriesNorm.length >= 3) {
      final candSeriesNorm = _normalizeSeriesKey(
        _extractSeriesKeywordFromNameOnly(candStemWithoutLang),
      );
      if (candSeriesNorm == videoSeriesNorm) {
        return _MatchKind.episodeFuzzy;
      }
    }

    return _MatchKind.none;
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
    return raw
        .toLowerCase()
        .replaceAll(RegExp(r'[\s._\-:：·･~～!！?？()（）\[\]【】]+'), '');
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
    final shortName = cleanTail.isNotEmpty && cleanTail.length <= 24
        ? cleanTail
        : p.basename(fileName);
    return (
      label: '外挂 · $shortName',
      code: 'und',
      priority: isAss ? 3 : 4,
    );
  }
}

enum _MatchKind { none, exactStem, episodeFuzzy }
