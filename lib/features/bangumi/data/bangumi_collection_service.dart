import 'package:dio/dio.dart';

import '../domain/bangumi_models.dart';

final _username = RegExp(r'^[a-zA-Z0-9_][a-zA-Z0-9_-]{0,63}$');
final _profileUrl = RegExp(
  r'^(?:https?://)?(?:bgm\.tv|bangumi\.tv|chii\.in)/'
  r'(?:user|anime/list)/([a-zA-Z0-9_-]+)/?(?:[?#]\S*)?$',
  caseSensitive: false,
);

/// 只提取用户名，后续请求固定访问 Bangumi API，避免把输入的链接当作请求地址。
String? parseBangumiUsername(String input) {
  final value = input.trim();
  if (value.isEmpty || value.length > 2048) return null;
  final name = _profileUrl.firstMatch(value)?.group(1) ?? value;
  return _username.hasMatch(name) ? name : null;
}

/// 收藏中的观看进度来自 Bangumi，和本地文件的播放位置互相独立。
class AnimeCollection {
  const AnimeCollection({
    required this.subjectId,
    required this.title,
    this.originalTitle = '',
    this.coverUrl,
    this.summary = '',
    this.watched = 0,
    this.total = 0,
    this.score,
    this.date,
  });

  final int subjectId;
  final String title;
  final String originalTitle;
  final String? coverUrl;
  final String summary;
  final int watched;
  final int total;
  final double? score;
  final String? date;
}

class BangumiCollectionService {
  BangumiCollectionService(this._dio);

  final Dio _dio;
  static const _pageSize = 50;

  /// 仅查询动画收藏，保留接口顺序，避免把收藏更新时间误当作实际观看时间。
  Future<List<AnimeCollection>> fetch(String username, int type) async {
    final name = parseBangumiUsername(username);
    if (name == null) throw ArgumentError('请输入有效的 Bangumi 用户名或主页链接');
    if (type < BangumiCollectionType.wish ||
        type > BangumiCollectionType.dropped) {
      throw ArgumentError('无效的收藏状态');
    }

    final results = <int, AnimeCollection>{};
    var offset = 0;
    for (var page = 0; ; page++) {
      // 限制异常服务器不断返回新条目时的请求次数，不能静默显示不完整的收藏。
      if (page >= 1000) throw const FormatException('Bangumi 收藏分页超出上限');
      final response = await _dio.get<Object?>(
        '/v0/users/$name/collections',
        queryParameters: {
          'subject_type': 2,
          'type': type,
          'limit': _pageSize,
          'offset': offset,
        },
      );
      final body = response.data;
      if (body is! Map || body['data'] is! List) {
        throw const FormatException('Bangumi 未返回有效的收藏列表');
      }
      final rows = body['data'] as List;
      final total = body['total'];
      if ((total != null && (total is! int || total < 0)) ||
          (body['offset'] != null && body['offset'] != offset) ||
          rows.length > _pageSize) {
        throw const FormatException('Bangumi 收藏分页信息异常');
      }
      if (rows.isEmpty) break;

      final previousCount = results.length;
      for (final row in rows) {
        final item = _parseItem(row, type);
        if (item != null) results.putIfAbsent(item.subjectId, () => item);
      }
      // 跳过无效或重复条目后仍需按接口返回的原始条数推进偏移量。
      offset += rows.length;
      if (total is int ? offset >= total : rows.length < _pageSize) break;
      if (results.length == previousCount) {
        throw const FormatException('Bangumi 收藏分页没有返回新条目');
      }
    }
    return List.unmodifiable(results.values);
  }

  static AnimeCollection? _parseItem(Object? row, int type) {
    if (row is! Map ||
        (row['type'] != null && row['type'] != type) ||
        (row['subject_type'] != null && row['subject_type'] != 2)) {
      return null;
    }
    final subject = row['subject'];
    if (subject is! Map || (subject['type'] != null && subject['type'] != 2)) {
      return null;
    }
    final id = row['subject_id'] ?? subject['id'];
    if (id is! int ||
        id <= 0 ||
        (subject['id'] != null && subject['id'] != id)) {
      return null;
    }
    final chinese = _text(subject['name_cn']);
    final original = _text(subject['name']);
    if (chinese.isEmpty && original.isEmpty) return null;
    final score = subject['score'];
    final date = _text(subject['date']);
    return AnimeCollection(
      subjectId: id,
      title: chinese.isNotEmpty ? chinese : original,
      originalTitle: original,
      coverUrl: _coverUrl(subject['images']),
      summary: _text(subject['short_summary']),
      watched: _count(row['ep_status']),
      total: _count(subject['eps']),
      score: score is num && score > 0 && score <= 10 ? score.toDouble() : null,
      date: DateTime.tryParse(date) != null ? date : null,
    );
  }

  static String _text(Object? value) => value is String ? value.trim() : '';

  static int _count(Object? value) => value is int && value > 0 ? value : 0;

  static String? _coverUrl(Object? images) => BangumiCoverUrl.fromImages(images);
}
