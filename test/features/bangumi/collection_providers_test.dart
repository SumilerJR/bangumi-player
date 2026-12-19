import 'dart:convert';
import 'dart:io';

import 'package:bangumi_player/features/bangumi/data/bangumi_collection_service.dart';
import 'package:bangumi_player/features/bangumi/presentation/collection_providers.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// 仅替换文件读写，让测试覆盖真实的用户名校验、保存及重新加载逻辑。
class _MemoryFile extends Fake implements File {
  String? contents;

  @override
  Future<bool> exists() async => contents != null;

  @override
  Future<int> length() async => utf8.encode(contents!).length;

  @override
  Future<String> readAsString({Encoding encoding = utf8}) async => contents!;

  @override
  Future<File> writeAsString(
    String contents, {
    FileMode mode = FileMode.write,
    Encoding encoding = utf8,
    bool flush = false,
  }) async {
    this.contents = contents;
    return this;
  }
}

class _FakeService implements BangumiCollectionService {
  final calls = <(String, int)>[];
  bool offline = false;

  @override
  Future<List<AnimeCollection>> fetch(String username, int type) async {
    calls.add((username, type));
    if (offline) throw const SocketException('测试断网');
    return [AnimeCollection(subjectId: calls.length, title: username)];
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('plugins.flutter.io/path_provider');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late _MemoryFile file;
  late _FakeService service;

  setUp(() {
    file = _MemoryFile();
    service = _FakeService();
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'getApplicationSupportDirectory');
      return '测试目录';
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
  });

  ProviderContainer createContainer() => ProviderContainer.test(
    overrides: [collectionServiceProvider.overrideWithValue(service)],
    retry: (_, _) => null,
  );

  // 即使路径插件发生变化，所有 File 操作仍被限制在当前测试的内存替身中。
  Future<void> withAccount(Future<void> Function(ProviderContainer) body) {
    return IOOverrides.runZoned(() async {
      final container = createContainer();
      await container.read(collectionAccountProvider.future);
      await body(container);
    }, createFile: (_) => file);
  }

  test('保存公开列表链接后重建容器可恢复用户名，清空后不会再发请求', () {
    return withAccount((container) async {
      expect(await container.read(collectionsProvider(3).future), isEmpty);
      expect(service.calls, isEmpty);
      final account = container.read(collectionAccountProvider.notifier);
      await account.select('https://bgm.tv/anime/list/viewer');
      expect(file.contents, 'viewer');

      final restored = createContainer();
      expect(await restored.read(collectionAccountProvider.future), 'viewer');
      final items = await restored.read(collectionsProvider(3).future);
      expect(items.single.title, 'viewer');
      await restored.read(collectionAccountProvider.notifier).select(null);
      expect(await restored.read(collectionsProvider(3).future), isEmpty);
      expect(
        await createContainer().read(collectionAccountProvider.future),
        isNull,
      );
      expect(service.calls, [('viewer', 3)]);
    });
  });

  test('拒绝无效输入且保留原账号，超长偏好文件不予读取', () {
    file.contents = 'x' * 513;
    return withAccount((container) async {
      expect(await container.read(collectionAccountProvider.future), isNull);
      final account = container.read(collectionAccountProvider.notifier);
      await account.select('viewer');
      await expectLater(
        account.select('https://example.org/user/other'),
        throwsArgumentError,
      );
      expect(file.contents, 'viewer');
      expect(await container.read(collectionAccountProvider.future), 'viewer');
    });
  });

  test('换号后在看和想看都重新加载，切回旧账号也不会复用旧数据', () {
    return withAccount((container) async {
      final account = container.read(collectionAccountProvider.notifier);
      for (final name in ['first', 'second', 'first']) {
        await account.select(name);
        for (final type in [3, 1]) {
          final items = await container.read(collectionsProvider(type).future);
          expect(items.single.title, name);
        }
      }
      expect(service.calls, [
        ('first', 3),
        ('first', 1),
        ('second', 3),
        ('second', 1),
        ('first', 3),
        ('first', 1),
      ]);
    });
  });

  test('切换收藏状态复用各自的缓存，手动刷新仅更新当前状态', () {
    return withAccount((container) async {
      await container.read(collectionAccountProvider.notifier).select('viewer');
      final watching = collectionsProvider(3).future;
      final watched = collectionsProvider(2).future;
      final first = await container.read(watching);
      final second = await container.read(watched);
      expect(await container.read(watching), same(first));
      final refreshed = await container.refresh(watching);
      expect(refreshed.single.subjectId, isNot(first.single.subjectId));
      expect(await container.read(watched), same(second));
      expect(service.calls, [('viewer', 3), ('viewer', 2), ('viewer', 3)]);
    });
  });

  test('网络失败不会被误认为空收藏，恢复后可主动重试', () {
    return withAccount((container) async {
      await container.read(collectionAccountProvider.notifier).select('viewer');
      final watching = collectionsProvider(3).future;
      service.offline = true;
      await expectLater(
        container.read(watching),
        throwsA(isA<SocketException>()),
      );
      expect(container.read(collectionsProvider(3)).hasError, isTrue);
      service.offline = false;
      final items = await container.refresh(watching);
      expect(items.single.title, 'viewer');
      expect(service.calls, [('viewer', 3), ('viewer', 3)]);
    });
  });
}
