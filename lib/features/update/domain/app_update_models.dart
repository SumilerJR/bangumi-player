import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// 应用更新流程状态机。
enum AppUpdateStatus {
  idle,
  checking,
  upToDate,
  available,
  downloading,
  verifying,
  ready,
  installing,
  error,
}

/// 远端 GitHub Release 版本元数据。
class AppReleaseInfo {
  const AppReleaseInfo({
    required this.tagName,
    required this.releaseUrl,
    this.assetFileName,
  });

  /// 原始 Tag 名称（如 `v0.2.0`）。
  final String tagName;

  /// GitHub Release 详情页网址（供查看更新日志或手动下载）。
  final String releaseUrl;

  /// 当前平台匹配的 Release 资产文件名（如 `bangumi-player-0.2.0-macos.dmg`）。
  final String? assetFileName;

  String get normalizedVersion => normalizeVersionString(tagName);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AppReleaseInfo &&
          other.tagName == tagName &&
          other.releaseUrl == releaseUrl &&
          other.assetFileName == assetFileName;

  @override
  int get hashCode => Object.hash(tagName, releaseUrl, assetFileName);
}

/// 自动更新偏好（独立异步 JSON 文件 `update_preferences.json`，不触碰系统钥匙串）。
class AppUpdatePreferences {
  const AppUpdatePreferences({
    this.autoCheckOnStartup = true,
    this.autoDownloadInBackground = false,
    this.ignoredTagName = '',
    this.lastCheckedAtMs = 0,
  });

  final bool autoCheckOnStartup;
  final bool autoDownloadInBackground;
  final String ignoredTagName;
  final int lastCheckedAtMs;

  AppUpdatePreferences copyWith({
    bool? autoCheckOnStartup,
    bool? autoDownloadInBackground,
    String? ignoredTagName,
    int? lastCheckedAtMs,
  }) {
    return AppUpdatePreferences(
      autoCheckOnStartup: autoCheckOnStartup ?? this.autoCheckOnStartup,
      autoDownloadInBackground:
          autoDownloadInBackground ?? this.autoDownloadInBackground,
      ignoredTagName: ignoredTagName ?? this.ignoredTagName,
      lastCheckedAtMs: lastCheckedAtMs ?? this.lastCheckedAtMs,
    );
  }

  Map<String, Object?> toJson() => {
        'autoCheckOnStartup': autoCheckOnStartup,
        'autoDownloadInBackground': autoDownloadInBackground,
        'ignoredTagName': ignoredTagName,
        'lastCheckedAtMs': lastCheckedAtMs,
      };

  factory AppUpdatePreferences.fromJson(Map<dynamic, dynamic> json) {
    return AppUpdatePreferences(
      autoCheckOnStartup: json['autoCheckOnStartup'] != false,
      autoDownloadInBackground: json['autoDownloadInBackground'] == true,
      ignoredTagName: (json['ignoredTagName'] as String?)?.trim() ?? '',
      lastCheckedAtMs: (json['lastCheckedAtMs'] as num?)?.toInt() ?? 0,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AppUpdatePreferences &&
          other.autoCheckOnStartup == autoCheckOnStartup &&
          other.autoDownloadInBackground == autoDownloadInBackground &&
          other.ignoredTagName == ignoredTagName &&
          other.lastCheckedAtMs == lastCheckedAtMs;

  @override
  int get hashCode => Object.hash(
        autoCheckOnStartup,
        autoDownloadInBackground,
        ignoredTagName,
        lastCheckedAtMs,
      );
}

/// 更新偏好持久化存储。
class AppUpdatePreferencesStore {
  AppUpdatePreferencesStore({
    Future<Directory> Function()? supportDirProvider,
  }) : _supportDirProvider =
            supportDirProvider ?? getApplicationSupportDirectory;

  final Future<Directory> Function() _supportDirProvider;

  Future<File> _file() async {
    final dir = await _supportDirProvider();
    if (!dir.existsSync()) {
      await dir.create(recursive: true);
    }
    return File(p.join(dir.path, 'update_preferences.json'));
  }

  Future<AppUpdatePreferences> load() async {
    try {
      final file = await _file();
      if (!file.existsSync()) return const AppUpdatePreferences();
      final raw = await file.readAsString();
      if (raw.trim().isEmpty) return const AppUpdatePreferences();
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        return AppUpdatePreferences.fromJson(decoded);
      }
    } catch (_) {}
    return const AppUpdatePreferences();
  }

  Future<void> save(AppUpdatePreferences prefs) async {
    try {
      final file = await _file();
      await file.writeAsString(jsonEncode(prefs.toJson()), flush: true);
    } catch (_) {}
  }
}

/// 去掉版本号前导 `v` / `V` 与构建元数据 `+build`，保留主版本与预发布后缀。
String normalizeVersionString(String raw) {
  var s = raw.trim();
  if (s.startsWith('v') || s.startsWith('V')) {
    s = s.substring(1);
  }
  final plusIdx = s.indexOf('+');
  if (plusIdx >= 0) {
    s = s.substring(0, plusIdx);
  }
  return s.trim();
}

/// 语义化版本号（SemVer）比较：
/// - `> 0` 表示 [remote] 新于 [local]；
/// - `0` 表示版本相同；
/// - `< 0` 表示 [remote] 旧于 [local]。
///
/// 同核心版本号下，正式版（无预发布后缀）高于预发布版（如 `0.2.0 > 0.2.0-pre1`）。
int compareSemVer(String remote, String local) {
  final rNorm = normalizeVersionString(remote);
  final lNorm = normalizeVersionString(local);
  if (rNorm == lNorm) return 0;

  (List<int>, String?) splitParts(String v) {
    final dashIdx = v.indexOf('-');
    final core = dashIdx >= 0 ? v.substring(0, dashIdx) : v;
    final pre = dashIdx >= 0 ? v.substring(dashIdx + 1) : null;
    final nums = core
        .split('.')
        .map((seg) => int.tryParse(seg.trim()) ?? 0)
        .toList(growable: false);
    return (nums, (pre != null && pre.isNotEmpty) ? pre : null);
  }

  final (rCore, rPre) = splitParts(rNorm);
  final (lCore, lPre) = splitParts(lNorm);
  final maxLen = rCore.length > lCore.length ? rCore.length : lCore.length;
  for (var i = 0; i < maxLen; i++) {
    final rv = i < rCore.length ? rCore[i] : 0;
    final lv = i < lCore.length ? lCore[i] : 0;
    if (rv != lv) return rv.compareTo(lv);
  }

  if (rPre == null && lPre == null) return 0;
  if (rPre == null) return 1; // 正式版 > 预发布版
  if (lPre == null) return -1;

  // 逐段比较预发布标识（纯数字按数值比较，其余按字典序）
  final rIds = rPre.split('.');
  final lIds = lPre.split('.');
  final preLen = rIds.length > lIds.length ? rIds.length : lIds.length;
  for (var i = 0; i < preLen; i++) {
    if (i >= rIds.length) return -1;
    if (i >= lIds.length) return 1;
    final ri = int.tryParse(rIds[i]);
    final li = int.tryParse(lIds[i]);
    final cmp = (ri != null && li != null)
        ? ri.compareTo(li)
        : rIds[i].compareTo(lIds[i]);
    if (cmp != 0) return cmp;
  }
  return 0;
}

/// 从 GNU `sha256sum` 格式文本（`<64位hex>  <filename>` 或 `*<filename>`）中解析目标文件校验值。
String? parseSha256Checksum(String checksumsContent, String targetFileName) {
  final target = targetFileName.trim();
  if (target.isEmpty) return null;
  final hexPattern = RegExp(r'^[0-9a-fA-F]{64}$');

  for (final rawLine in checksumsContent.split('\n')) {
    final line = rawLine.trim();
    if (line.isEmpty || line.startsWith('#')) continue;
    final match = RegExp(r'^([0-9a-fA-F]{64})\s+\*?(.+)$').firstMatch(line);
    if (match == null) continue;
    final hash = match.group(1)!;
    final filePart = match.group(2)!.trim();
    final normalizedName = p.basename(filePart);
    if (hexPattern.hasMatch(hash) &&
        (filePart == target || normalizedName == target)) {
      return hash.toLowerCase();
    }
  }
  return null;
}

/// 格式化下载字节大小（如 `24.6 MB`）。
String formatByteSize(int bytes) {
  if (bytes <= 0) return '0 B';
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}
