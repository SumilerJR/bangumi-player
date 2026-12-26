import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart';
import '../../bangumi/data/bangumi_repository.dart';
import '../data/library_repository.dart';

class LibraryViewState {
  const LibraryViewState({
    required this.snapshot,
    this.isScanning = false,
    this.scanStatus,
  });

  final LibrarySnapshot snapshot;
  final bool isScanning;
  final String? scanStatus;

  LibraryViewState copyWith({
    LibrarySnapshot? snapshot,
    bool? isScanning,
    String? scanStatus,
    bool clearScanStatus = false,
  }) {
    return LibraryViewState(
      snapshot: snapshot ?? this.snapshot,
      isScanning: isScanning ?? this.isScanning,
      scanStatus: clearScanStatus ? null : (scanStatus ?? this.scanStatus),
    );
  }
}

final libraryControllerProvider =
    AsyncNotifierProvider<LibraryController, LibraryViewState>(
      LibraryController.new,
    );

class LibraryController extends AsyncNotifier<LibraryViewState> {
  @override
  Future<LibraryViewState> build() async {
    // Opportunistically replay offline Bangumi sync queue on startup.
    Future<void>.microtask(() async {
      try {
        await ref.read(bangumiRepositoryProvider).replaySyncQueue();
      } catch (_) {}
    });

    final repo = ref.read(libraryRepositoryProvider);
    // 非测试环境下自动清理已被系统删除的失效视频记录（外接未挂载卷除外）
    if (!Platform.environment.containsKey('FLUTTER_TEST')) {
      try {
        await repo.pruneMissingFiles();
      } catch (_) {}
    }

    final snapshot = await repo.loadSnapshot();
    return LibraryViewState(snapshot: snapshot);
  }

  Future<void> reload() async {
    final snapshot = await ref.read(libraryRepositoryProvider).loadSnapshot();
    final current = state.asData?.value;
    state = AsyncData(
      (current ?? LibraryViewState(snapshot: snapshot)).copyWith(
        snapshot: snapshot,
      ),
    );
  }

  Future<String?> addAndScanFolder(String folderPath) async {
    if (state.asData?.value.isScanning == true) return null;
    final repo = ref.read(libraryRepositoryProvider);
    try {
      final folder = await repo.addFolder(folderPath);
      return await _scanAndSilentScrape([folder]);
    } on FormatException catch (e) {
      final current = await future;
      state = AsyncData(current.copyWith(scanStatus: e.message));
      return e.message;
    }
  }

  Future<void> removeFolder(int folderId) async {
    await ref.read(libraryRepositoryProvider).removeFolder(folderId);
    await reload();
  }

  /// 刷新媒体库：清理磁盘已删除记录 + 重扫所有已添加目录 + 对新增未关联组静默自动刮削（全程不弹窗）。
  Future<String?> rescanAll() async {
    final current = state.asData?.value;
    if (current == null || current.isScanning) return null;
    return _scanAndSilentScrape(current.snapshot.folders);
  }

  /// 仅对当前未关联视频执行无弹窗静默自动刮削，并顺带清理失效文件记录。
  Future<String?> autoScrapeUnmatched() async {
    final current = state.asData?.value;
    if (current == null || current.isScanning) return null;

    final repo = ref.read(libraryRepositoryProvider);
    state = AsyncData(
      current.copyWith(isScanning: true, scanStatus: '正在后台自动刮削未关联视频…'),
    );

    try {
      final pruned = await repo.pruneMissingFiles();
      final summary = await repo.autoScrapePending(
        onProgress: (status) {
          final cur = state.asData?.value;
          if (cur != null) {
            state = AsyncData(cur.copyWith(scanStatus: status));
          }
        },
      );
      final updated = await repo.loadSnapshot();
      state = AsyncData(
        LibraryViewState(
          snapshot: updated,
          isScanning: false,
          scanStatus: null,
        ),
      );
      return _formatSummary(pruned: pruned, scrape: summary);
    } catch (e) {
      final updated = await repo.loadSnapshot();
      state = AsyncData(
        LibraryViewState(
          snapshot: updated,
          isScanning: false,
          scanStatus: '自动刮削异常：$e',
        ),
      );
      return '自动刮削异常：$e';
    }
  }

  Future<String?> _scanAndSilentScrape(List<LibraryFolder> folders) async {
    final repo = ref.read(libraryRepositoryProvider);
    final initial =
        state.asData?.value ??
        LibraryViewState(snapshot: await repo.loadSnapshot());

    state = AsyncData(
      initial.copyWith(isScanning: true, scanStatus: '正在扫描本地媒体库…'),
    );

    try {
      final pruned = await repo.pruneMissingFiles();
      for (final folder in folders) {
        await repo.scanFolder(
          folder,
          onProgress: (status) {
            final cur = state.asData?.value;
            if (cur != null) {
              state = AsyncData(cur.copyWith(scanStatus: status));
            }
          },
        );
      }
      final summary = await repo.autoScrapePending(
        onProgress: (status) {
          final cur = state.asData?.value;
          if (cur != null) {
            state = AsyncData(cur.copyWith(scanStatus: status));
          }
        },
      );
      final updated = await repo.loadSnapshot();
      state = AsyncData(
        LibraryViewState(
          snapshot: updated,
          isScanning: false,
          scanStatus: null,
        ),
      );
      return _formatSummary(pruned: pruned, scrape: summary);
    } catch (e) {
      final updated = await repo.loadSnapshot();
      state = AsyncData(
        LibraryViewState(
          snapshot: updated,
          isScanning: false,
          scanStatus: '扫描出现异常：$e',
        ),
      );
      return '扫描出现异常：$e';
    }
  }

  static String _formatSummary({
    required int pruned,
    required AutoScrapeSummary scrape,
  }) {
    final parts = <String>[];
    if (pruned > 0) parts.add('已清理 $pruned 个失效文件');
    if (scrape.matchedFiles > 0) {
      parts.add('自动关联 ${scrape.matchedFiles} 集');
    }
    if (parts.isEmpty) {
      return scrape.remainingFiles > 0
          ? '扫描完成，剩余 ${scrape.remainingFiles} 个视频可手动关联到对应剧集'
          : '本地媒体库已是最新';
    }
    if (scrape.remainingFiles > 0) {
      parts.add('剩余 ${scrape.remainingFiles} 个可手动关联');
    }
    return parts.join(' · ');
  }
}
