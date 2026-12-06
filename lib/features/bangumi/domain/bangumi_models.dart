class BangumiUser {
  const BangumiUser({
    required this.id,
    required this.username,
    required this.nickname,
    this.avatarUrl,
  });

  final int id;
  final String username;
  final String nickname;
  final String? avatarUrl;

  factory BangumiUser.fromJson(Map<String, dynamic> json) {
    final avatar = json['avatar'];
    String? avatarUrl;
    if (avatar is Map<String, dynamic>) {
      avatarUrl = (avatar['large'] ?? avatar['medium'] ?? avatar['small'])
          as String?;
    }
    return BangumiUser(
      id: (json['id'] as num?)?.toInt() ?? 0,
      username: (json['username'] as String?) ?? '',
      nickname: (json['nickname'] as String?) ?? '',
      avatarUrl: avatarUrl,
    );
  }
}

class BangumiSubject {
  const BangumiSubject({
    required this.id,
    required this.name,
    this.nameCn,
    this.coverUrl,
    this.totalEpisodes,
  });

  final int id;
  final String name;
  final String? nameCn;
  final String? coverUrl;
  final int? totalEpisodes;

  String get displayTitle =>
      (nameCn != null && nameCn!.trim().isNotEmpty) ? nameCn!.trim() : name;

  factory BangumiSubject.fromJson(Map<String, dynamic> json) {
    final images = json['images'];
    String? coverUrl;
    if (images is Map<String, dynamic>) {
      coverUrl = (images['large'] ??
          images['common'] ??
          images['medium'] ??
          images['small']) as String?;
    }
    final eps = (json['eps'] as num?)?.toInt() ??
        (json['total_episodes'] as num?)?.toInt();
    return BangumiSubject(
      id: (json['id'] as num?)?.toInt() ?? 0,
      name: (json['name'] as String?) ?? '',
      nameCn: json['name_cn'] as String?,
      coverUrl: coverUrl,
      totalEpisodes: eps,
    );
  }
}

class BangumiEpisode {
  const BangumiEpisode({
    required this.id,
    required this.subjectId,
    required this.type,
    required this.sort,
    required this.name,
    this.nameCn,
  });

  final int id;
  final int subjectId;

  /// `0` = main episode (本篇)
  final int type;
  final double sort;
  final String name;
  final String? nameCn;

  factory BangumiEpisode.fromJson(Map<String, dynamic> json) {
    return BangumiEpisode(
      id: (json['id'] as num?)?.toInt() ?? 0,
      subjectId: (json['subject_id'] as num?)?.toInt() ?? 0,
      type: (json['type'] as num?)?.toInt() ?? 0,
      sort: (json['sort'] as num?)?.toDouble() ?? 0.0,
      name: (json['name'] as String?) ?? '',
      nameCn: json['name_cn'] as String?,
    );
  }
}

/// Bangumi collection type constants:
/// `1` = wish (想看), `2` = collect (看过), `3` = doing (在看),
/// `4` = on_hold (搁置), `5` = dropped (抛弃)
class BangumiCollectionType {
  const BangumiCollectionType._();

  static const int wish = 1;
  static const int collect = 2;
  static const int doing = 3;
  static const int onHold = 4;
  static const int dropped = 5;

  static String labelOf(int? type) {
    return switch (type) {
      wish => '想看',
      collect => '看过',
      doing => '在看',
      onHold => '搁置',
      dropped => '抛弃',
      _ => '未收藏',
    };
  }
}

enum BangumiSyncOutcome {
  synced,
  queuedOffline,
  skippedNotWatching,
  skippedBelowThreshold,
  skippedAlreadySynced,
  skippedNoToken,
  skippedNoMapping,
}
