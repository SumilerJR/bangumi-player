import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../core/database/app_database.dart';
import '../../settings/data/settings_repository.dart';
import '../../settings/presentation/settings_controller.dart';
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
  return BangumiCollectionService(
    ref.watch(publicBangumiDioProvider),
    apiMode: ref.watch(bangumiApiModeProvider),
    authDio: ref.watch(bangumiDioProvider),
    settingsRepo: ref.watch(settingsRepositoryProvider),
  );
});

/// 仅缓存当前账号的五个分组，切换账号或切换 API 模式时全部失效。失败时由用户主动重试。
final collectionsProvider = FutureProvider.family<List<AnimeCollection>, int>((
  ref,
  type,
) async {
  final apiMode = ref.watch(bangumiApiModeProvider);
  if (apiMode.isP1) {
    return ref.watch(collectionServiceProvider).fetch('', type);
  }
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

/// 后台低并发拉取账号全部五种收藏状态（在看 / 想看 / 看过 / 搁置 / 抛弃）并持久化至本地 SQLite。
///
/// 优先使用「我的追番」配置的公开用户名；若未填公开用户名但「设置」中配置了 PAT 令牌，
/// 则通过共享 `/v0/me` 缓存解析用户名。
/// 为避免冷启动并发打爆 `api.bgm.tv` 连接池，采用按序拉取并让出首屏窗口，
/// 同时以 `ref.read` 读取已缓存分组，防止单集刷新「在看」时连带重建全五态同步。
final accountAllCollectionsSyncProvider = FutureProvider<Map<int, int>>(
  (ref) async {
    final apiMode = ref.watch(bangumiApiModeProvider);
    String? username;
    var useCollectionsProvider = false;

    if (apiMode.isP1) {
      // P1 模式统一走鉴权追番接口，未配 PAT 时直接返回空映射，不请求公开接口
      final resolved =
          await ref.read(bangumiAuthUsernameCacheProvider).resolve();
      if (!ref.mounted) return const <int, int>{};
      if (resolved == null || resolved.isEmpty) {
        return const <int, int>{};
      }
      username = resolved;
      useCollectionsProvider = true;
    } else {
      username = ref.watch(collectionAccountProvider).asData?.value;
      useCollectionsProvider = username != null;
      if (username == null) {
        final resolved =
            await ref.read(bangumiAuthUsernameCacheProvider).resolve();
        if (!ref.mounted) return const <int, int>{};
        username = resolved != null ? parseBangumiUsername(resolved) : null;
      }
    }

    if (username == null) return const <int, int>{};

    final service = ref.watch(collectionServiceProvider);
    final isTest = Platform.environment.containsKey('FLUTTER_TEST');
    final byType = <int, List<AnimeCollection>>{};
    final merged = <int, int>{};

    for (var i = 0; i < BangumiCollectionType.allTypes.length; i++) {
      if (!ref.mounted) return const <int, int>{};
      final type = BangumiCollectionType.allTypes[i];
      // 先同步「在看」；其余 4 态在非测试环境下稍作错峰让出首屏与详情页网络带宽
      if (i == 1 && !isTest) {
        await Future<void>.delayed(const Duration(seconds: 2));
        if (!ref.mounted) return const <int, int>{};
      }
      try {
        final list = useCollectionsProvider
            ? await ref.read(collectionsProvider(type).future)
            : await service.fetch(username, type);
        byType[type] = list;
        for (final item in list) {
          merged[item.subjectId] = type;
        }
      } catch (_) {
        byType[type] = const <AnimeCollection>[];
      }
    }

    if (!ref.mounted) return const <int, int>{};
    final hasAnyFetched = byType.values.any((list) => list.isNotEmpty);
    if (hasAnyFetched) {
      await ref
          .read(bangumiLocalStatusStoreProvider)
          .persistAllAccountCollections(byType);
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
