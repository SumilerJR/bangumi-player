import 'dart:async';
import 'dart:ffi' as ffi;
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

typedef _SetThreadExecutionStateNative = ffi.Uint32 Function(ffi.Uint32 esFlags);
typedef _SetThreadExecutionStateDart = int Function(int esFlags);

/// 视频播放期间防息屏与防系统空闲休眠管理器：
/// - macOS：通过系统原生 `/usr/bin/caffeinate -di -w <pid>` 保持屏幕常亮，进程退出自动回收；
/// - Windows：通过 `kernel32.dll` 的 `SetThreadExecutionState` 声明 `ES_DISPLAY_REQUIRED`；
/// - 暂停、离开播放页或销毁引擎时立即释放锁，不阻碍正常电源管理。
class PlaybackWakelockManager {
  PlaybackWakelockManager({
    Future<void> Function()? acquireOverride,
    Future<void> Function()? releaseOverride,
    bool? isTestEnvOverride,
  })  : _acquireOverride = acquireOverride,
        _releaseOverride = releaseOverride,
        _isTestEnv = isTestEnvOverride ??
            (!kIsWeb && Platform.environment.containsKey('FLUTTER_TEST'));

  final Future<void> Function()? _acquireOverride;
  final Future<void> Function()? _releaseOverride;
  final bool _isTestEnv;

  bool _isHeld = false;
  bool _isDisposed = false;
  Process? _caffeinateProcess;
  Future<void> _serialChain = Future<void>.value();

  bool get isHeld => _isHeld;

  static const int _esContinuous = 0x80000000;
  static const int _esSystemRequired = 0x00000001;
  static const int _esDisplayRequired = 0x00000002;

  /// 根据当前播放状态幂等申请或释放防息屏锁。
  Future<void> setPlaying(bool isPlaying) {
    if (_isDisposed && isPlaying) return Future<void>.value();
    _serialChain = _serialChain.then((_) async {
      if (isPlaying && !_isDisposed) {
        if (_isHeld) return;
        await _acquire();
        _isHeld = true;
      } else {
        if (!_isHeld) return;
        _isHeld = false;
        await _release();
      }
    });
    return _serialChain;
  }

  Future<void> _acquire() async {
    final override = _acquireOverride;
    if (override != null) {
      await override();
      return;
    }
    if (kIsWeb || _isTestEnv) return;

    if (Platform.isMacOS) {
      try {
        _caffeinateProcess?.kill();
        _caffeinateProcess = await Process.start(
          '/usr/bin/caffeinate',
          ['-di', '-w', '$pid'],
        );
      } catch (_) {}
      return;
    }

    if (Platform.isWindows) {
      _setWindowsExecutionState(
        _esContinuous | _esSystemRequired | _esDisplayRequired,
      );
    }
  }

  Future<void> _release() async {
    final override = _releaseOverride;
    if (override != null) {
      await override();
      return;
    }
    if (kIsWeb || _isTestEnv) return;

    if (Platform.isMacOS) {
      try {
        _caffeinateProcess?.kill();
      } catch (_) {}
      _caffeinateProcess = null;
      return;
    }

    if (Platform.isWindows) {
      _setWindowsExecutionState(_esContinuous);
    }
  }

  void _setWindowsExecutionState(int flags) {
    try {
      final kernel32 = ffi.DynamicLibrary.open('kernel32.dll');
      final setExecState = kernel32.lookupFunction<
          _SetThreadExecutionStateNative,
          _SetThreadExecutionStateDart>('SetThreadExecutionState');
      setExecState(flags);
    } catch (_) {}
  }

  Future<void> dispose() async {
    _isDisposed = true;
    await setPlaying(false);
  }
}

final playbackWakelockProvider = Provider<PlaybackWakelockManager>((ref) {
  final manager = PlaybackWakelockManager();
  ref.onDispose(manager.dispose);
  return manager;
});
