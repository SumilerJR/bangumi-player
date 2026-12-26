import 'package:bangumi_player/core/database/app_database.dart';
import 'package:bangumi_player/features/bangumi/data/bangumi_api_service.dart';
import 'package:bangumi_player/features/bangumi/data/bangumi_subject_detail_service.dart';
import 'package:bangumi_player/features/bangumi/domain/bangumi_models.dart';
import 'package:bangumi_player/features/bangumi/domain/bangumi_subject_detail.dart';
import 'package:bangumi_player/features/bangumi/presentation/collection_providers.dart';
import 'package:bangumi_player/features/bangumi/presentation/subject_detail_page.dart';
import 'package:bangumi_player/features/library/data/local_anime_index.dart';
import 'package:bangumi_player/features/library/presentation/local_episode_tile.dart';
import 'package:bangumi_player/features/settings/data/settings_repository.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _FakeSettingsRepo extends Fake implements SettingsRepository {
  @override
  Future<String> loadBangumiToken() async => 'pat_test_token';
}

class _NullAccount extends CollectionAccount {
  @override
  Future<String?> build() async => null;
}

LocalMediaFile _makeFile({
  required int id,
  required double sort,
  required String fileName,
  int durationMs = 1440000,
  int lastPositionMs = 0,
  int? bgmEpisodeId,
  DateTime? lastPlayedAt,
}) {
  return LocalMediaFile(
    id: id,
    filePath: '/Users/demo/Movies/DarkSummoner/$fileName',
    fileName: fileName,
    fileSize: 512000000,
    fileHash16mb: 'hash_$id',
    durationMs: durationMs,
    lastPositionMs: lastPositionMs,
    bgmSubjectId: 400001,
    bgmEpisodeId: bgmEpisodeId,
    episodeSort: sort,
    matchSource: 'auto',
    bgmSynced: false,
    lastPlayedAt: lastPlayedAt,
  );
}

void main() {
  group('本地观看进度模型与视频标签提取', () {
    test('LocalMediaProgress 正确区分未播放、观看中与已看完并计算剩余时长', () {
      final unstarted = _makeFile(
        id: 1,
        sort: 1,
        fileName: 'ep01.mkv',
        lastPositionMs: 1200,
      );
      final prog0 = LocalMediaProgress.of(unstarted);
      expect(prog0.hasStarted, isFalse);
      expect(prog0.ratio, isNull);
      expect(prog0.summaryLabel, '未播放 · 24:00');

      final watching = _makeFile(
        id: 2,
        sort: 2,
        fileName: 'ep02.mkv',
        durationMs: 1440000, // 24:00
        lastPositionMs: 748800, // 12:28 -> 52%
      );
      final prog52 = LocalMediaProgress.of(watching);
      expect(prog52.isInProgress, isTrue);
      expect(prog52.isCompleted, isFalse);
      expect(prog52.percent, 52);
      expect(prog52.summaryLabel, contains('已看 52%'));
      expect(prog52.summaryLabel, contains('12:28 / 24:00'));
      expect(prog52.summaryLabel, contains('剩 12 分钟'));

      final finished = _makeFile(
        id: 3,
        sort: 3,
        fileName: 'ep03.mkv',
        durationMs: 1440000,
        lastPositionMs: 1368000, // 95%
      );
      final prog95 = LocalMediaProgress.of(finished);
      expect(prog95.isCompleted, isTrue);
      expect(prog95.isInProgress, isFalse);
      expect(prog95.summaryLabel, '已看完 · 24:00');
    });

    test('extractVideoMediaTags 精准提取分辨率、片源、位深、编码与字幕标签', () {
      expect(
        extractVideoMediaTags(
          '[LoliHouse] Dark Summoner to Dekiteiru - 01 [WebRip 1080p HEVC-10bit AAC].mkv',
        ),
        ['1080p', 'WebRip', '10bit', 'HEVC'],
      );
      expect(
        extractVideoMediaTags(
          '[VCB-Studio] Frieren [01][Ma10p_2160p][x265_flac].mkv',
        ),
        ['4K', '10bit', 'HEVC', 'FLAC'],
      );
    });
  });

  group('SubjectDetailPage 融合详单视图（方案 A）', () {
    testWidgets('支持详单默认视图、完整文件名、整行背景进度填充、智能续播、就地点格子与格子/详单切换',
        (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1280, 960);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final publicDio = Dio();
      final authDio = Dio();
      addTearDown(() {
        publicDio.close(force: true);
        authDio.close(force: true);
      });

      final putPaths = <String>[];

      publicDio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            if (options.path == '/v0/subjects/400001') {
              handler.resolve(
                Response<Map<String, dynamic>>(
                  requestOptions: options,
                  data: {
                    'id': 400001,
                    'name': 'Dark Summoner to Dekiteiru',
                    'name_cn': '黑暗召唤师在地下恋爱中',
                    'date': '2026-04-01',
                    'platform': 'TV',
                    'eps': 4,
                    'total_episodes': 4,
                  },
                ),
              );
              return;
            }
            handler.resolve(
              Response<List<dynamic>>(requestOptions: options, data: const []),
            );
          },
        ),
      );

      authDio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            if (options.method == 'PUT') {
              putPaths.add(options.path);
              handler.resolve(
                Response<void>(requestOptions: options, statusCode: 204),
              );
              return;
            }
            if (options.method == 'GET' && options.path == '/v0/me') {
              handler.resolve(
                Response<Map<String, dynamic>>(
                  requestOptions: options,
                  data: {'id': 10, 'username': 'tester'},
                ),
              );
              return;
            }
            if (options.method == 'GET' &&
                options.path == '/v0/users/tester/collections/400001') {
              handler.resolve(
                Response<Map<String, dynamic>>(
                  requestOptions: options,
                  data: {
                    'subject_id': 400001,
                    'subject_type': 2,
                    'type': BangumiCollectionType.doing,
                    'rate': 0,
                    'ep_status': 1,
                  },
                ),
              );
              return;
            }
            if (options.method == 'GET' &&
                options.path == '/v0/users/-/collections/400001/episodes') {
              handler.resolve(
                Response<Map<String, dynamic>>(
                  requestOptions: options,
                  data: {
                    'total': 4,
                    'data': [
                      for (var i = 1; i <= 4; i++)
                        {
                          'type': i == 1
                              ? BangumiEpisodeStatus.watched
                              : BangumiEpisodeStatus.none,
                          'episode': {
                            'id': 8000 + i,
                            'subject_id': 400001,
                            'type': 0,
                            'sort': i,
                            'name': 'Episode $i',
                            'name_cn': '第$i话 黑暗召唤师与冒险',
                            'airdate': '2026-04-0$i',
                            'duration': '24m',
                          },
                        },
                    ],
                  },
                ),
              );
              return;
            }
            handler.resolve(
              Response<void>(requestOptions: options, statusCode: 204),
            );
          },
        ),
      );

      final detailService = BangumiSubjectDetailService(
        publicDio: publicDio,
        authDio: authDio,
        settingsRepo: _FakeSettingsRepo(),
      );

      const ep2FullName =
          '[LoliHouse] Dark Summoner to Dekiteiru - 02 [WebRip 1080p HEVC-10bit AAC][简日内封].mkv';
      final localFiles = [
        _makeFile(
          id: 1,
          sort: 1,
          bgmEpisodeId: 8001,
          fileName:
              '[LoliHouse] Dark Summoner to Dekiteiru - 01 [WebRip 1080p HEVC-10bit AAC].mkv',
          durationMs: 1440000,
          lastPositionMs: 1368000, // 95%
          lastPlayedAt: DateTime(2026, 4, 2),
        ),
        _makeFile(
          id: 2,
          sort: 2,
          bgmEpisodeId: 8002,
          fileName: ep2FullName,
          durationMs: 1440000,
          lastPositionMs: 748800, // 52%
          lastPlayedAt: DateTime(2026, 4, 3),
        ),
        _makeFile(
          id: 3,
          sort: 3,
          bgmEpisodeId: 8003,
          fileName:
              '[LoliHouse] Dark Summoner to Dekiteiru - 03 [WebRip 1080p HEVC-10bit AAC].mkv',
          durationMs: 1440000,
          lastPositionMs: 0,
        ),
      ];

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            publicBangumiDioProvider.overrideWithValue(publicDio),
            bangumiDioProvider.overrideWithValue(authDio),
            bangumiSubjectDetailServiceProvider.overrideWithValue(
              detailService,
            ),
            collectionAccountProvider.overrideWith(_NullAccount.new),
            localAnimeIndexProvider.overrideWith(
              (_) => Stream.value({400001: localFiles}),
            ),
          ],
          child: const MaterialApp(
            home: SubjectDetailPage(
              subjectId: 400001,
              initialEpisodeViewMode: SubjectEpisodeViewMode.list,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 1. 顶部智能续播条自动选中正在观看的第 2 话（12:28 / 52%）并显示本地目录
      expect(find.text('第 2 话 · 继续播放 12:28 (52%)'), findsOneWidget);
      expect(find.text('/Users/demo/Movies/DarkSummoner'), findsOneWidget);

      // 2. 完整长文件名与规格标签展示，同时渲染 95% / 52% 整行背景进度条
      expect(find.text(ep2FullName), findsOneWidget);
      expect(find.text('1080p'), findsWidgets);
      expect(find.text('WebRip'), findsWidgets);
      expect(find.byKey(const ValueKey('row_progress_fill_95')), findsOneWidget);
      expect(find.byKey(const ValueKey('row_progress_fill_52')), findsOneWidget);

      // 3. 第 4 话暂无本地片源时显示「绑定文件」入口
      expect(find.text('绑定文件'), findsOneWidget);

      // 4. 在详单行右侧直接点击「点格子」将第 2 话标记为看过
      await tester.tap(find.byKey(const ValueKey('episode_checkin_8002')));
      await tester.pumpAndSettle();
      expect(
        putPaths.contains('/v0/users/-/collections/-/episodes/8002'),
        isTrue,
      );
      expect(find.text('已看 2 / 4 话'), findsOneWidget);

      // 5. 筛选胶囊「观看中 (1)」只保留第 2 话
      await tester.tap(find.text('观看中 (1)'));
      await tester.pumpAndSettle();
      expect(find.text(ep2FullName), findsOneWidget);
      expect(find.text('绑定文件'), findsNothing);

      // 切回「全部 (4)」并切换到「格子」视图
      await tester.tap(find.text('全部 (4)'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('格子'));
      await tester.pumpAndSettle();
      expect(find.text('04'), findsOneWidget);
      expect(find.text(ep2FullName), findsNothing);
    });
  });
}
