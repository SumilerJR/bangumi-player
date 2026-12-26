import 'package:bangumi_player/core/database/app_database.dart';
import 'package:bangumi_player/features/bangumi/data/bangumi_api_service.dart';
import 'package:bangumi_player/features/bangumi/domain/bangumi_models.dart';
import 'package:bangumi_player/features/library/data/library_repository.dart';
import 'package:bangumi_player/features/library/data/library_scanner.dart';
import 'package:bangumi_player/features/library/domain/episode_match.dart';
import 'package:bangumi_player/features/library/presentation/binding_dialog.dart';
import 'package:bangumi_player/features/library/presentation/file_episode_binding_dialogs.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/desktop_drop.dart';

const _anime = BangumiSubject(id: 23, name: '测试作品', date: '2024-10-01');
const _video = ScannedVideoFile(
  filePath: '/番剧/测试作品 [25].mkv',
  fileName: '测试作品 [25].mkv',
  fileSize: 1,
  parsedEpisode: 25,
);

class _Catalog extends Fake implements BangumiApiService {
  final queries = <String>[];
  @override
  Future<BangumiSubject> getSubject(int subjectId) async =>
      BangumiSubject(id: subjectId, name: '测试作品 #$subjectId');

  @override
  Future<List<BangumiSubject>> searchAnime(String input) async {
    queries.add(input);
    return [_anime];
  }

  @override
  Future<List<BangumiEpisode>> getMainEpisodes(int subjectId) async => [
    BangumiEpisode(id: 22, subjectId: subjectId, type: 0, sort: 1, name: '重逢'),
  ];

  @override
  Future<List<BangumiEpisode>> getSpecialEpisodes(int subjectId) async => [
    BangumiEpisode(id: 99, subjectId: subjectId, type: 1, sort: 1, name: '特别篇'),
  ];
}

class _Library extends Fake implements LibraryRepository {
  _Library({this.expectedOffset = -24, this.unmatchedFiles = const []});

  @override
  final _Catalog catalog = _Catalog();
  final int? expectedOffset;
  final List<LocalMediaFile> unmatchedFiles;
  int confirmations = 0;
  Map<String, BangumiEpisode?> lastManualSelections = const {};
  (String, int, int)? lastSingleBind;

  @override
  Future<LibrarySnapshot> loadSnapshot() async => LibrarySnapshot(
    folders: const [],
    animeGroups: const [],
    unmatchedFiles: unmatchedFiles,
  );
  @override
  Future<List<VideoGroup>> inspect(String path) async =>
      VideoGroup.split([_video]);
  @override
  Future<int> confirm(
    VideoGroup group,
    BangumiSubject subject,
    List<BangumiEpisode> episodes,
    int offset, {
    Map<String, BangumiEpisode?> manualSelections = const {},
  }) async {
    if (expectedOffset != null) {
      expect(offset, expectedOffset);
    }
    expect(subject.id, 23);
    lastManualSelections = manualSelections;
    confirmations++;
    return 1;
  }

  @override
  Future<void> bindSingleFileToEpisode({
    required String filePath,
    required BangumiSubject subject,
    required BangumiEpisode episode,
  }) async {
    lastSingleBind = (filePath, subject.id, episode.id);
  }
}

Future<_Library> _open(
  WidgetTester tester, {
  bool manual = false,
  List<ScannedVideoFile>? videos,
  int? expectedOffset = -24,
}) async {
  final library = _Library(expectedOffset: expectedOffset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [libraryRepositoryProvider.overrideWithValue(library)],
      child: MaterialApp(
        home: Scaffold(
          body: Consumer(
            builder: (context, ref, _) {
              return TextButton(
                onPressed: () => showBindingDialog(
                  context,
                  ref,
                  subject: manual ? _anime : null,
                  groups: manual ? null : VideoGroup.split(videos ?? [_video]),
                ),
                child: const Text('打开'),
              );
            },
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('打开'));
  await tester.pumpAndSettle();
  return library;
}

void main() {
  setUpDesktopDropForTests();
  testWidgets('自动提取作品名，未确认时关闭预览不保存', (tester) async {
    final library = await _open(tester);
    expect(library.catalog.queries, ['测试作品']);
    expect(find.text('确认关联 0 个'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, '-24');
    await tester.pumpAndSettle();
    expect(find.textContaining('重逢'), findsOneWidget);
    await tester.tap(find.byTooltip('关闭'));
    await tester.pumpAndSettle();
    expect(library.confirmations, 0);
  });

  testWidgets('追番页指定作品后直接匹配剧集，确认才保存', (tester) async {
    tester.view.physicalSize = const Size(390, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final library = await _open(tester, manual: true);
    await tester.enterText(find.byType(TextField).first, '/番剧');
    await tester.tap(find.text('扫描'));
    await tester.pumpAndSettle();
    expect(library.catalog.queries, isEmpty);
    await tester.enterText(find.byType(TextField).last, '-24');
    await tester.pumpAndSettle();
    expect(library.confirmations, 0);
    await tester.tap(find.text('确认关联 1 个'));
    await tester.pumpAndSettle();
    expect(library.confirmations, 1);
    expect(find.text('关联本地目录'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 4));
  });

  testWidgets('OVA.mp4 等自动跳过文件支持在预览中手动选择正片或 SP 剧集后确认关联', (tester) async {
    const ovaVideo = ScannedVideoFile(
      filePath: '/Users/sumiler/Movies/OVA.mp4',
      fileName: 'OVA.mp4',
      fileSize: 1024,
      parsedEpisode: null,
    );
    final library = await _open(
      tester,
      videos: const [ovaVideo],
      expectedOffset: 0,
    );

    expect(find.text('跳过 · 特典或多集文件'), findsOneWidget);
    expect(find.text('手动选择剧集'), findsOneWidget);
    expect(find.text('确认关联 0 个'), findsOneWidget);

    // 点击右侧「手动选择剧集」弹窗并选择「第 1 话  重逢」
    await tester.tap(find.text('手动选择剧集'));
    await tester.pumpAndSettle();
    expect(find.text('SP 1  特别篇'), findsOneWidget);
    await tester.tap(find.text('第 1 话  重逢'));
    await tester.pumpAndSettle();

    expect(find.text('手动指定'), findsOneWidget);
    expect(find.text('确认关联 1 个'), findsOneWidget);

    // 点击「重置手动」可一键恢复自动跳过态
    await tester.tap(find.text('重置手动'));
    await tester.pumpAndSettle();
    expect(find.text('确认关联 0 个'), findsOneWidget);

    // 再次手动选择 SP 剧集并确认关联
    await tester.tap(find.text('手动选择剧集'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('SP 1  特别篇'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('确认关联 1 个'));
    await tester.pumpAndSettle();

    expect(library.confirmations, 1);
    expect(library.lastManualSelections[ovaVideo.filePath]?.id, 99);
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 4));
  });

  testWidgets('单文件手动绑定弹窗：支持直接输入条目编号精准定位作品与剧集', (tester) async {
    const ovaFile = LocalMediaFile(
      id: 1,
      filePath: '/Users/sumiler/Movies/OVA.mp4',
      fileName: 'OVA.mp4',
      fileSize: 1024,
      fileHash16mb: 'abc',
      durationMs: 0,
      lastPositionMs: 0,
      matchSource: 'auto',
      bgmSynced: false,
    );
    final library = _Library();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [libraryRepositoryProvider.overrideWithValue(library)],
        child: MaterialApp(
          home: Scaffold(
            body: Consumer(
              builder: (context, ref, _) => TextButton(
                onPressed: () =>
                    showSingleFileBindDialog(context, ref, file: ovaFile),
                child: const Text('单文件绑定'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('单文件绑定'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).first, '77756');
    await tester.tap(find.byTooltip('搜索作品'));
    await tester.pumpAndSettle();

    expect(find.textContaining('测试作品 #77756'), findsOneWidget);
    await tester.tap(find.text('确认绑定'));
    await tester.pumpAndSettle();

    expect(library.lastSingleBind, ('/Users/sumiler/Movies/OVA.mp4', 77756, 22));
    await tester.pump(const Duration(seconds: 4));
  });

  testWidgets('单集绑定文件弹窗：可直接从本地媒体库未关联列表中点选文件完成绑定', (tester) async {
    const ovaFile = LocalMediaFile(
      id: 1,
      filePath: '/Users/sumiler/Movies/OVA.mp4',
      fileName: 'OVA.mp4',
      fileSize: 1024,
      fileHash16mb: 'abc',
      durationMs: 0,
      lastPositionMs: 0,
      matchSource: 'auto',
      bgmSynced: false,
    );
    final library = _Library(unmatchedFiles: const [ovaFile]);
    const ep1 = BangumiEpisode(
      id: 294007,
      subjectId: 23,
      type: 0,
      sort: 1,
      name: '送礼的学生会',
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [libraryRepositoryProvider.overrideWithValue(library)],
        child: MaterialApp(
          home: Scaffold(
            body: Consumer(
              builder: (context, ref, _) => TextButton(
                onPressed: () => showBindFileToEpisodeDialog(
                  context,
                  ref,
                  subject: _anime,
                  episode: ep1,
                ),
                child: const Text('单集绑定'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('单集绑定'));
    await tester.pumpAndSettle();

    expect(find.text('OVA.mp4'), findsOneWidget);
    await tester.tap(find.text('OVA.mp4'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('确认绑定'));
    await tester.pumpAndSettle();

    expect(
      library.lastSingleBind,
      ('/Users/sumiler/Movies/OVA.mp4', 23, 294007),
    );
    await tester.pump(const Duration(seconds: 4));
  });
}
