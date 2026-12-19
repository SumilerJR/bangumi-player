import 'dart:async';

import 'package:bangumi_player/core/database/app_database.dart';
import 'package:bangumi_player/features/library/data/local_anime_index.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  late ProviderContainer container;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    container = ProviderContainer.test(
      overrides: [appDatabaseProvider.overrideWithValue(db)],
    );
  });

  Future<int> addFile(
    String name,
    int? subjectId, {
    double? episode,
    String folder = '本地',
  }) {
    return db
        .into(db.localMediaFiles)
        .insert(
          LocalMediaFilesCompanion.insert(
            filePath: '/$folder/$name',
            fileName: name,
            fileSize: 1024,
            fileHash16mb: 'd41d8cd98f00b204e9800998ecf8427e',
            bgmSubjectId: Value(subjectId),
            episodeSort: Value(episode),
          ),
        );
  }

  // 订阅会保持自动释放的提供器存活，直到内存数据库返回首批数据。
  Future<Map<int, List<LocalMediaFile>>> readIndex() =>
      container.listen(localAnimeIndexProvider.future, (_, _) {}).read();

  test('仅按有效条目编号关联，同名文件不串番，未映射单集仍可选播', () async {
    await addFile('第 1 集.mkv', null);
    await addFile('第 2 集.mkv', 0);
    await addFile('第 3 集.mkv', -1);
    final first = await addFile('第 1 集.mkv', 12, folder: '第一季');
    final second = await addFile('第 1 集.mkv', 123, folder: '第二季');

    final index = await readIndex();
    expect(index.keys, unorderedEquals([12, 123]));
    expect(index[12]!.single.id, first);
    expect(index[123]!.single.id, second);
  });

  test('按数值排列话数，同话以文件名和路径区分，异常话数后置', () async {
    await addFile('A.mkv', 1);
    await addFile('B.mkv', 1, episode: -1);
    await addFile('10.mkv', 1, episode: 10);
    await addFile('2.5.mkv', 1, episode: 2.5);
    await addFile('2b.mkv', 1, episode: 2);
    await addFile('2a.mkv', 1, episode: 2, folder: 'B');
    await addFile('2a.mkv', 1, episode: 2, folder: 'A');
    await addFile('序章.mkv', 1, episode: 0);

    final index = await readIndex();
    expect(index[1]!.map((file) => file.filePath), [
      '/本地/序章.mkv',
      '/A/2a.mkv',
      '/B/2a.mkv',
      '/本地/2b.mkv',
      '/本地/2.5.mkv',
      '/本地/10.mkv',
      '/本地/A.mkv',
      '/本地/B.mkv',
    ]);
  });

  test('重新绑定后同一订阅立即更新，旧条目不再显示该文件', () async {
    final id = await addFile('第 1 集.mkv', 12);
    final updated = Completer<Map<int, List<LocalMediaFile>>>();
    container.listen(localAnimeIndexProvider, (previous, next) {
      if (previous?.hasValue == true && next.hasValue && !updated.isCompleted) {
        updated.complete(next.requireValue);
      }
    });
    final original = await container.read(localAnimeIndexProvider.future);
    expect(original.keys, [12]);

    await (db.update(db.localMediaFiles)..where((file) => file.id.equals(id)))
        .write(const LocalMediaFilesCompanion(bgmSubjectId: Value(123)));
    final index = await updated.future;
    expect(index.keys, [123]);
    expect(index[123]!.single.id, id);
    expect(original.keys, [12]);
  });
}
