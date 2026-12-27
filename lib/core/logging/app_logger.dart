import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// 应用统一日志等级（从低到高）。
///
/// - **开发模式（Debug / Profile）**：默认记录全量 `debug` ~ `error`，输出至控制台并缓冲写入 `logs/app_debug.log`。
/// - **发行版（Release）**：`debug` 与 `info` 在编译期守卫下直接裁剪（零字符串格式化、零写盘），
///   仅记录 `warning` 与 `error` 到带实时大小轮转的 `logs/app_error.log`。
enum AppLogLevel {
  debug('DEBUG'),
  info('INFO'),
  warning('WARN'),
  error('ERROR'),
  off('OFF');

  const AppLogLevel(this.label);

  final String label;
}

typedef LogMessageBuilder = String Function();
typedef LogDirectoryProvider = Future<Directory> Function();
typedef ConsolePrinter = void Function(String line);

/// 可实例化的分级日志记录器，支持：
/// - 开发版 / 发行版分级过滤与懒求值消息构建；
/// - 内存队列 + 防抖批量写盘（避免逐条日志频繁 `open/write/close`）；
/// - 每次刷盘前实时检查单文件体积上限（默认 512 KiB），超限保留单份 `.prev` 备份后轮转。
class AppLoggerInstance {
  AppLoggerInstance({
    bool? isReleaseBuild,
    AppLogLevel? minConsoleLevel,
    AppLogLevel? minFileLevel,
    LogDirectoryProvider? logDirProvider,
    ConsolePrinter? consolePrinter,
    this.maxFileBytes = 512 * 1024,
    this.flushDelay = const Duration(milliseconds: 250),
    bool? fileLoggingEnabled,
    String? fileNameOverride,
  })  : _isReleaseBuild = isReleaseBuild ?? kReleaseMode,
        _minConsoleLevel = minConsoleLevel ??
            ((isReleaseBuild ?? kReleaseMode)
                ? AppLogLevel.off
                : AppLogLevel.debug),
        _minFileLevel = minFileLevel ??
            ((isReleaseBuild ?? kReleaseMode)
                ? AppLogLevel.warning
                : AppLogLevel.debug),
        _logDirProvider = logDirProvider ?? _defaultLogDirectory,
        _consolePrinter = consolePrinter ?? debugPrint,
        _fileLoggingEnabled = fileLoggingEnabled ??
            (!kIsWeb && !Platform.environment.containsKey('FLUTTER_TEST')),
        _fileName = fileNameOverride ??
            ((isReleaseBuild ?? kReleaseMode)
                ? 'app_error.log'
                : 'app_debug.log');

  static Future<Directory> _defaultLogDirectory() async {
    final supportDir = await getApplicationSupportDirectory();
    return Directory(p.join(supportDir.path, 'logs'));
  }

  final bool _isReleaseBuild;
  final AppLogLevel _minConsoleLevel;
  final AppLogLevel _minFileLevel;
  final LogDirectoryProvider _logDirProvider;
  final ConsolePrinter _consolePrinter;
  final int maxFileBytes;
  final Duration flushDelay;
  final bool _fileLoggingEnabled;
  final String _fileName;

  final List<String> _pendingLines = <String>[];
  Timer? _flushTimer;
  Future<void> _writeChain = Future<void>.value();
  File? _resolvedLogFile;
  int _approxFileBytes = 0;

  bool get isReleaseBuild => _isReleaseBuild;
  AppLogLevel get minConsoleLevel => _minConsoleLevel;
  AppLogLevel get minFileLevel => _minFileLevel;
  String? get currentLogFilePath => _resolvedLogFile?.path;

  bool shouldLog(AppLogLevel level) {
    if (level == AppLogLevel.off) return false;
    final toConsole = level.index >= _minConsoleLevel.index;
    final toFile = _fileLoggingEnabled && level.index >= _minFileLevel.index;
    return toConsole || toFile;
  }

  void log(
    AppLogLevel level,
    String tag,
    LogMessageBuilder messageBuilder, {
    Object? error,
    StackTrace? stackTrace,
  }) {
    if (!shouldLog(level)) return;

    final ts = DateTime.now().toIso8601String();
    final msg = messageBuilder();
    final buffer = StringBuffer('[$ts] [${level.label}] [$tag] $msg');
    if (error != null) {
      buffer.write(' | error=$error');
    }
    if (stackTrace != null) {
      buffer.write('\n$stackTrace');
    }
    final formatted = buffer.toString();

    if (level.index >= _minConsoleLevel.index) {
      _consolePrinter(formatted);
    }

    if (_fileLoggingEnabled && level.index >= _minFileLevel.index) {
      _pendingLines.add('$formatted\n');
      // 报错级日志或缓冲积攒到一定条数时尽快落盘，其余按 250ms 合并一次写盘。
      if (level == AppLogLevel.error || _pendingLines.length >= 24) {
        unawaited(flush());
      } else {
        _flushTimer ??= Timer(flushDelay, () {
          _flushTimer = null;
          unawaited(flush());
        });
      }
    }
  }

  void d(String tag, LogMessageBuilder messageBuilder) =>
      log(AppLogLevel.debug, tag, messageBuilder);

  void i(String tag, LogMessageBuilder messageBuilder) =>
      log(AppLogLevel.info, tag, messageBuilder);

  void w(
    String tag,
    LogMessageBuilder messageBuilder, {
    Object? error,
    StackTrace? stackTrace,
  }) =>
      log(
        AppLogLevel.warning,
        tag,
        messageBuilder,
        error: error,
        stackTrace: stackTrace,
      );

  void e(
    String tag,
    LogMessageBuilder messageBuilder, {
    Object? error,
    StackTrace? stackTrace,
  }) =>
      log(
        AppLogLevel.error,
        tag,
        messageBuilder,
        error: error,
        stackTrace: stackTrace,
      );

  /// 立即将内存中的待写日志批量落盘并等待写队列完成（应用退出或单测断言前调用）。
  Future<void> flush() {
    _flushTimer?.cancel();
    _flushTimer = null;
    if (!_fileLoggingEnabled || _pendingLines.isEmpty) {
      return _writeChain;
    }
    final batch = _pendingLines.join();
    _pendingLines.clear();
    final batchBytes = utf8.encode(batch).length;

    _writeChain = _writeChain.then((_) async {
      try {
        var file = _resolvedLogFile;
        if (file == null) {
          final logDir = await _logDirProvider();
          if (!logDir.existsSync()) {
            await logDir.create(recursive: true);
          }
          file = File(p.join(logDir.path, _fileName));
          _resolvedLogFile = file;
          _approxFileBytes = file.existsSync() ? file.lengthSync() : 0;
        }

        if (_approxFileBytes + batchBytes > maxFileBytes && file.existsSync()) {
          await _rotateFile(file);
          _approxFileBytes = 0;
        }

        await file.writeAsString(batch, mode: FileMode.append);
        _approxFileBytes += batchBytes;
      } catch (_) {
        // 日志落盘失败绝不向上抛异常影响主业务流程。
      }
    });
    return _writeChain;
  }

  Future<void> _rotateFile(File file) async {
    try {
      final prev = File('${file.path}.prev');
      if (prev.existsSync()) {
        await prev.delete();
      }
      await file.rename(prev.path);
    } catch (_) {
      try {
        await file.writeAsString('', flush: true);
      } catch (_) {}
    }
  }

  Future<void> dispose() async {
    await flush();
  }
}

/// 全局应用日志入口。
///
/// `d()` 与 `i()` 带 `if (!kDebugMode) return;` 编译期守卫：
/// Flutter Release AOT 编译时会直接裁剪掉整个调试日志分支及闭包，零运行时开销与零磁盘写入。
class AppLogger {
  AppLogger._();

  static final AppLoggerInstance _instance = AppLoggerInstance();

  static String? get currentLogFilePath => _instance.currentLogFilePath;

  /// 调试日志（仅 Debug 模式编译生效；Release 版编译期完全裁剪）。
  static void d(String tag, LogMessageBuilder messageBuilder) {
    if (!kDebugMode) return;
    _instance.d(tag, messageBuilder);
  }

  /// 常规运行信息日志（仅 Debug 模式编译生效；Release 版编译期完全裁剪）。
  static void i(String tag, LogMessageBuilder messageBuilder) {
    if (!kDebugMode) return;
    _instance.i(tag, messageBuilder);
  }

  /// 告警日志（Debug 与 Release 均生效，落盘记录可恢复异常）。
  static void w(
    String tag,
    LogMessageBuilder messageBuilder, {
    Object? error,
    StackTrace? stackTrace,
  }) {
    _instance.w(tag, messageBuilder, error: error, stackTrace: stackTrace);
  }

  /// 错误日志（Debug 与 Release 均生效，立即刷盘记录故障现场）。
  static void e(
    String tag,
    LogMessageBuilder messageBuilder, {
    Object? error,
    StackTrace? stackTrace,
  }) {
    _instance.e(tag, messageBuilder, error: error, stackTrace: stackTrace);
  }

  static Future<void> flush() => _instance.flush();
}
