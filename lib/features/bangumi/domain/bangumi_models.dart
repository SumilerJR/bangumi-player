/// Bangumi API 接口模式：
/// - [v0]：默认官方 Open API v0（`https://api.bgm.tv`）
/// - [p1]：Bangumi 新站私有 API p1（`https://next.bgm.tv`）
enum BangumiApiMode {
  v0('v0', 'Open API v0', 'api.bgm.tv'),
  p1('p1', 'Next API p1', 'next.bgm.tv');

  const BangumiApiMode(this.storageValue, this.label, this.hostLabel);

  final String storageValue;
  final String label;
  final String hostLabel;

  bool get isP1 => this == BangumiApiMode.p1;

  static BangumiApiMode fromString(String? raw) {
    if (raw != null && raw.trim().toLowerCase() == 'p1') {
      return BangumiApiMode.p1;
    }
    return BangumiApiMode.v0;
  }
}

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

/// Bangumi (`lain.bgm.tv`) 封面地址安全清洗与全局统一 `medium`（800 宽高清）解析工具。
///
/// 设计取舍：
/// - `v0` 接口的 `medium`（`https://lain.bgm.tv/r/800/pic/cover/l/...`，约 `800×1130`、150~220 KB）
///   在桌面端 2x Retina 屏幕上已具备 2 倍以上超采样清晰度，同时网络体积仅为 `large` 原图的 1/5，
///   解码后单张位图约 3.4 MiB，无需客户端二次 `ResizeImage` 降采样即可在内存缓存近百张；
/// - 针对旧版 `/calendar` 接口返回的旧缩略图路径（`/pic/cover/m/...` 仅 100px、`/c/...` 仅 150px）
///   以及 `large` 原图路径（`/pic/cover/l/...`），统一规范化为 `/r/800/pic/cover/l/...`，
///   确保每日放送、季度索引、我的追番、本地媒体库与番剧详情页命中完全一致的 URL 与内存缓存键。
abstract final class BangumiCoverUrl {
  static const List<String> mediumSizeOrder = [
    'medium',
    'large',
    'common',
    'small',
    'grid',
  ];

  static String? fromImages(
    Object? images, {
    Object? fallbackSingleUrl,
    List<String> order = mediumSizeOrder,
    bool normalizeCoverToMedium = true,
  }) {
    if (images is Map) {
      for (final key in order) {
        final resolved = sanitizeSingle(images[key]);
        if (resolved != null) {
          return normalizeCoverToMedium ? upgradeToMedium(resolved) : resolved;
        }
      }
    }
    final fallback = sanitizeSingle(fallbackSingleUrl);
    if (fallback == null) return null;
    return normalizeCoverToMedium ? upgradeToMedium(fallback) : fallback;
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

  /// 将任意合法的 Bangumi 番剧封面路径（`/pic/cover/{l|c|m|s|g}/...` 或 `/r/{w}/pic/cover/l/...`）
  /// 统一规范化为 CDN `800` 宽 `medium` 路径 `/r/800/pic/cover/l/...`；非封面路径（如角色头像 `/pic/crt/`）原样保留。
  static String? upgradeToMedium(String? rawUrl) {
    final valid = sanitizeSingle(rawUrl);
    if (valid == null) return null;
    final uri = Uri.parse(valid);
    final match =
        RegExp(r'^(?:/r/\d+)?/pic/cover/[lcmsg](/.*)$').firstMatch(uri.path);
    if (match == null) return valid;
    return uri.replace(path: '/r/800/pic/cover/l${match.group(1)!}').toString();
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
    final airtime = json['airtime'];
    final rawDate = (json['date'] as String?) ??
        (airtime is Map ? airtime['date'] as String? : null);
    return BangumiSubject(
      id: (json['id'] as num?)?.toInt() ?? 0,
      name: (json['name'] as String?) ?? '',
      nameCn: (json['name_cn'] as String?) ?? (json['nameCN'] as String?),
      coverUrl: coverUrl,
      totalEpisodes: eps,
      date: rawDate,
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

  /// 优先展示中文集名，缺失时回退原名。
  String get displayTitle {
    final cn = nameCn?.trim();
    if (cn != null && cn.isNotEmpty) return cn;
    final orig = name.trim();
    if (orig.isNotEmpty) return orig;
    return '';
  }

  /// 当同时存在中文集名与不同的原名（通常为日文名）时，返回该原名供副标题/双语拼接展示。
  String? get secondaryOriginalTitle {
    final cn = nameCn?.trim() ?? '';
    final orig = name.trim();
    if (cn.isNotEmpty && orig.isNotEmpty && cn != orig) {
      return orig;
    }
    return null;
  }

  /// 同时存在中文集名与不同原名时返回 `中文名 / 原名`，仅有一个或相同时返回单一名称。
  String get bilingualTitle {
    final primary = displayTitle;
    final secondary = secondaryOriginalTitle;
    if (primary.isNotEmpty && secondary != null) {
      return '$primary / $secondary';
    }
    return primary;
  }

  factory BangumiEpisode.fromJson(Map<String, dynamic> json) {
    return BangumiEpisode(
      id: (json['id'] as num?)?.toInt() ?? 0,
      subjectId:
          ((json['subject_id'] ?? json['subjectID']) as num?)?.toInt() ?? 0,
      type: (json['type'] as num?)?.toInt() ?? 0,
      sort: (json['sort'] as num?)?.toDouble() ?? 0.0,
      name: (json['name'] as String?) ?? '',
      nameCn: (json['name_cn'] as String?) ?? (json['nameCN'] as String?),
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

class BangumiTokenRequiredException implements Exception {
  const BangumiTokenRequiredException([
    this.message =
        '修改 Bangumi 观看进度与收藏状态需先在「设置」中配置 Personal Access Token (PAT)',
  ]);

  final String message;

  @override
  String toString() => message;
}
