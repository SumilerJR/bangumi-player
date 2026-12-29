import 'dart:ffi' as ffi;
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:path/path.dart' as p;
import 'package:window_manager/window_manager.dart';

import 'app/app.dart';
import 'core/constants/app_constants.dart';
import 'core/network/bangumi_image_cache.dart';
import 'core/network/system_proxy_resolver.dart';
import 'core/window/desktop_window_persistence.dart';
import 'features/bangumi/domain/bangumi_models.dart';
import 'features/settings/data/settings_repository.dart';
import 'features/settings/presentation/settings_controller.dart';

typedef _MpvSetWakeupNative = ffi.Void Function(
  ffi.Pointer<ffi.Void> ctx,
  ffi.Pointer<ffi.Void> cb,
  ffi.Pointer<ffi.Void> d,
);
typedef _MpvSetWakeupDart = void Function(
  ffi.Pointer<ffi.Void> ctx,
  ffi.Pointer<ffi.Void> cb,
  ffi.Pointer<ffi.Void> d,
);

ffi.DynamicLibrary? _tryOpenLibmpv() {
  final envPath = Platform.environment['LIBMPV_LIBRARY_PATH'];
  final candidates = <String>[
    if (envPath != null && envPath.isNotEmpty) envPath,
    if (Platform.isMacOS) 'Mpv.framework/Mpv',
    if (Platform.isWindows) ...['libmpv-2.dll', 'mpv-2.dll', 'mpv-1.dll'],
    if (Platform.isLinux) ...['libmpv.so', 'libmpv.so.2', 'libmpv.so.1'],
  ];
  for (final name in candidates) {
    try {
      return ffi.DynamicLibrary.open(name);
    } catch (_) {}
  }
  return null;
}

/// 同步摘除上一轮 Dart Isolate 遗留在 `libmpv` 中的 `NativeCallable` 唤醒回调指针。
///
/// 崩溃根因（来自 macOS DiagnosticReports `Thread */mpv core`）：
/// `media_kit` 使用 Dart 3 `NativeCallable.listener` 向 `libmpv` 注册 `mpv_set_wakeup_callback`。
/// 按大写 `R` (Hot Restart) 时，旧 Dart Isolate 被销毁，其 JIT 回调跳板内存页立即解除映射；
/// 随后 `MediaKit.ensureInitialized()` 向旧 `mpv_handle` 发送 `"quit"`，触发 `mp_shutdown_clients -> send_event -> append_event`
/// 回调已解除映射的旧指针导致 `EXC_BAD_ACCESS (SIGSEGV)`。
/// 因此必须在 `main()` 第一时间同步调用 `mpv_set_wakeup_callback(handle, nullptr, nullptr)` 置空回调。
List<int> _detachDanglingMpvWakeupCallbacksSync() {
  if (!kDebugMode) return const [];
  if (kIsWeb || !(Platform.isMacOS || Platform.isWindows || Platform.isLinux)) {
    return const [];
  }
  try {
    final refFile = File(
      p.join(
        Directory.systemTemp.path,
        'com.alexmercerind.media_kit.NativeReferenceHolder.$pid',
      ),
    );
    if (!refFile.existsSync()) return const [];
    final bufAddr = int.tryParse(refFile.readAsStringSync().trim());
    if (bufAddr == null || bufAddr == 0) return const [];

    final buffer = ffi.Pointer<ffi.IntPtr>.fromAddress(bufAddr);
    final handles = <int>[];
    for (var i = 0; i < 512; i++) {
      final handle = (buffer + i).value;
      if (handle != 0) handles.add(handle);
    }
    if (handles.isEmpty) return const [];

    final dylib = _tryOpenLibmpv();
    if (dylib != null) {
      final setWakeup = dylib
          .lookupFunction<_MpvSetWakeupNative, _MpvSetWakeupDart>(
            'mpv_set_wakeup_callback',
          );
      for (final handle in handles) {
        setWakeup(
          ffi.Pointer<ffi.Void>.fromAddress(handle),
          ffi.nullptr,
          ffi.nullptr,
        );
      }
    }
    return handles;
  } catch (_) {
    return const [];
  }
}

Future<void> _disposeDanglingVideoOutputs(List<int> handles) async {
  if (handles.isEmpty) return;
  const channel = MethodChannel('com.alexmercerind/media_kit_video');
  for (final handle in handles) {
    try {
      await channel.invokeMethod<void>(
        'VideoOutputManager.Dispose',
        {'handle': handle.toString()},
      );
    } catch (_) {}
  }
  await Future<void>.delayed(const Duration(milliseconds: 50));
}

Future<void> main() async {
  final danglingHandles = _detachDanglingMpvWakeupCallbacksSync();
  WidgetsFlutterBinding.ensureInitialized();
  await AppConstants.ensureVersionInitialized();
  BangumiCachedImage.ensureDesktopImageCacheConfigured();
  await _disposeDanglingVideoOutputs(danglingHandles);
  MediaKit.ensureInitialized();
  if (!kIsWeb && (Platform.isMacOS || Platform.isWindows || Platform.isLinux)) {
    await SystemProxyResolver.installGlobalOverrides();
  }

  if (!kIsWeb && (Platform.isMacOS || Platform.isWindows || Platform.isLinux)) {
    final window = WindowManager.instance.getCurrent();
    if (window != null) {
      await DesktopWindowPersistence.instance.configureAndAttach(window);
    }
  }

  var initialApiMode = BangumiApiMode.v0;
  try {
    initialApiMode = (await SettingsRepository().loadBangumiConfig()).apiMode;
  } catch (_) {}

  runApp(
    ProviderScope(
      overrides: [
        initialBangumiApiModeProvider.overrideWithValue(initialApiMode),
      ],
      child: const BangumiPlayerApp(),
    ),
  );
}
