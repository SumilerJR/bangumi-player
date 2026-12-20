/// Bangumi 吐槽箱、单集讨论（含楼中楼）、长评日志、讨论版模型与安全 BBCode 解析器。
library;

class BangumiCommentUser {
  const BangumiCommentUser({
    required this.id,
    required this.username,
    required this.nickname,
    this.avatarUrl,
    this.sign = '',
  });

  final int id;
  final String username;
  final String nickname;
  final String? avatarUrl;
  final String sign;

  String get displayName =>
      nickname.trim().isNotEmpty ? nickname.trim() : username;

  factory BangumiCommentUser.fromJson(Map<String, dynamic> json) {
    final avatar = json['avatar'];
    String? rawUrl;
    if (avatar is Map) {
      rawUrl = (avatar['medium'] as String?) ??
          (avatar['small'] as String?) ??
          (avatar['large'] as String?);
    }
    return BangumiCommentUser(
      id: (json['id'] as num?)?.toInt() ?? 0,
      username: (json['username'] as String?)?.trim() ?? '',
      nickname: (json['nickname'] as String?)?.trim() ?? '',
      avatarUrl: _normalizeHttpsUrl(rawUrl),
      sign: (json['sign'] as String?)?.trim() ?? '',
    );
  }
}

class BangumiPagedList<T> {
  const BangumiPagedList({
    required this.items,
    required this.total,
    required this.nextOffset,
    required this.hasMore,
    this.isLoadingMore = false,
  });

  final List<T> items;
  final int total;
  final int nextOffset;
  final bool hasMore;
  final bool isLoadingMore;

  BangumiPagedList<T> copyWith({
    List<T>? items,
    int? total,
    int? nextOffset,
    bool? hasMore,
    bool? isLoadingMore,
  }) {
    return BangumiPagedList<T>(
      items: items ?? this.items,
      total: total ?? this.total,
      nextOffset: nextOffset ?? this.nextOffset,
      hasMore: hasMore ?? this.hasMore,
      isLoadingMore: isLoadingMore ?? this.isLoadingMore,
    );
  }
}

/// 番剧吐槽箱单条短评（`GET https://next.bgm.tv/p1/subjects/{id}/comments`）。
class BangumiSubjectComment {
  const BangumiSubjectComment({
    required this.id,
    required this.user,
    required this.collectionType,
    required this.rate,
    required this.comment,
    required this.updatedAt,
  });

  final int id;
  final BangumiCommentUser user;

  /// `1`=想看, `2`=看过, `3`=在看, `4`=搁置, `5`=抛弃。
  final int collectionType;

  /// `1..10` 为用户打分，`0` 为未评分。
  final int rate;
  final String comment;

  /// Unix 秒级时间戳。
  final int updatedAt;

  factory BangumiSubjectComment.fromJson(Map<String, dynamic> json) {
    final userMap = json['user'];
    return BangumiSubjectComment(
      id: (json['id'] as num?)?.toInt() ?? 0,
      user: userMap is Map<String, dynamic>
          ? BangumiCommentUser.fromJson(userMap)
          : const BangumiCommentUser(id: 0, username: '', nickname: 'Bangumi 用户'),
      collectionType: (json['type'] as num?)?.toInt() ?? 0,
      rate: (json['rate'] as num?)?.toInt() ?? 0,
      comment: (json['comment'] as String?)?.trim() ?? '',
      updatedAt: (json['updatedAt'] as num?)?.toInt() ?? 0,
    );
  }
}

/// 番剧长评日志（`GET https://next.bgm.tv/p1/subjects/{id}/reviews`）。
class BangumiSubjectReview {
  const BangumiSubjectReview({
    required this.id,
    required this.blogId,
    required this.title,
    required this.summary,
    required this.replyCount,
    required this.createdAt,
    required this.updatedAt,
    required this.user,
    this.iconUrl,
  });

  final int id;
  final int blogId;
  final String title;
  final String summary;
  final int replyCount;
  final int createdAt;
  final int updatedAt;
  final BangumiCommentUser user;
  final String? iconUrl;

  String get webUrl => 'https://bgm.tv/blog/$blogId';

  factory BangumiSubjectReview.fromJson(Map<String, dynamic> json) {
    final userMap = json['user'];
    final entry = json['entry'];
    final entryMap =
        entry is Map<String, dynamic> ? entry : const <String, dynamic>{};
    return BangumiSubjectReview(
      id: (json['id'] as num?)?.toInt() ?? 0,
      blogId: (entryMap['id'] as num?)?.toInt() ?? 0,
      title: (entryMap['title'] as String?)?.trim() ?? '',
      summary: (entryMap['summary'] as String?)?.trim() ?? '',
      replyCount: (entryMap['replies'] as num?)?.toInt() ?? 0,
      createdAt: (entryMap['createdAt'] as num?)?.toInt() ?? 0,
      updatedAt: (entryMap['updatedAt'] as num?)?.toInt() ?? 0,
      iconUrl: _normalizeHttpsUrl(entryMap['icon'] as String?),
      user: userMap is Map<String, dynamic>
          ? BangumiCommentUser.fromJson(userMap)
          : const BangumiCommentUser(id: 0, username: '', nickname: 'Bangumi 用户'),
    );
  }
}

/// 番剧讨论版主题帖（`GET https://next.bgm.tv/p1/subjects/{id}/topics`）。
class BangumiSubjectTopic {
  const BangumiSubjectTopic({
    required this.id,
    required this.title,
    required this.replyCount,
    required this.createdAt,
    required this.updatedAt,
    required this.creator,
  });

  final int id;
  final String title;
  final int replyCount;
  final int createdAt;
  final int updatedAt;
  final BangumiCommentUser creator;

  String get webUrl => 'https://bgm.tv/subject/topic/$id';

  factory BangumiSubjectTopic.fromJson(Map<String, dynamic> json) {
    final creatorMap = json['creator'];
    return BangumiSubjectTopic(
      id: (json['id'] as num?)?.toInt() ?? 0,
      title: (json['title'] as String?)?.trim() ?? '',
      replyCount: (json['replyCount'] as num?)?.toInt() ?? 0,
      createdAt: (json['createdAt'] as num?)?.toInt() ?? 0,
      updatedAt: (json['updatedAt'] as num?)?.toInt() ?? 0,
      creator: creatorMap is Map<String, dynamic>
          ? BangumiCommentUser.fromJson(creatorMap)
          : const BangumiCommentUser(id: 0, username: '', nickname: 'Bangumi 用户'),
    );
  }
}

/// 单集讨论楼中楼子回复。
class BangumiEpisodeReply {
  const BangumiEpisodeReply({
    required this.id,
    required this.createdAt,
    required this.content,
    required this.state,
    required this.user,
  });

  final int id;
  final int createdAt;
  final String content;
  final int state;
  final BangumiCommentUser user;

  bool get isNormal => state == 0;

  factory BangumiEpisodeReply.fromJson(Map<String, dynamic> json) {
    final userMap = json['user'];
    return BangumiEpisodeReply(
      id: (json['id'] as num?)?.toInt() ?? 0,
      createdAt: (json['createdAt'] as num?)?.toInt() ?? 0,
      content: (json['content'] as String?)?.trim() ?? '',
      state: (json['state'] as num?)?.toInt() ?? 0,
      user: userMap is Map<String, dynamic>
          ? BangumiCommentUser.fromJson(userMap)
          : const BangumiCommentUser(id: 0, username: '', nickname: 'Bangumi 用户'),
    );
  }
}

/// 单集讨论主楼层（`GET https://next.bgm.tv/p1/episodes/{episodeId}/comments`）。
class BangumiEpisodeComment {
  const BangumiEpisodeComment({
    required this.id,
    required this.floorIndex,
    required this.createdAt,
    required this.content,
    required this.state,
    required this.user,
    required this.replies,
  });

  final int id;

  /// 从 `1` 开始的楼层号（`#1`, `#2`, ...）。
  final int floorIndex;
  final int createdAt;
  final String content;
  final int state;
  final BangumiCommentUser user;
  final List<BangumiEpisodeReply> replies;

  String get floorLabel => '#$floorIndex';
  bool get isNormal => state == 0;

  factory BangumiEpisodeComment.fromJson(
    Map<String, dynamic> json, {
    required int floorIndex,
  }) {
    final userMap = json['user'];
    final rawReplies = json['replies'];
    final replies = rawReplies is List
        ? rawReplies
            .whereType<Map<String, dynamic>>()
            .map(BangumiEpisodeReply.fromJson)
            .where((r) => r.id > 0 && (r.content.isNotEmpty || !r.isNormal))
            .toList(growable: false)
        : const <BangumiEpisodeReply>[];

    return BangumiEpisodeComment(
      id: (json['id'] as num?)?.toInt() ?? 0,
      floorIndex: floorIndex,
      createdAt: (json['createdAt'] as num?)?.toInt() ?? 0,
      content: (json['content'] as String?)?.trim() ?? '',
      state: (json['state'] as num?)?.toInt() ?? 0,
      user: userMap is Map<String, dynamic>
          ? BangumiCommentUser.fromJson(userMap)
          : const BangumiCommentUser(id: 0, username: '', nickname: 'Bangumi 用户'),
      replies: replies,
    );
  }
}

/// 播放页当前视频解析出的 Bangumi 单集讨论目标信息。
class ResolvedEpisodeDiscussion {
  const ResolvedEpisodeDiscussion({
    required this.episodeId,
    required this.comments,
    this.subjectId,
    this.subjectTitle,
    this.episodeSort,
    this.episodeTitle,
  });

  final int episodeId;
  final int? subjectId;
  final String? subjectTitle;
  final double? episodeSort;
  final String? episodeTitle;
  final List<BangumiEpisodeComment> comments;

  String get webUrl => 'https://bgm.tv/ep/$episodeId';

  String get headerSummary {
    final parts = <String>[];
    if (subjectTitle != null && subjectTitle!.trim().isNotEmpty) {
      parts.add(subjectTitle!.trim());
    }
    if (episodeSort != null && episodeSort!.isFinite && episodeSort! > 0) {
      final epStr = episodeSort!.truncateToDouble() == episodeSort
          ? episodeSort!.toInt().toString().padLeft(2, '0')
          : episodeSort.toString();
      parts.add('EP $epStr');
    }
    if (episodeTitle != null && episodeTitle!.trim().isNotEmpty) {
      parts.add(episodeTitle!.trim());
    }
    return parts.isEmpty ? '本集讨论' : parts.join(' · ');
  }
}

// ======================= Bangumi BBCode AST & 解析器 =======================

enum BangumiBbStyleKind { bold, italic, strike, underline }

sealed class BangumiBbNode {
  const BangumiBbNode();
}

final class BangumiBbText extends BangumiBbNode {
  const BangumiBbText(this.text);
  final String text;
}

final class BangumiBbEmoji extends BangumiBbNode {
  const BangumiBbEmoji({required this.code, required this.imageUrl});
  final int code;
  final String imageUrl;
}

final class BangumiBbMask extends BangumiBbNode {
  const BangumiBbMask(this.children);
  final List<BangumiBbNode> children;
}

final class BangumiBbQuote extends BangumiBbNode {
  const BangumiBbQuote(this.children);
  final List<BangumiBbNode> children;
}

final class BangumiBbStyle extends BangumiBbNode {
  const BangumiBbStyle(this.kind, this.children);
  final BangumiBbStyleKind kind;
  final List<BangumiBbNode> children;
}

final class BangumiBbLink extends BangumiBbNode {
  const BangumiBbLink({required this.url, required this.children});
  final String url;
  final List<BangumiBbNode> children;
}

final class BangumiBbImage extends BangumiBbNode {
  const BangumiBbImage(this.url);
  final String url;
}

/// 轻量安全的 Bangumi BBCode 解析器（带递归深度上限，支持 `[mask]` 黑幕、`(bgm38)` 表情、`[quote]` 引用与超链接）。
abstract final class BangumiBbcodeParser {
  static const int _maxDepth = 8;

  static final RegExp _tagOpenPattern = RegExp(
    r'\[(quote|mask|b|i|s|u|img|url|color|size|align|code)(?:=([^\]]*))?\]',
    caseSensitive: false,
  );

  static final RegExp _emojiPattern = RegExp(
    r'(?:\(bgm(\d{1,3})\)|\[bgm(\d{1,3})\])',
    caseSensitive: false,
  );

  /// 将 `(bgm01)` ~ `(bgm125)` 映射为 Bangumi 官方表情图片地址。
  static String? emojiUrlForCode(int code) {
    if (code >= 1 && code <= 23) {
      final padded = code.toString().padLeft(2, '0');
      return 'https://bgm.tv/img/smiles/bgm/$padded.png';
    }
    if (code >= 24 && code <= 125) {
      final tvIndex = (code - 23).toString().padLeft(2, '0');
      return 'https://bgm.tv/img/smiles/tv/$tvIndex.gif';
    }
    return null;
  }

  static List<BangumiBbNode> parse(String raw) {
    if (raw.isEmpty) return const [];
    final normalized = raw.replaceAll('\r\n', '\n').trim();
    if (normalized.isEmpty) return const [];
    return _parseSegment(normalized, 0);
  }

  static List<BangumiBbNode> _parseSegment(String input, int depth) {
    if (input.isEmpty) return const [];
    if (depth >= _maxDepth) {
      return _parseTextAndEmojis(input);
    }

    final nodes = <BangumiBbNode>[];
    var cursor = 0;

    while (cursor < input.length) {
      final match = _tagOpenPattern.firstMatch(input.substring(cursor));
      if (match == null) {
        nodes.addAll(_parseTextAndEmojis(input.substring(cursor)));
        break;
      }

      final tagStart = cursor + match.start;
      final tagEnd = cursor + match.end;
      if (tagStart > cursor) {
        nodes.addAll(_parseTextAndEmojis(input.substring(cursor, tagStart)));
      }

      final tagName = match.group(1)!.toLowerCase();
      final tagArg = match.group(2)?.trim();
      final closeIndex = _findMatchingCloseTag(input, tagName, tagEnd);

      if (closeIndex < 0) {
        // 未闭合标签按普通文本处理，避免吞掉后续评论内容
        nodes.addAll(
          _parseTextAndEmojis(input.substring(tagStart, tagEnd)),
        );
        cursor = tagEnd;
        continue;
      }

      final innerText = input.substring(tagEnd, closeIndex);
      final afterClose = closeIndex + tagName.length + 3; // `[/tag]`

      switch (tagName) {
        case 'mask':
          nodes.add(BangumiBbMask(_parseSegment(innerText, depth + 1)));
        case 'quote':
          final trimmedQuote = innerText.trim();
          if (trimmedQuote.isNotEmpty) {
            nodes.add(BangumiBbQuote(_parseSegment(trimmedQuote, depth + 1)));
          }
        case 'b':
          nodes.add(
            BangumiBbStyle(
              BangumiBbStyleKind.bold,
              _parseSegment(innerText, depth + 1),
            ),
          );
        case 'i':
          nodes.add(
            BangumiBbStyle(
              BangumiBbStyleKind.italic,
              _parseSegment(innerText, depth + 1),
            ),
          );
        case 's':
          nodes.add(
            BangumiBbStyle(
              BangumiBbStyleKind.strike,
              _parseSegment(innerText, depth + 1),
            ),
          );
        case 'u':
          nodes.add(
            BangumiBbStyle(
              BangumiBbStyleKind.underline,
              _parseSegment(innerText, depth + 1),
            ),
          );
        case 'img':
          final safeImg = _normalizeHttpsUrl(innerText);
          if (safeImg != null) {
            nodes.add(BangumiBbImage(safeImg));
          }
        case 'url':
          final targetRaw =
              (tagArg != null && tagArg.isNotEmpty) ? tagArg : innerText.trim();
          final safeLink = _normalizeHttpOrHttpsUrl(targetRaw);
          final labelNodes = innerText.trim().isNotEmpty
              ? _parseSegment(innerText.trim(), depth + 1)
              : <BangumiBbNode>[BangumiBbText(targetRaw)];
          if (safeLink != null) {
            nodes.add(BangumiBbLink(url: safeLink, children: labelNodes));
          } else {
            nodes.addAll(labelNodes);
          }
        case 'color' || 'size' || 'align':
          // 剥离视觉干扰色号与字号标签，保留内部文字与表情
          nodes.addAll(_parseSegment(innerText, depth + 1));
        case 'code':
          nodes.add(BangumiBbText(innerText));
      }

      cursor = afterClose;
    }

    return nodes;
  }

  /// 支持同标签嵌套（如多层 `[quote]` 引用）的闭合位置扫描。
  static int _findMatchingCloseTag(
    String input,
    String tagName,
    int searchFrom,
  ) {
    final openNeedle = '[$tagName';
    final closeNeedle = '[/$tagName]';
    final lower = input.toLowerCase();
    var depth = 1;
    var pos = searchFrom;

    while (pos < lower.length) {
      final nextClose = lower.indexOf(closeNeedle, pos);
      if (nextClose < 0) return -1;

      final nextOpen = lower.indexOf(openNeedle, pos);
      if (nextOpen >= 0 && nextOpen < nextClose) {
        final afterName = nextOpen + openNeedle.length;
        if (afterName < lower.length &&
            (lower[afterName] == ']' || lower[afterName] == '=')) {
          final openEnd = lower.indexOf(']', afterName);
          if (openEnd >= 0 && openEnd < nextClose) {
            depth++;
            pos = openEnd + 1;
            continue;
          }
        }
      }

      depth--;
      if (depth == 0) {
        return nextClose;
      }
      pos = nextClose + closeNeedle.length;
    }
    return -1;
  }

  static List<BangumiBbNode> _parseTextAndEmojis(String text) {
    if (text.isEmpty) return const [];
    final result = <BangumiBbNode>[];
    var cursor = 0;

    for (final m in _emojiPattern.allMatches(text)) {
      if (m.start > cursor) {
        result.add(BangumiBbText(text.substring(cursor, m.start)));
      }
      final rawDigits = m.group(1) ?? m.group(2) ?? '';
      final code = int.tryParse(rawDigits);
      final emojiUrl = code == null ? null : emojiUrlForCode(code);
      if (code != null && emojiUrl != null) {
        result.add(BangumiBbEmoji(code: code, imageUrl: emojiUrl));
      } else {
        result.add(BangumiBbText(m.group(0)!));
      }
      cursor = m.end;
    }

    if (cursor < text.length) {
      result.add(BangumiBbText(text.substring(cursor)));
    }
    return result;
  }
}

String? _normalizeHttpsUrl(String? raw) {
  if (raw == null) return null;
  var trimmed = raw.trim();
  if (trimmed.isEmpty) return null;
  if (trimmed.startsWith('//')) {
    trimmed = 'https:$trimmed';
  } else if (trimmed.startsWith('http://')) {
    trimmed = 'https://${trimmed.substring(7)}';
  }
  final uri = Uri.tryParse(trimmed);
  if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) return null;
  return uri.toString();
}

String? _normalizeHttpOrHttpsUrl(String? raw) {
  if (raw == null) return null;
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return null;
  final uri = Uri.tryParse(trimmed);
  if (uri == null ||
      uri.host.isEmpty ||
      (uri.scheme != 'https' && uri.scheme != 'http')) {
    return null;
  }
  return uri.toString();
}

/// 将 Unix 秒时间戳格式化为简洁易读的日期字符串（如 `2026-10-12 21:30`）。
String formatBangumiUnixSeconds(int unixSeconds) {
  if (unixSeconds <= 0) return '';
  final dt = DateTime.fromMillisecondsSinceEpoch(
    unixSeconds * 1000,
    isUtc: true,
  ).toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${dt.year}-${two(dt.month)}-${two(dt.day)} ${two(dt.hour)}:${two(dt.minute)}';
}
