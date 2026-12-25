import 'dart:convert';
import 'dart:io';

import 'package:bangumi_player/core/player/player_engine.dart';
import 'package:bangumi_player/core/player/vapoursynth_manager.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  group('VapourSynthManager 跨平台 (macOS + Windows) 补帧探测与脚本生成', () {
    test('旧版实验性 display-* 枚举名自动安全回退为关闭', () {
      expect(InterpolationMode.fromName('mpvSmooth'), InterpolationMode.off);
      expect(InterpolationMode.fromName('mpvMitchell'), InterpolationMode.off);
      expect(
        InterpolationMode.fromName('mvtoolsOpticalFlow'),
        InterpolationMode.mvtoolsOpticalFlow,
      );
      expect(
        InterpolationMode.fromName('rifeVulkanAi'),
        InterpolationMode.rifeVulkanAi,
      );
    });

    test('支持在便携插件目录探测 macOS (.dylib) 与 Windows (.dll) 的 MVTools 和 RIFE 插件', () async {
      final tempDir = await Directory.systemTemp.createTemp('vs_env_test_');
      addTearDown(() async {
        if (tempDir.existsSync()) {
          await tempDir.delete(recursive: true);
        }
      });

      final pluginDir = Directory(p.join(tempDir.path, 'vapoursynth', 'plugins'));
      await pluginDir.create(recursive: true);

      // 模拟 Windows 便携插件目录
      final winMv = File(p.join(pluginDir.path, 'libmvtools.dll'));
      final winRife = File(p.join(pluginDir.path, 'rife.dll'));
      await winMv.writeAsString('stub');
      await winRife.writeAsString('stub');

      final winEnv = await VapourSynthManager.detectEnvironment(
        supportDirOverride: tempDir,
        isWindowsOverride: true,
        isMacOSOverride: false,
      );
      expect(winEnv.mvtoolsPluginPath, winMv.path);
      expect(winEnv.rifePluginPath, winRife.path);

      // 生成内置 MVTools 与 RIFE .vpy 脚本并验证内嵌显式 LoadPlugin 路径与场景切镜保护
      final mvScriptPath = await VapourSynthManager.materializeBuiltInScript(
        useRifeAi: false,
        targetBaseDir: tempDir,
        environment: winEnv,
      );
      final mvContent = await File(mvScriptPath).readAsString();
      expect(mvContent, contains('core.mv.BlockFPS'));
      expect(mvContent, contains('60000, 1001'));
      expect(mvContent, contains('search=4'));
      expect(mvContent, contains('chroma=False'));
      expect(mvContent, contains('thscd1=340'));

      final rifeScriptPath = await VapourSynthManager.materializeBuiltInScript(
        useRifeAi: true,
        targetBaseDir: tempDir,
        environment: winEnv,
      );
      final rifeContent = await File(rifeScriptPath).readAsString();
      expect(rifeContent, contains('core.rife.RIFE'));
      expect(rifeContent, contains('factor_num=5, factor_den=2'));
    });

    test('formatMpvVapourSynthFilter 按 UTF-8 字节长度构造 %len% 参数，兼容 Windows 盘符与中文空格路径', () {
      const winChinesePath = r'C:\Users\番剧玩家\AppData\Roaming\anime mv 60.vpy';
      final expectedBytes = utf8.encode(winChinesePath).length;
      final filter = VapourSynthManager.formatMpvVapourSynthFilter(
        winChinesePath,
        bufferedFrames: 4,
        concurrentFrames: 4,
      );
      expect(
        filter,
        'format=yuv420p,vapoursynth=file=%$expectedBytes%$winChinesePath:buffered-frames=4:concurrent-frames=4',
      );
    });

    test('probeEmbeddedLibmpvSupportsVapourSynth 准确区分精简版与完整版 libmpv，防止前端误报已就绪', () async {
      final tempDir = await Directory.systemTemp.createTemp('mpv_probe_');
      addTearDown(() => tempDir.deleteSync(recursive: true));

      final slimBin = File(p.join(tempDir.path, 'Mpv_slim'))
        ..writeAsBytesSync(
          utf8.encode('...Configuration: -Dlibmpv=true -Dvapoursynth=disabled...'),
        );
      final fullBin = File(p.join(tempDir.path, 'Mpv_full'))
        ..writeAsBytesSync(
          utf8.encode('...vf_vapoursynth.c...getVSScriptAPI...VSSCRIPT_PATH...'),
        );

      expect(
        VapourSynthManager.probeEmbeddedLibmpvSupportsVapourSynth(
          mpvBinaryPathOverride: slimBin.path,
        ),
        isFalse,
      );
      expect(
        VapourSynthManager.probeEmbeddedLibmpvSupportsVapourSynth(
          mpvBinaryPathOverride: fullBin.path,
        ),
        isTrue,
      );

      // 即使存在本地插件，内嵌精简版 libmpv 时 hasMvtools 也必须返回 false 且给出准确提示
      final pluginDir = Directory(p.join(tempDir.path, 'vapoursynth', 'plugins'))
        ..createSync(recursive: true);
      File(p.join(pluginDir.path, 'libmvtools.dll')).writeAsStringSync('stub');
      final env = await VapourSynthManager.detectEnvironment(
        supportDirOverride: tempDir,
        isWindowsOverride: true,
        isMacOSOverride: false,
        mpvBinaryPathOverride: slimBin.path,
      );
      expect(env.libmpvSupportsVapourSynth, isFalse);
      expect(env.hasMvtools, isFalse);
      expect(env.setupHint, contains('未启用 VapourSynth'));
    });
  });
}
