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
    final countRaw = raw['count'];
    if (countRaw is Map) {
      for (var i = 1; i <= 10; i++) {
        final v = countRaw['$i'] ?? countRaw[i];
        counts[i] = (v is num && v > 0) ? v.toInt() : 0;
      }
    } else if (countRaw is List) {
      // Next API p1 返回长度为 10 的数组（索引 0..9 分别对应 1..10 分人数）
      for (var i = 0; i < 10 && i < countRaw.length; i++) {
        final v = countRaw[i];
        counts[i + 1] = (v is num && v > 0) ? v.toInt() : 0;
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
    int readInt(String k, [String? p1Key]) {
      final v = raw[k] ?? (p1Key != null ? raw[p1Key] : null);
      return ((v as num?)?.toInt() ?? 0).clamp(0, 1 << 30);
    }
    return BangumiCollectionStats(
      wish: readInt('wish', '1'),
      collect: readInt('collect', '2'),
      doing: readInt('doing', '3'),
      onHold: readInt('on_hold', '4'),
      dropped: readInt('dropped', '5'),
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
    // 兼容 Next API p1 嵌套结构 `{character: {...}, casts: [{person: {...}}], type: 1}`
    if (json['character'] is Map) {
      final ch = json['character'] as Map;
      final cvs = <String>[];
      final castsRaw = json['casts'];
      if (castsRaw is List) {
        for (final c in castsRaw.whereType<Map>()) {
          final person = c['person'];
          if (person is Map) {
            final n = ((person['name'] as String?) ?? '').trim();
            final nCn = ((person['nameCN'] as String?) ?? '').trim();
            final chosen = n.isNotEmpty ? n : nCn;
            if (chosen.isNotEmpty && !cvs.contains(chosen)) {
              cvs.add(chosen);
            }
          }
        }
      }
      final roleType = (json['type'] as num?)?.toInt() ?? 0;
      final relation = switch (roleType) {
        1 => '主角',
        2 => '配角',
        3 => '客串',
        4 => '闲角',
        _ => '',
      };
      final rawCn = ((ch['nameCN'] as String?) ?? '').trim();
      final rawName = ((ch['name'] as String?) ?? '').trim();
      return BangumiCharacterItem(
        id: (ch['id'] as num?)?.toInt() ?? 0,
        name: rawCn.isNotEmpty ? rawCn : rawName,
        relation: relation,
        avatarUrl: sanitizeBangumiImageUrl(
          ch['images'],
          order: const ['medium', 'grid', 'small', 'large'],
          normalizeCoverToMedium: false,
        ),
        cvNames: List.unmodifiable(cvs),
      );
    }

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
    // 兼容 Next API p1 嵌套结构 `{subject: SlimSubject, relation: {cn, jp, en}}`
    if (json['subject'] is Map) {
      final sub = json['subject'] as Map;
      final rel = json['relation'];
      var relLabel = '';
      if (rel is Map) {
        relLabel = ((rel['cn'] as String?) ??
                (rel['jp'] as String?) ??
                (rel['en'] as String?) ??
                '')
            .trim();
      } else if (rel is String) {
        relLabel = rel.trim();
      }
      return BangumiRelatedSubject(
        id: (sub['id'] as num?)?.toInt() ?? 0,
        type: (sub['type'] as num?)?.toInt() ?? 0,
        relation: relLabel,
        name: ((sub['name'] as String?) ?? '').trim(),
        nameCn:
            ((sub['nameCN'] as String?) ?? (sub['name_cn'] as String?))?.trim(),
        coverUrl: sanitizeBangumiImageUrl(sub['images']),
      );
    }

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

  /// Bangumi 章节类型的短码前缀（`0=EP`, `1=SP`, `2=OP`, `3=ED`, `4=PV`, `5=MAD`）。
  static String shortCodeOfType(int type) => switch (type) {
        0 => 'EP',
        1 => 'SP',
        2 => 'OP',
        3 => 'ED',
        4 => 'PV',
        5 => 'MAD',
        _ => '其它',
      };

  /// Bangumi 章节类型的分组标题文案。
  static String sectionLabelOfType(int type) => switch (type) {
        0 => '本篇',
        1 => '特别篇 (SP)',
        2 => '片头曲 (OP)',
        3 => '片尾曲 (ED)',
        4 => '预告 / 宣传 (PV)',
        5 => 'MAD',
        _ => '其它章节',
      };

  String get typeShortCode => shortCodeOfType(type);

  /// 带真实类型前缀的章节编号，如 `EP 08`、`SP 01`、`OP 01`、`ED 01`。
  String get formattedCode => '$typeShortCode $formattedSort';

  String get typeSectionLabel => sectionLabelOfType(type);

  /// 将非本篇章节按真实 `type` 拆分为独立分组（按 `SP → OP → ED → PV → MAD → 其它` 顺序，仅保留有数据的分组）。
  static List<({int type, String label, List<BangumiDetailedEpisode> episodes})>
      groupExtraByType(List<BangumiDetailedEpisode> extras) {
    if (extras.isEmpty) return const [];
    final buckets = <int, List<BangumiDetailedEpisode>>{};
    for (final ep in extras) {
      final bucketKey = (ep.type >= 1 && ep.type <= 5) ? ep.type : 6;
      (buckets[bucketKey] ??= <BangumiDetailedEpisode>[]).add(ep);
    }
    final orderedKeys = buckets.keys.toList()..sort();
    return [
      for (final typeKey in orderedKeys)
        (
          type: typeKey,
          label: sectionLabelOfType(typeKey),
          episodes: List<BangumiDetailedEpisode>.unmodifiable(buckets[typeKey]!),
        ),
    ];
  }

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
    int? userStatus,
  }) {
    final collection = json['collection'];
    final p1Status =
        collection is Map ? (collection['status'] as num?)?.toInt() : null;
    final resolvedStatus =
        userStatus ?? p1Status ?? BangumiEpisodeStatus.none;
    return BangumiDetailedEpisode(
      id: (json['id'] as num?)?.toInt() ?? 0,
      subjectId: ((json['subject_id'] ?? json['subjectID']) as num?)?.toInt() ??
          (fallbackSubjectId ?? 0),
      type: (json['type'] as num?)?.toInt() ?? 0,
      sort: (json['sort'] as num?)?.toDouble() ?? 0.0,
      ep: (json['ep'] as num?)?.toDouble(),
      name: ((json['name'] as String?) ?? '').trim(),
      nameCn: ((json['name_cn'] as String?) ?? (json['nameCN'] as String?))
          ?.trim(),
      airdate: ((json['airdate'] as String?) ?? '').trim(),
      duration: ((json['duration'] as String?) ?? '').trim(),
      desc: ((json['desc'] as String?) ?? '').trim(),
      commentCount: ((json['comment'] as num?)?.toInt() ?? 0).clamp(0, 1 << 30),
      userStatus: resolvedStatus,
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
      epStatus: (((json['ep_status'] ?? json['epStatus']) as num?)?.toInt() ??
              0)
          .clamp(0, 100000),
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
    final rawMeta = json['meta_tags'] ?? json['metaTags'];
    if (rawMeta is List) {
      for (final m in rawMeta) {
        if (m is String && m.trim().isNotEmpty) {
          metaList.add(m.trim());
        }
      }
    }

    String formatInfoboxValue(Object? val) {
      if (val is String) return val.trim();
      if (val is List) {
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
        return parts.join(' / ');
      }
      return '';
    }

    final infoEntries = <BangumiInfoboxEntry>[];
    final rawInfobox = json['infobox'];
    if (rawInfobox is List) {
      for (final entry in rawInfobox.whereType<Map>()) {
        final key = ((entry['key'] as String?) ?? '').trim();
        if (key.isEmpty) continue;
        // v0 用 `value`，p1 实测用 `values`
        final formatted = formatInfoboxValue(entry['value'] ?? entry['values']);
        if (formatted.isNotEmpty) {
          infoEntries.add(BangumiInfoboxEntry(key: key, value: formatted));
        }
      }
    } else if (rawInfobox is Map) {
      for (final entry in rawInfobox.entries) {
        final key = '${entry.key}'.trim();
        if (key.isEmpty) continue;
        final formatted = formatInfoboxValue(entry.value);
        if (formatted.isNotEmpty) {
          infoEntries.add(BangumiInfoboxEntry(key: key, value: formatted));
        }
      }
    }

    final airtime = json['airtime'];
    final rawDate = ((json['date'] as String?) ??
            (airtime is Map ? airtime['date'] as String? : null) ??
            '')
        .trim();
    final rawPlatform = json['platform'];
    final platform = rawPlatform is String
        ? rawPlatform.trim()
        : (rawPlatform is Map
            ? ((rawPlatform['typeCN'] as String?) ??
                    (rawPlatform['type'] as String?) ??
                    '')
                .trim()
            : '');
    return BangumiSubjectFullDetail(
      id: (json['id'] as num?)?.toInt() ?? 0,
      name: ((json['name'] as String?) ?? '').trim(),
      nameCn: ((json['name_cn'] as String?) ?? (json['nameCN'] as String?))
          ?.trim(),
      coverUrl: sanitizeBangumiImageUrl(json['images']),
      date: rawDate.isNotEmpty ? rawDate : null,
      platform: platform,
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
    this.episodesLoadFailed = false,
  });

  final BangumiSubjectFullDetail subject;
  final List<BangumiDetailedEpisode> episodes;
  final List<BangumiCharacterItem> characters;
  final List<BangumiRelatedSubject> relatedSubjects;
  final BangumiUserSubjectStatus? userStatus;
  final bool hasWriteToken;
  final bool episodesLoadFailed;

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
    bool? episodesLoadFailed,
  }) {
    return BangumiSubjectDetailBundle(
      subject: subject ?? this.subject,
      episodes: episodes ?? this.episodes,
      characters: characters ?? this.characters,
      relatedSubjects: relatedSubjects ?? this.relatedSubjects,
      userStatus: userStatus ?? this.userStatus,
      hasWriteToken: hasWriteToken ?? this.hasWriteToken,
      episodesLoadFailed: episodesLoadFailed ?? this.episodesLoadFailed,
    );
  }
}
