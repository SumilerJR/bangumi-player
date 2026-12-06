import 'package:bangumi_player/core/utils/episode_parser.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('EpisodeParser.parse', () {
    test('parses standard fansub dash-delimited episode numbers', () {
      expect(
        EpisodeParser.parse(
          '[ANi] Sousou no Frieren - 05 [1080P][Baha][WEB-DL][AAC AVC][CHT].mp4',
        ),
        equals(5.0),
      );
    });

    test('parses SxxExx and EP formats including decimal episodes', () {
      expect(
        EpisodeParser.parse('Bocchi.the.Rock.S01E12.1080p.WEB-DL.x265.mkv'),
        equals(12.0),
      );
      expect(
        EpisodeParser.parse('Show_Name_EP12.5_1080p.mkv'),
        equals(12.5),
      );
    });

    test('parses Chinese and Japanese episode markers', () {
      expect(
        EpisodeParser.parse('[LoliHouse] 葬送的芙莉莲 - 第08话 [WebRip 1080p].mkv'),
        equals(8.0),
      );
      expect(
        EpisodeParser.parse('番剧名 第12.5集 1080p.mkv'),
        equals(12.5),
      );
    });

    test('parses bracketed episode numbers with version suffix', () {
      expect(
        EpisodeParser.parse(
          '[VCB-Studio] Violet Evergarden [08v2][Ma10p_1080p][x265_flac].mkv',
        ),
        equals(8.0),
      );
      expect(
        EpisodeParser.parse('【字幕组】某番剧【03】[1080p][A1B2C3D4].mkv'),
        equals(3.0),
      );
    });

    test('ignores resolutions, years, codecs and CRC32 tags', () {
      expect(
        EpisodeParser.parse('Anime Movie 2024 [1080p][HEVC 10bit][A1B2C3D4].mkv'),
        isNull,
      );
      expect(EpisodeParser.parse(''), isNull);
    });
  });
}
