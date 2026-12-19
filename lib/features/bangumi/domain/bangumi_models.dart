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
      avatarUrl =
          (avatar['large'] ?? avatar['medium'] ?? avatar['small']) as String?;
    }
    return BangumiUser(
      id: (json['id'] as num?)?.toInt() ?? 0,
      username: (json['username'] as String?) ?? '',
      nickname: (json['nickname'] as String?) ?? '',
      avatarUrl: avatarUrl,
    );
  }
}

/// Bangumi (`lain.bgm.tv`) 封面地址安全清洗与全局统一高清（`large`）解析工具。
///
/// 统一所有列表页（我的追番、每日放送、季度索引、本地媒体库）与番剧详情页共用
/// 同一套高清 `large` 图源（`https://lain.bgm.tv/pic/cover/l/...`）：
/// 1. 消除旧版 `/calendar` 中 `common` 仅 150px 导致的模糊发虚；
/// 2. 列表页与详情页命中完全一致的 `NetworkImage` 缓存键，点进详情页零闪烁秒开。
abstract final class BangumiCoverUrl {
  static const List<String> hdSizeOrder = [
    'large',
    'medium',
    'common',
    'small',
    'grid',
  ];

  static String? fromImages(
    Object? images, {
    Object? fallbackSingleUrl,
    List<String> order = hdSizeOrder,
  }) {
    if (images is Map) {
      for (final key in order) {
        final resolved = sanitizeSingle(images[key]);
        if (resolved != null) return resolved;
      }
    }
    return sanitizeSingle(fallbackSingleUrl);
  }

  static String? sanitizeSingle(Object? rawUrl) {
    if (rawUrl is! String) return null;
    final trimmed = rawUrl.trim();
    if (trimmed.isEmpty) return null;
    final uri = Uri.tryParse(trimmed);
    if (uri == null ||
        (uri.scheme != 'https' && uri.scheme != 'http') ||
        uri.host != 'lain.bgm.tv' ||
        uri.userInfo.isNotEmpty ||
        uri.hasPort ||
        uri.path.length <= 1) {
      return null;
    }
    return uri.replace(scheme: 'https').toString();
  }

  /// 将本地数据库历史入库时可能缓存的缩略图（`/r/400/pic/cover/l/...` 或 `/pic/cover/c/...`）
  /// 无损升级为官方原图高清路径 `/pic/cover/l/...`。
  static String? upgradeCachedToHd(String? rawUrl) {
    final valid = sanitizeSingle(rawUrl);
    if (valid == null) return null;
    final uri = Uri.parse(valid);
    var path = uri.path;
    final resizedPrefix = RegExp(r'^/r/\d+(/pic/cover/l/.+)$').firstMatch(path);
    if (resizedPrefix != null) {
      path = resizedPrefix.group(1)!;
    } else {
      final legacyThumb =
          RegExp(r'^/pic/cover/[cmsg](/[^/]+/.+)$').firstMatch(path);
      if (legacyThumb != null) {
        path = '/pic/cover/l${legacyThumb.group(1)!}';
      }
    }
    return uri.replace(path: path).toString();
  }
}

class BangumiSubject {
  const BangumiSubject({
    required this.id,
    required this.name,
    this.nameCn,
    this.coverUrl,
    this.totalEpisodes,
    this.date,
  });

  final int id;
  final String name;
  final String? nameCn;
  final String? coverUrl;
  final int? totalEpisodes;
  final String? date;

  String get displayTitle =>
      (nameCn != null && nameCn!.trim().isNotEmpty) ? nameCn!.trim() : name;

  factory BangumiSubject.fromJson(Map<String, dynamic> json) {
    final coverUrl = BangumiCoverUrl.fromImages(
      json['images'],
      fallbackSingleUrl: json['image'],
    );
    final eps =
        (json['eps'] as num?)?.toInt() ??
        (json['total_episodes'] as num?)?.toInt();
    return BangumiSubject(
      id: (json['id'] as num?)?.toInt() ?? 0,
      name: (json['name'] as String?) ?? '',
      nameCn: json['name_cn'] as String?,
      coverUrl: coverUrl,
      totalEpisodes: eps,
      date: json['date'] as String?,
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

  static const List<int> allTypes = [
    doing,
    wish,
    collect,
    onHold,
    dropped,
  ];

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
