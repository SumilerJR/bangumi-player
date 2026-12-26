import 'dart:io';

import 'package:bangumi_player/features/library/data/library_repository.dart';
import 'package:bangumi_player/features/library/presentation/library_controller.dart';
import 'package:bangumi_player/features/library/presentation/library_drop_target.dart';
import 'package:bangumi_player/features/library/presentation/library_page.dart';
// 统一使用插件自带的文件系统实现，避免依赖测试机的原生文件桥接。
// ignore: depend_on_referenced_packages
import 'package:cross_file_io/cross_file_io.dart';
import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../helpers/desktop_drop.dart';

class _TestLibraryController extends LibraryController {
  final scannedPaths = <String>[];

  @override
  Future<LibraryViewState> build() async => const LibraryViewState(
    snapshot: LibrarySnapshot(folders: [], animeGroups: [], unmatchedFiles: []),
  );

  @override
  Future<String?> addAndScanFolder(String folderPath) async {
    scannedPaths.add(folderPath);
    return null;
  }
}

Future<_TestLibraryController> _mount(WidgetTester tester) async {
  final controller = _TestLibraryController();
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (_, _) =>
            const Scaffold(body: LibraryDropTarget(child: Text('首页'))),
      ),
      GoRoute(path: '/library', builder: (_, _) => const LibraryPage()),
      GoRoute(
        path: '/player',
        builder: (_, state) => Scaffold(body: Text(state.extra as String)),
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [libraryControllerProvider.overrideWith(() => controller)],
      child: MaterialApp.router(routerConfig: router),
    ),
  );
  await tester.pumpAndSettle();
  return controller;
}

Future<void> _drop(WidgetTester tester, List<DropItem> items) async {
  final target = tester.widget<DropTarget>(find.byType(DropTarget));
  await target.onDrop(
    DropDetails(
      items: items,
      localPosition: Offset.zero,
      globalPosition: Offset.zero,
      operation: DropOperation.copy,
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  setUpDesktopDropForTests();
  setUpAll(CrossFileIO.registerWith);

  testWidgets('首页拖入视频可播放，返回后仍在首页', (tester) async {
    final controller = await _mount(tester);
    final path = p.join(Directory.current.path, '番剧 01.MKV');
    final target = tester.widget<DropTarget>(find.byType(DropTarget));
    target.onEnter!(
      DragDetails(
        items: const [DropItemPreview(kind: DropItemKind.file)],
        localPosition: Offset.zero,
        globalPosition: Offset.zero,
      ),
    );
    await tester.pump();
    expect(find.textContaining('松开鼠标'), findsOneWidget);

    await _drop(tester, [DropFileItem.fromPath(path)]);
    expect(find.text(path), findsOneWidget);
    GoRouter.of(tester.element(find.text(path))).pop();
    await tester.pumpAndSettle();
    expect(find.text('首页'), findsOneWidget);
    expect(find.textContaining('松开鼠标'), findsNothing);
    expect(controller.scannedPaths, isEmpty);
  });

  testWidgets('混合拖放时优先切换到媒体库并扫描文件夹，窄窗可展示空白提示', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(260, 220);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final controller = await _mount(tester);
    final path = Directory.current.path;
    await _drop(tester, [
      DropFileItem.fromPath(p.join(path, '番剧.mp4')),
      DropDirectoryItem(
        directory: XDirectory.fileSystem(path: path),
        name: p.basename(path),
        localPath: path,
      ),
    ]);
    expect(controller.scannedPaths, [path]);
    expect(find.text('本地媒体库'), findsOneWidget);
    expect(find.byType(DropTarget), findsOneWidget);
    expect(find.textContaining('拖入单个视频即播'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // 部分桌面系统会将目录作为文件送达，仍应走扫描流程。
    await _drop(tester, [DropFileItem.fromPath(path)]);
    expect(controller.scannedPaths, [path, path]);
  });

  testWidgets('非视频文件保留当前页面并显示提示', (tester) async {
    final controller = await _mount(tester);
    await _drop(tester, [
      DropFileItem.fromPath(p.join(Directory.current.path, '字幕.ass')),
    ]);
    expect(find.text('首页'), findsOneWidget);
    expect(find.textContaining('请拖入本地番剧视频'), findsOneWidget);
    expect(controller.scannedPaths, isEmpty);
  });
}
