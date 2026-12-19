import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../core/database/app_database.dart';
import '../../settings/data/settings_repository.dart';
import '../data/bangumi_api_service.dart';
import '../data/bangumi_collection_service.dart';
import '../data/bangumi_local_status_store.dart';
import '../domain/bangumi_models.dart';

/// 首页仅保存公开用户名。它与用于点格子的令牌相互独立，切换列表不会更换写入账号。
class CollectionAccount extends AsyncNotifier<String?> {
  Future<File> _preference() async {
    final directory = await getApplicationSupportDirectory();
    return File(p.join(directory.path, 'bangumi_public_username.txt'));
  }

  @override
  Future<String?> build() async {
    final file = await _preference();
    if (!await file.exists() || await file.length() > 512) return null;
    return parseBangumiUsername(await file.readAsString(encoding: utf8));
  }

  Future<void> select(String? username) async {
    final name = username == null ? null : parseBangumiUsername(username);
    if (username != null && name == null) throw ArgumentError('用户名无效');
    final previous = state.asData?.value;
    final file = await _preference();
    await file.writeAsString(name ?? '', encoding: utf8, flush: true);
    if (previous != null && previous != name) {
      await ref
          .read(bangumiLocalStatusStoreProvider)
          .clearAllCollectionStatuses();
    }
    state = AsyncData(name);
  }
}

final collectionAccountProvider =
    AsyncNotifierProvider<CollectionAccount, String?>(CollectionAccount.new);

final collectionServiceProvider = Provider<BangumiCollectionService>((ref) {
  return BangumiCollectionService(ref.watch(publicBangumiDioProvider));
});

/// 仅缓存当前账号的五个分组，切换账号时全部失效。失败时由用户主动重试。
final collectionsProvider = FutureProvider.family<List<AnimeCollection>, int>((
  ref,
  type,
) async {
  final username = ref.watch(collectionAccountProvider).asData?.value;
  if (username == null) return const [];
  return ref.watch(collectionServiceProvider).fetch(username, type);
}, retry: (_, _) => null);

final bangumiLocalStatusStoreProvider = Provider<BangumiLocalStatusStore>((
  ref,
) {
  final isFlutterTest = Platform.environment.containsKey('FLUTTER_TEST');
  return BangumiLocalStatusStore(
    isFlutterTest ? () => null : () => ref.read(appDatabaseProvider),
  );
});

/// 本地 SQLite `anime_subjects` 已持久化的五类收藏状态（冷启动与离线立即可读）。
final localStoredSubjectStatusesProvider = StreamProvider<Map<int, int>>((ref) {
  return ref.watch(bangumiLocalStatusStoreProvider).watchLocalStatuses();
});

/// 后台拉取账号全部五种收藏状态（在看 / 想看 / 看过 / 搁置 / 抛弃）并持久化至本地 SQLite。
///
/// 优先使用「我的追番」配置的公开用户名；若未填公开用户名但「设置」中配置了 PAT 令牌，
/// 则自动解析令牌所属用户名同步五类状态。
final accountAllCollectionsSyncProvider = FutureProvider<Map<int, int>>(
  (ref) async {
    String? username = ref.watch(collectionAccountProvider).asData?.value;
    final usePublicTabs = username != null;

    if (username == null) {
      try {
        final config =
            await ref.read(settingsRepositoryProvider).loadBangumiConfig();
        if (config.hasToken) {
          final me = await ref.read(bangumiApiServiceProvider).getMe();
          username = parseBangumiUsername(me.username);
        }
      } catch (_) {
        username = null;
      }
    }

    if (username == null) return const <int, int>{};

    final service = ref.watch(collectionServiceProvider);
    final entries = await Future.wait(
      BangumiCollectionType.allTypes.map((type) async {
        try {
          final list = usePublicTabs
              ? await ref.watch(collectionsProvider(type).future)
              : await service.fetch(username!, type);
          return MapEntry(type, list);
        } catch (_) {
          return MapEntry(type, const <AnimeCollection>[]);
        }
      }),
    );

    final byType = <int, List<AnimeCollection>>{
      for (final e in entries) e.key: e.value,
    };
    final hasAnyFetched = byType.values.any((list) => list.isNotEmpty);
    if (hasAnyFetched) {
      await ref
          .read(bangumiLocalStatusStoreProvider)
          .persistAllAccountCollections(byType);
    }

    final merged = <int, int>{};
    for (final entry in entries) {
      for (final item in entry.value) {
        merged[item.subjectId] = entry.key;
      }
    }
    return Map<int, int>.unmodifiable(merged);
  },
  retry: (_, _) => null,
);

/// 全局统一番剧收藏状态字典（`bgmSubjectId -> collectionType`：1想看 / 2看过 / 3在看 / 4搁置 / 5抛弃）。
/// 叠加本地 SQLite 持久化底表与远端五态同步结果，供新番放送、季度索引与本地媒体库共享。
final userSubjectStatusesProvider = Provider<Map<int, int>>((ref) {
  final localMap =
      ref.watch(localStoredSubjectStatusesProvider).asData?.value ??
      const <int, int>{};
  final remoteMap =
      ref.watch(accountAllCollectionsSyncProvider).asData?.value ??
      const <int, int>{};
  if (localMap.isEmpty) return remoteMap;
  if (remoteMap.isEmpty) return localMap;
  return Map<int, int>.unmodifiable({...localMap, ...remoteMap});
});
