import 'package:bangumi_player/features/bangumi/data/bangumi_collection_service.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, Object?> _entry(int id, {Map<String, Object?> details = const {}}) {
  return {
    'subject_id': id,
    'subject_type': 2,
    'type': 3,
    'ep_status': 4,
    'rate': 9,
    'subject': {'id': id, 'type': 2, 'name': '原名$id', ...details},
  };
}

void main() {
  group('解析 Bangumi 用户名', () {
    test('接受用户名、数字编号、个人主页和追番列表', () {
      for (final value in [
        ' viewer_1 ',
        'https://bgm.tv/anime/list/viewer_1',
        'bgm.tv/user/viewer_1/',
        'https://bangumi.tv/user/viewer_1?from=list',
        'http://chii.in/anime/list/viewer_1/#list',
      ]) {
        expect(parseBangumiUsername(value), 'viewer_1');
      }
      expect(parseBangumiUsername('123456'), '123456');
    });

    test('拒绝伪造域名、不受信任的路径和无效用户名', () {
      for (final value in [
        '',
        '-',
        'a b',
        'a' * 65,
        'https://bgm.tv/user/viewer/../../other',
        'https://bgm.tv.fake.example/user/viewer',
        'https://bgm.tv@fake.example/anime/list/viewer',
        'https://bgm.tv/user/%2Fother',
        'https://bgm.tv/subject/12',
        'file://bgm.tv/user/viewer',
      ]) {
        expect(parseBangumiUsername(value), isNull, reason: value);
      }
    });
  });

  group('只读动画收藏', () {
    late List<RequestOptions> requests;
    late List<Object?> pages;
    late BangumiCollectionService service;

    setUp(() {
      final dio = Dio(BaseOptions(baseUrl: 'https://api.bgm.tv'));
      addTearDown(() => dio.close(force: true));
      requests = [];
      pages = [];
      // 在发出请求前提供固定响应，整个测试无需令牌和网络连接。
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (request, handler) {
            requests.add(request);
            if (pages.isEmpty) {
              handler.reject(DioException(requestOptions: request));
              return;
            }
            handler.resolve(
              Response<Object?>(
                requestOptions: request,
                data: pages.removeAt(0),
                statusCode: 200,
              ),
            );
          },
        ),
      );
      service = BangumiCollectionService(dio);
    });

    test('按用户和状态查询，保留接口顺序并按原始条数翻页去重', () async {
      pages.addAll([
        {
          'data': [_entry(4), null, _entry(6)],
          'total': 5,
          'offset': 0,
        },
        {
          'data': [_entry(6), _entry(2)],
          'total': 5,
          'offset': 3,
        },
      ]);
      final result = await service.fetch('https://bgm.tv/anime/list/viewer', 3);
      expect(result.map((item) => item.subjectId), [4, 6, 2]);
      expect(requests, hasLength(2));
      expect(requests.first.method, 'GET');
      expect(requests.first.path, '/v0/users/viewer/collections');
      expect(requests.first.queryParameters, {
        'subject_type': 2,
        'type': 3,
        'limit': 50,
        'offset': 0,
      });
      expect(requests.last.queryParameters['offset'], 3);
      expect(result.clear, throwsUnsupportedError);
    });

    test('用中文名、站点评分与个人观看进度，优先加载安全封面', () async {
      pages.add({
        'data': [
          _entry(
            7,
            details: {
              'name_cn': '  中文标题  ',
              'images': {
                'common': 'https://lain.bgm.tv/pic/cover/c/7.jpg',
                'large': 'http://lain.bgm.tv/pic/cover/l/7.jpg',
              },
              'short_summary': ' 简介 ',
              'date': '2026-10-09',
              'score': 7.1,
              'eps': 12,
            },
          ),
        ],
      });
      final item = (await service.fetch('viewer', 3)).single;
      expect(item.title, '中文标题');
      expect(item.originalTitle, '原名7');
      expect(item.summary, '简介');
      expect(item.coverUrl, 'https://lain.bgm.tv/r/800/pic/cover/l/7.jpg');
      expect(item.score, 7.1);
      expect(item.date, '2026-10-09');
      expect(item.watched, 4);
      expect(item.total, 12);
    });

    test('跳过无效条目，缺少可选信息时用原名和空值兜底', () async {
      pages.add({
        'data': [
          _entry(-1),
          {..._entry(1), 'type': 2},
          {..._entry(2), 'subject_type': 1},
          {..._entry(3), 'subject_id': 4},
          _entry(4, details: {'type': 6}),
          _entry(5, details: {'name': ''}),
          {'subject': null},
          {
            'subject': {
              'id': 6,
              'name_cn': ' ',
              'name': '原名',
              'images': {
                'common': 'https://localhost/secret',
                'large': 'https://bad.example@lain.bgm.tv/cover.jpg',
                'small': 'ftp://lain.bgm.tv/image',
              },
              'score': 11,
              'eps': -3,
              'date': '未知',
            },
          },
        ],
      });
      final item = (await service.fetch('viewer', 3)).single;
      expect(item.subjectId, 6);
      expect(item.title, '原名');
      expect(item.coverUrl, isNull);
      expect(item.score, isNull);
      expect(item.watched, 0);
      expect(item.total, 0);
      expect(item.date, isNull);
    });

    test('首选封面不可用时回退到可信的其他尺寸，零分不展示', () async {
      pages.add({
        'data': [
          _entry(
            8,
            details: {
              'score': 0,
              'images': {
                'common': 'https://lain.bgm.tv:1234/invalid.jpg',
                'medium': 'https://lain.bgm.tv/pic/cover/m/8.jpg',
              },
            },
          ),
        ],
      });
      final item = (await service.fetch('viewer', 3)).single;
      expect(item.coverUrl, 'https://lain.bgm.tv/r/800/pic/cover/l/8.jpg');
      expect(item.score, isNull);
    });

    test('即使缺少总数也会取完满页之后的条目', () async {
      pages.addAll([
        {'data': List.generate(50, (index) => _entry(index + 1))},
        {
          'data': [_entry(51)],
        },
      ]);
      final result = await service.fetch('viewer', 3);
      expect(result, hasLength(51));
      expect(requests.last.queryParameters['offset'], 50);
    });

    test('返回空收藏时结束分页，支持所有有效状态', () async {
      for (var type = 1; type <= 5; type++) {
        pages.add({'data': [], 'total': 0});
        expect(await service.fetch('viewer', type), isEmpty);
        expect(requests.last.queryParameters['type'], type);
      }
    });

    test('无效用户或状态不发出请求', () async {
      await expectLater(service.fetch('a/b', 3), throwsArgumentError);
      await expectLater(service.fetch('viewer', 0), throwsArgumentError);
      await expectLater(service.fetch('viewer', 6), throwsArgumentError);
      expect(requests, isEmpty);
    });

    test('错误响应及无进展分页以异常结束，网络错误保留原类型', () async {
      for (final page in [
        null,
        {'data': '无效'},
        {'data': [], 'total': -1},
        {'data': [], 'offset': 1},
      ]) {
        pages.add(page);
        await expectLater(service.fetch('viewer', 3), throwsFormatException);
      }
      pages.addAll([
        {
          'data': [_entry(1)],
          'total': 10,
        },
        {
          'data': [_entry(1)],
          'total': 10,
        },
      ]);
      await expectLater(service.fetch('viewer', 3), throwsFormatException);
      await expectLater(
        service.fetch('viewer', 3),
        throwsA(isA<DioException>()),
      );
    });
  });
}
