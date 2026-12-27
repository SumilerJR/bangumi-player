import 'dart:io';

import 'package:bangumi_player/core/logging/app_logger.dart';
import 'package:bangumi_player/features/bangumi/domain/bangumi_models.dart';
import 'package:bangumi_player/features/settings/data/settings_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  group('AppLoggerInstance 分级与开发/发行版隔离', () {
    test('发行版丢弃 debug/info（不执行懒求值闭包、零写盘），仅落盘 warning/error', () async {
      final tempDir = Directory.systemTemp.createTempSync('app_logger_rel_');
      addTearDown(() {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });

      final printed = <String>[];
      final logger = AppLoggerInstance(
        isReleaseBuild: true,
        logDirProvider: () async => tempDir,
        consolePrinter: printed.add,
        fileLoggingEnabled: true,
        flushDelay: const Duration(milliseconds: 20),
      );

      var debugBuilderCalled = false;
      var infoBuilderCalled = false;
      logger.d('mpv.telemetry', () {
        debugBuilderCalled = true;
        return 'should never be built';
      });
      logger.i('mpv.shader', () {
        infoBuilderCalled = true;
        return 'should never be built';
      });
      await logger.flush();

      expect(debugBuilderCalled, isFalse);
      expect(infoBuilderCalled, isFalse);
      expect(printed, isEmpty);
      expect(File(p.join(tempDir.path, 'app_error.log')).existsSync(), isFalse);

      // 发行版遇到 warning / error 时应正常写入 app_error.log（不输出控制台）
      logger.w('mpv.sync', () => 'avsync exceeded 45ms');
      logger.e('player.open', () => 'failed to open', error: StateError('io'));
      await logger.flush();

      expect(printed, isEmpty);
      final errorLog = File(p.join(tempDir.path, 'app_error.log'));
      expect(errorLog.existsSync(), isTrue);
      final content = errorLog.readAsStringSync();
      expect(content, contains('[WARN] [mpv.sync] avsync exceeded 45ms'));
      expect(
        content,
        contains('[ERROR] [player.open] failed to open | error=Bad state: io'),
      );
    });

    test('开发版输出全级别控制台与缓冲日志文件，且超限实时轮转不无限增长', () async {
      final tempDir = Directory.systemTemp.createTempSync('app_logger_dbg_');
      addTearDown(() {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });

      final printed = <String>[];
      final logger = AppLoggerInstance(
        isReleaseBuild: false,
        logDirProvider: () async => tempDir,
        consolePrinter: printed.add,
        fileLoggingEnabled: true,
        maxFileBytes: 220,
        flushDelay: const Duration(milliseconds: 20),
      );

      logger.d('mpv.telemetry', () => 'fps=60.0 avsync=1ms');
      logger.i('mpv.shader', () => 'preset=anime4kModeA');
      await logger.flush();

      expect(printed, hasLength(2));
      final debugLog = File(p.join(tempDir.path, 'app_debug.log'));
      expect(debugLog.existsSync(), isTrue);
      expect(debugLog.readAsStringSync(), contains('[DEBUG] [mpv.telemetry]'));

      // 再次写入超限内容应触发 .prev 轮转而非无限增长
      logger.w(
        'mpv.test',
        () => List.filled(20, 'rotate-check').join('-'),
      );
      await logger.flush();

      final prevLog = File('${debugLog.path}.prev');
      expect(prevLog.existsSync(), isTrue);
      expect(debugLog.readAsStringSync(), contains('[WARN] [mpv.test]'));
    });
  });

  group('SettingsRepository 凭据内存缓存', () {
    test('首次读盘后命中内存缓存，避免重复读盘，保存后立即同步刷新缓存', () async {
      final tempDir = Directory.systemTemp.createTempSync('settings_cache_');
      addTearDown(() {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });

      var dirProviderCalls = 0;
      final repo = SettingsRepository(
        supportDirProvider: () async {
          dirProviderCalls++;
          return tempDir;
        },
        useLocalFileOnly: true,
      );

      // 写入后缓存即刻就绪
      await repo.saveBangumiConfig(
        const BangumiSettingsConfig(
          personalAccessToken: 'tok_alpha',
          syncThreshold: 0.9,
          apiMode: BangumiApiMode.p1,
        ),
      );
      final callsAfterSave = dirProviderCalls;

      // 连续多次读取均应命中内存缓存（不再访问 supportDirProvider / 磁盘）
      for (var i = 0; i < 5; i++) {
        final cfg = await repo.loadBangumiConfig();
        expect(cfg.personalAccessToken, 'tok_alpha');
        expect(cfg.syncThreshold, 0.9);
        expect(cfg.apiMode, BangumiApiMode.p1);
      }
      expect(dirProviderCalls, equals(callsAfterSave));

      // 清空内存缓存后再次读取会重新从磁盘加载最新持久化值
      repo.clearMemoryCache();
      final reloaded = await repo.loadBangumiConfig();
      expect(reloaded.personalAccessToken, 'tok_alpha');
      expect(dirProviderCalls, greaterThan(callsAfterSave));
    });
  });
}
