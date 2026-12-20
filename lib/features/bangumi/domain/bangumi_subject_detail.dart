import 'bangumi_models.dart';

/// Bangumi 章节收藏状态枚举（对应官方 OpenAPI `EpisodeCollectionType`）：
/// `0` = 未看（撤销）, `1` = 想看, `2` = 看过, `3` = 抛弃。
abstract final class BangumiEpisodeStatus {
  static const int none = 0;
  static const int wish = 1;
  static const int watched = 2;
  static const int dropped = 3;

  static String labelOf(int status) {
    return switch (status) {
      wish => '想看',
      watched => '看过',
      dropped => '抛弃',
      _ => '未看',
    };
  }
}

String? sanitizeBangumiImageUrl(
  Object? images, {
  List<String> order = BangumiCoverUrl.mediumSizeOrder,
  bool normalizeCoverToMedium = true,
}) {
  return BangumiCoverUrl.fromImages(
    images,
    order: order,
    normalizeCoverToMedium: normalizeCoverToMedium,
  );
}

class BangumiRatingInfo {
  const BangumiRatingInfo({
    required this.score,
    required this.total,
    this.rank,
    this.counts = const {},
  });

  final double score;
  final int total;
  final int? rank;
  final Map<int, int> counts;

  factory BangumiRatingInfo.fromJson(Object? raw) {
    if (raw is! Map) {
      return const BangumiRatingInfo(score: 0, total: 0);
    }
    final score = (raw['score'] as num?)?.toDouble() ?? 0.0;
    final total = (raw['total'] as num?)?.toInt() ?? 0;
    final rankRaw = (raw['rank'] as num?)?.toInt();
    final counts = <int, int>{};
    final countMap = raw['count'];
    if (countMap is Map) {
      for (var i = 1; i <= 10; i++) {
        final v = countMap['$i'] ?? countMap[i];
        counts[i] = (v is num && v > 0) ? v.toInt() : 0;
      }
    }
    return BangumiRatingInfo(
      score: score,
      total: total,
      rank: (rankRaw != null && rankRaw > 0) ? rankRaw : null,
      counts: Map.unmodifiable(counts),
    );
  }
}

class BangumiCollectionStats {
  const BangumiCollectionStats({
    this.wish = 0,
    this.doing = 0,
    this.collect = 0,
    this.onHold = 0,
    this.dropped = 0,
  });

  final int wish;
  final int doing;
  final int collect;
  final int onHold;
  final int dropped;

  int get totalCount => wish + doing + collect + onHold + dropped;

  factory BangumiCollectionStats.fromJson(Object? raw) {
    if (raw is! Map) return const BangumiCollectionStats();
    int readInt(String k) => ((raw[k] as num?)?.toInt() ?? 0).clamp(0, 1 << 30);
    return BangumiCollectionStats(
      wish: readInt('wish'),
      doing: readInt('doing'),
      collect: readInt('collect'),
      onHold: readInt('on_hold'),
      dropped: readInt('dropped'),
    );
  }
}

class BangumiTagItem {
  const BangumiTagItem({required this.name, required this.count});

  final String name;
  final int count;
}

class BangumiInfoboxEntry {
  const BangumiInfoboxEntry({required this.key, required this.value});

  final String key;
  final String value;
}

class BangumiCharacterItem {
  const BangumiCharacterItem({
    required this.id,
    required this.name,
    required this.relation,
    this.avatarUrl,
    this.cvNames = const [],
  });

  final int id;
  final String name;
  final String relation;
  final String? avatarUrl;
  final List<String> cvNames;

  factory BangumiCharacterItem.fromJson(Map<String, dynamic> json) {
    final actorsRaw = json['actors'];
    final cvs = <String>[];
    if (actorsRaw is List) {
      for (final a in actorsRaw.whereType<Map>()) {
        final n = (a['name'] as String?)?.trim() ?? '';
        if (n.isNotEmpty) cvs.add(n);
      }
    }
    return BangumiCharacterItem(
      id: (json['id'] as num?)?.toInt() ?? 0,
      name: ((json['name'] as String?) ?? '').trim(),
      relation: ((json['relation'] as String?) ?? '').trim(),
      avatarUrl: sanitizeBangumiImageUrl(
        json['images'],
        order: const ['medium', 'grid', 'small', 'large'],
        normalizeCoverToMedium: false,
      ),
      cvNames: List.unmodifiable(cvs),
    );
  }
}

class BangumiRelatedSubject {
  const BangumiRelatedSubject({
    required this.id,
    required this.type,
    required this.relation,
    required this.name,
    this.nameCn,
    this.coverUrl,
  });

  final int id;
  final int type;
  final String relation;
  final String name;
  final String? nameCn;
  final String? coverUrl;

  String get displayTitle =>
      (nameCn != null && nameCn!.trim().isNotEmpty) ? nameCn!.trim() : name;

  bool get isAnime => type == 2;

  String get typeLabel => switch (type) {
        1 => '书籍',
        2 => '动画',
        3 => '音乐',
        4 => '游戏',
        6 => '三次元',
        _ => '条目',
      };

  factory BangumiRelatedSubject.fromJson(Map<String, dynamic> json) {
    return BangumiRelatedSubject(
      id: (json['id'] as num?)?.toInt() ?? 0,
      type: (json['type'] as num?)?.toInt() ?? 0,
      relation: ((json['relation'] as String?) ?? '').trim(),
      name: ((json['name'] as String?) ?? '').trim(),
      nameCn: (json['name_cn'] as String?)?.trim(),
      coverUrl: sanitizeBangumiImageUrl(json['images']),
    );
  }
}

class BangumiDetailedEpisode {
  const BangumiDetailedEpisode({
    required this.id,
    required this.subjectId,
    required this.type,
    required this.sort,
    this.ep,
    required this.name,
    this.nameCn,
    this.airdate = '',
    this.duration = '',
    this.desc = '',
    this.commentCount = 0,
    this.userStatus = BangumiEpisodeStatus.none,
  });

  final int id;
  final int subjectId;

  /// `0` = 本篇, `1` = SP, `2` = OP, `3` = ED
  final int type;
  final double sort;
  final double? ep;
  final String name;
  final String? nameCn;
  final String airdate;
  final String duration;
  final String desc;
  final int commentCount;
  final int userStatus;

  String get formattedSort {
    if (sort == sort.truncateToDouble()) {
      return sort.toInt().toString().padLeft(2, '0');
    }
    return sort.toString();
  }

  String get displayTitle {
    final cn = nameCn?.trim() ?? '';
    if (cn.isNotEmpty) return cn;
    final raw = name.trim();
    return raw.isNotEmpty ? raw : '第 $formattedSort 话';
  }

  String get typeSectionLabel => switch (type) {
        0 => '本篇',
        1 => '特别篇 (SP)',
        2 => '片头曲 (OP)',
        3 => '片尾曲 (ED)',
        _ => '其它章节',
      };

  BangumiDetailedEpisode copyWith({int? userStatus}) {
    return BangumiDetailedEpisode(
      id: id,
      subjectId: subjectId,
      type: type,
      sort: sort,
      ep: ep,
      name: name,
      nameCn: nameCn,
      airdate: airdate,
      duration: duration,
      desc: desc,
      commentCount: commentCount,
      userStatus: userStatus ?? this.userStatus,
    );
  }

  factory BangumiDetailedEpisode.fromEpisodeJson(
    Map<String, dynamic> json, {
    int? fallbackSubjectId,
    int userStatus = BangumiEpisodeStatus.none,
  }) {
    return BangumiDetailedEpisode(
      id: (json['id'] as num?)?.toInt() ?? 0,
      subjectId:
          (json['subject_id'] as num?)?.toInt() ?? (fallbackSubjectId ?? 0),
      type: (json['type'] as num?)?.toInt() ?? 0,
      sort: (json['sort'] as num?)?.toDouble() ?? 0.0,
      ep: (json['ep'] as num?)?.toDouble(),
      name: ((json['name'] as String?) ?? '').trim(),
      nameCn: (json['name_cn'] as String?)?.trim(),
      airdate: ((json['airdate'] as String?) ?? '').trim(),
      duration: ((json['duration'] as String?) ?? '').trim(),
      desc: ((json['desc'] as String?) ?? '').trim(),
      commentCount: ((json['comment'] as num?)?.toInt() ?? 0).clamp(0, 1 << 30),
      userStatus: userStatus,
    );
  }
}

class BangumiUserSubjectStatus {
  const BangumiUserSubjectStatus({
    required this.collectionType,
    this.rate = 0,
    this.epStatus = 0,
    this.comment = '',
  });

  final int collectionType;
  final int rate;
  final int epStatus;
  final String comment;

  String get collectionLabel => BangumiCollectionType.labelOf(collectionType);

  BangumiUserSubjectStatus copyWith({
    int? collectionType,
    int? rate,
    int? epStatus,
    String? comment,
  }) {
    return BangumiUserSubjectStatus(
      collectionType: collectionType ?? this.collectionType,
      rate: rate ?? this.rate,
      epStatus: epStatus ?? this.epStatus,
      comment: comment ?? this.comment,
    );
  }

  factory BangumiUserSubjectStatus.fromJson(Map<String, dynamic> json) {
    return BangumiUserSubjectStatus(
      collectionType: (json['type'] as num?)?.toInt() ?? 0,
      rate: ((json['rate'] as num?)?.toInt() ?? 0).clamp(0, 10),
      epStatus: ((json['ep_status'] as num?)?.toInt() ?? 0).clamp(0, 100000),
      comment: ((json['comment'] as String?) ?? '').trim(),
    );
  }
}

class BangumiSubjectFullDetail {
  const BangumiSubjectFullDetail({
    required this.id,
    required this.name,
    this.nameCn,
    this.coverUrl,
    this.date,
    this.platform = '',
    this.summary = '',
    this.epsCount = 0,
    this.totalEpisodes = 0,
    this.rating = const BangumiRatingInfo(score: 0, total: 0),
    this.collectionStats = const BangumiCollectionStats(),
    this.tags = const [],
    this.metaTags = const [],
    this.infobox = const [],
  });

  final int id;
  final String name;
  final String? nameCn;
  final String? coverUrl;
  final String? date;
  final String platform;
  final String summary;
  final int epsCount;
  final int totalEpisodes;
  final BangumiRatingInfo rating;
  final BangumiCollectionStats collectionStats;
  final List<BangumiTagItem> tags;
  final List<String> metaTags;
  final List<BangumiInfoboxEntry> infobox;

  String get displayTitle =>
      (nameCn != null && nameCn!.trim().isNotEmpty) ? nameCn!.trim() : name;

  int get effectiveTotalEpisodes =>
      epsCount > 0 ? epsCount : (totalEpisodes > 0 ? totalEpisodes : 0);

  BangumiSubject toBasicSubject() {
    return BangumiSubject(
      id: id,
      name: name,
      nameCn: nameCn,
      coverUrl: coverUrl,
      totalEpisodes: effectiveTotalEpisodes > 0 ? effectiveTotalEpisodes : null,
      date: date,
    );
  }

  factory BangumiSubjectFullDetail.fromJson(Map<String, dynamic> json) {
    final tagsList = <BangumiTagItem>[];
    final rawTags = json['tags'];
    if (rawTags is List) {
      for (final t in rawTags.whereType<Map>()) {
        final name = ((t['name'] as String?) ?? '').trim();
        final count = (t['count'] as num?)?.toInt() ?? 0;
        if (name.isNotEmpty) {
          tagsList.add(BangumiTagItem(name: name, count: count));
        }
      }
    }

    final metaList = <String>[];
    final rawMeta = json['meta_tags'];
    if (rawMeta is List) {
      for (final m in rawMeta) {
        if (m is String && m.trim().isNotEmpty) {
          metaList.add(m.trim());
        }
      }
    }

    final infoEntries = <BangumiInfoboxEntry>[];
    final rawInfobox = json['infobox'];
    if (rawInfobox is List) {
      for (final entry in rawInfobox.whereType<Map>()) {
        final key = ((entry['key'] as String?) ?? '').trim();
        if (key.isEmpty) continue;
        final val = entry['value'];
        String formatted = '';
        if (val is String) {
          formatted = val.trim();
        } else if (val is List) {
          final parts = <String>[];
          for (final item in val) {
            if (item is Map) {
              final k = (item['k'] as String?)?.trim() ?? '';
              final v = (item['v'] as String?)?.trim() ?? '';
              if (v.isNotEmpty) {
                parts.add(k.isNotEmpty ? '$k: $v' : v);
              }
            } else if (item is String && item.trim().isNotEmpty) {
              parts.add(item.trim());
            }
          }
          formatted = parts.join(' / ');
        }
        if (formatted.isNotEmpty) {
          infoEntries.add(BangumiInfoboxEntry(key: key, value: formatted));
        }
      }
    }

    final rawDate = ((json['date'] as String?) ?? '').trim();
    return BangumiSubjectFullDetail(
      id: (json['id'] as num?)?.toInt() ?? 0,
      name: ((json['name'] as String?) ?? '').trim(),
      nameCn: (json['name_cn'] as String?)?.trim(),
      coverUrl: sanitizeBangumiImageUrl(json['images']),
      date: rawDate.isNotEmpty ? rawDate : null,
      platform: ((json['platform'] as String?) ?? '').trim(),
      summary: ((json['summary'] as String?) ?? '').trim(),
      epsCount: ((json['eps'] as num?)?.toInt() ?? 0).clamp(0, 100000),
      totalEpisodes:
          ((json['total_episodes'] as num?)?.toInt() ?? 0).clamp(0, 100000),
      rating: BangumiRatingInfo.fromJson(json['rating']),
      collectionStats: BangumiCollectionStats.fromJson(json['collection']),
      tags: List.unmodifiable(tagsList),
      metaTags: List.unmodifiable(metaList),
      infobox: List.unmodifiable(infoEntries),
    );
  }
}

class BangumiSubjectDetailBundle {
  const BangumiSubjectDetailBundle({
    required this.subject,
    this.episodes = const [],
    this.characters = const [],
    this.relatedSubjects = const [],
    this.userStatus,
    this.hasWriteToken = false,
  });

  final BangumiSubjectFullDetail subject;
  final List<BangumiDetailedEpisode> episodes;
  final List<BangumiCharacterItem> characters;
  final List<BangumiRelatedSubject> relatedSubjects;
  final BangumiUserSubjectStatus? userStatus;
  final bool hasWriteToken;

  List<BangumiDetailedEpisode> get mainEpisodes =>
      episodes.where((e) => e.type == 0).toList(growable: false);

  List<BangumiDetailedEpisode> get extraEpisodes =>
      episodes.where((e) => e.type != 0).toList(growable: false);

  int get watchedMainEpisodeCount {
    final byEp = mainEpisodes
        .where((e) => e.userStatus == BangumiEpisodeStatus.watched)
        .length;
    if (byEp > 0 || hasWriteToken) return byEp;
    return userStatus?.epStatus ?? 0;
  }

  int get totalMainEpisodeCount {
    if (mainEpisodes.isNotEmpty) return mainEpisodes.length;
    return subject.effectiveTotalEpisodes;
  }

  BangumiSubjectDetailBundle copyWith({
    BangumiSubjectFullDetail? subject,
    List<BangumiDetailedEpisode>? episodes,
    List<BangumiCharacterItem>? characters,
    List<BangumiRelatedSubject>? relatedSubjects,
    BangumiUserSubjectStatus? userStatus,
    bool? hasWriteToken,
  }) {
    return BangumiSubjectDetailBundle(
      subject: subject ?? this.subject,
      episodes: episodes ?? this.episodes,
      characters: characters ?? this.characters,
      relatedSubjects: relatedSubjects ?? this.relatedSubjects,
      userStatus: userStatus ?? this.userStatus,
      hasWriteToken: hasWriteToken ?? this.hasWriteToken,
    );
  }
}
