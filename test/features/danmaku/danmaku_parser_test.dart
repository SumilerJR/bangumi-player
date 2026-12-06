import 'dart:convert';

import 'package:bangumi_player/features/danmaku/domain/danmaku_models.dart';
import 'package:bangumi_player/features/danmaku/domain/danmaku_parser.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('DanmakuParser', () {
    test('parses modes, ARGB colors, sorts by time, and ignores invalid items in Isolate', () async {
      final payload = jsonEncode({
        'count': 4,
        'comments': [
          {'cid': 2, 'p': '12.50,5,16711680,userB', 'm': '顶部红色弹幕'},
          {'cid': 1, 'p': '3.25,1,16777215,userA', 'm': '普通白色滚动弹幕'},
          {'cid': 3, 'p': '20.0,4,65280,userC', 'm': '底部绿色弹幕'},
          {'cid': 4, 'p': 'bad_format', 'm': '无效格式应跳过'},
          {'cid': 5, 'p': '5.0,1,16777215,userD', 'm': '   '},
        ],
      });

      final comments = await DanmakuParser.parseCommentsJson(payload);

      expect(comments.length, equals(3));

      expect(comments[0].timeSeconds, equals(3.25));
      expect(comments[0].mode, equals(DanmakuMode.scroll));
      expect(comments[0].colorValue, equals(0xFFFFFFFF));
      expect(comments[0].text, equals('普通白色滚动弹幕'));
      expect(comments[0].userId, equals('userA'));

      expect(comments[1].timeSeconds, equals(12.5));
      expect(comments[1].mode, equals(DanmakuMode.top));
      expect(comments[1].colorValue, equals(0xFFFF0000));
      expect(comments[1].text, equals('顶部红色弹幕'));

      expect(comments[2].timeSeconds, equals(20.0));
      expect(comments[2].mode, equals(DanmakuMode.bottom));
      expect(comments[2].colorValue, equals(0xFF00FF00));
      expect(comments[2].text, equals('底部绿色弹幕'));
    });

    test('returns empty list on blank input', () async {
      expect(await DanmakuParser.parseCommentsJson(''), isEmpty);
    });
  });
}
