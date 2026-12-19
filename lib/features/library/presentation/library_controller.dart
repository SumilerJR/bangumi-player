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

    final snapshot = await ref.read(libraryRepositoryProvider).loadSnapshot();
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

  Future<void> addAndScanFolder(String folderPath) async {
    if (state.asData?.value.isScanning == true) return;
    final repo = ref.read(libraryRepositoryProvider);
    try {
      final folder = await repo.addFolder(folderPath);
      await _scanFolders([folder]);
    } on FormatException catch (e) {
      final current = await future;
      state = AsyncData(current.copyWith(scanStatus: e.message));
    }
  }

  Future<void> removeFolder(int folderId) async {
    await ref.read(libraryRepositoryProvider).removeFolder(folderId);
    await reload();
  }

  Future<void> rescanAll() async {
    final current = state.asData?.value;
    if (current == null ||
        current.isScanning ||
        current.snapshot.folders.isEmpty) {
      return;
    }
    await _scanFolders(current.snapshot.folders);
  }

  Future<void> _scanFolders(List<LibraryFolder> folders) async {
    final repo = ref.read(libraryRepositoryProvider);
    final initial =
        state.asData?.value ??
        LibraryViewState(snapshot: await repo.loadSnapshot());

    state = AsyncData(
      initial.copyWith(isScanning: true, scanStatus: '开始扫描本地媒体库…'),
    );

    try {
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
      final updated = await repo.loadSnapshot();
      state = AsyncData(
        LibraryViewState(
          snapshot: updated,
          isScanning: false,
          scanStatus: null,
        ),
      );
    } catch (e) {
      final updated = await repo.loadSnapshot();
      state = AsyncData(
        LibraryViewState(
          snapshot: updated,
          isScanning: false,
          scanStatus: '扫描出现异常：$e',
        ),
      );
    }
  }
}
