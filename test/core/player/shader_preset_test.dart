import 'dart:io';

import 'package:bangumi_player/core/player/mpv_player_engine.dart';
import 'package:bangumi_player/core/player/player_engine.dart';
import 'package:bangumi_player/core/player/shader_preset.dart';
import 'package:bangumi_player/features/player/presentation/player_controller.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('ShaderPresetManager 与默认关闭策略', () {
    test('PlayerViewState 默认超分与补帧均处于关闭状态', () {
      const initial = PlayerViewState();
      expect(initial.shaderPreset, ShaderPreset.off);
      expect(initial.interpolationMode, InterpolationMode.off);
      expect(initial.hardwareDecodeMode, HardwareDecodeMode.autoSafe);
      expect(initial.hasActiveEnhancement, isFalse);
      expect(initial.enhancementBadgeLabel, isNull);
    });

    test('所有内置 Anime4K v4.0.1 GLSL 预设资产均可从 rootBundle 提取落盘', () async {
      final tempDir = await Directory.systemTemp.createTemp('anime4k_test_');
      addTearDown(() async {
        if (tempDir.existsSync()) {
          await tempDir.delete(recursive: true);
        }
      });

      expect(
        await ShaderPresetManager.resolveShaderPaths(
          ShaderPreset.off,
          targetBaseDir: tempDir,
        ),
        isEmpty,
      );

      for (final preset in ShaderPreset.values) {
        if (preset == ShaderPreset.off) continue;

        final posixJoined = await ShaderPresetManager.resolveShaderPaths(
          preset,
          targetBaseDir: tempDir,
          isWindowsOverride: false,
        );
        final paths = posixJoined.split(':');
        expect(paths, hasLength(ShaderPresetManager.assetListFor(preset).length));

        for (final filePath in paths) {
          final file = File(filePath);
          expect(file.existsSync(), isTrue, reason: '缺失着色器文件: $filePath');
          final content = await file.readAsString();
          expect(content, contains('//!HOOK'));
        }

        final winJoined = await ShaderPresetManager.resolveShaderPaths(
          preset,
          targetBaseDir: tempDir,
          isWindowsOverride: true,
        );
        expect(winJoined.split(';'), hasLength(paths.length));
      }
    });

    test('computeTargetFboSize 对 ≤1080p 2x 预设扩容至 4K，对 1x/关闭/原生 4K 返回 null', () {
      // 关闭与 1x 线条复原不扩容离屏纹理
      expect(
        ShaderPresetManager.computeTargetFboSize(
          preset: ShaderPreset.off,
          sourceWidth: 1920,
          sourceHeight: 1080,
        ),
        isNull,
      );
      expect(
        ShaderPresetManager.computeTargetFboSize(
          preset: ShaderPreset.anime4kRestore,
          sourceWidth: 1920,
          sourceHeight: 1080,
        ),
        isNull,
      );

      // 1080p 开启 Mode A / Mode B / HQ 扩容为 3840x2160 以触发 Upscale_CNN_x2
      expect(
        ShaderPresetManager.computeTargetFboSize(
          preset: ShaderPreset.anime4kFast,
          sourceWidth: 1920,
          sourceHeight: 1080,
        ),
        (3840, 2160),
      );
      expect(
        ShaderPresetManager.computeTargetFboSize(
          preset: ShaderPreset.anime4kSoft,
          sourceWidth: 1280,
          sourceHeight: 720,
        ),
        (2560, 1440),
      );

      // 原生 4K 片源不重复扩容，保护显存带宽
      expect(
        ShaderPresetManager.computeTargetFboSize(
          preset: ShaderPreset.anime4kQuality,
          sourceWidth: 3840,
          sourceHeight: 2160,
        ),
        isNull,
      );
    });

    test('60fps 高帧协同模式下保留核心 Restore_CNN 线条重塑并搭配轻量 Upscale_CNN_x2_S', () async {
      final tempDir = await Directory.systemTemp.createTemp('anime4k_60fps_');
      addTearDown(() async {
        if (tempDir.existsSync()) {
          await tempDir.delete(recursive: true);
        }
      });

      // 60fps 下 Mode A / Mode B 对 1080p 封顶 2560x1440，仍满足 >1.2x 触发 Upscale_CNN_x2_S
      expect(
        ShaderPresetManager.computeTargetFboSize(
          preset: ShaderPreset.anime4kFast,
          sourceWidth: 1920,
          sourceHeight: 1080,
          highFrameRateActive: true,
        ),
        (2560, 1440),
      );
      expect(
        ShaderPresetManager.computeTargetFboSize(
          preset: ShaderPreset.anime4kSoft,
          sourceWidth: 1920,
          sourceHeight: 1080,
          highFrameRateActive: true,
        ),
        (2560, 1440),
      );
      // 60fps 下 HQ 保留真 4K FBO，且完整保留 Restore_CNN_M + Upscale_CNN_x2_S
      expect(
        ShaderPresetManager.computeTargetFboSize(
          preset: ShaderPreset.anime4kQuality,
          sourceWidth: 1920,
          sourceHeight: 1080,
          highFrameRateActive: true,
        ),
        (3840, 2160),
      );

      final fast60 = ShaderPresetManager.assetListFor(
        ShaderPreset.anime4kFast,
        highFrameRateActive: true,
      );
      expect(fast60, contains('assets/shaders/Anime4K_Restore_CNN_M.glsl'));
      expect(fast60, contains('assets/shaders/Anime4K_Upscale_CNN_x2_S.glsl'));

      final soft60 = ShaderPresetManager.assetListFor(
        ShaderPreset.anime4kSoft,
        highFrameRateActive: true,
      );
      expect(soft60, contains('assets/shaders/Anime4K_Restore_CNN_Soft_M.glsl'));
      expect(soft60, contains('assets/shaders/Anime4K_Upscale_CNN_x2_S.glsl'));

      final hq60 = ShaderPresetManager.assetListFor(
        ShaderPreset.anime4kQuality,
        highFrameRateActive: true,
      );
      expect(hq60, contains('assets/shaders/Anime4K_Restore_CNN_M.glsl'));
      expect(hq60, contains('assets/shaders/Anime4K_Upscale_CNN_x2_S.glsl'));
      expect(hq60, isNot(contains('assets/shaders/Anime4K_Restore_CNN_VL.glsl')));

      final resolved = await ShaderPresetManager.resolveShaderPaths(
        ShaderPreset.anime4kFast,
        highFrameRateActive: true,
        targetBaseDir: tempDir,
        isWindowsOverride: false,
      );
      expect(resolved.split(':'), hasLength(fast60.length));
    });

    test('computeEffectiveInterpolationFps 对 120Hz/144Hz/240Hz 整数分频保护音画同步', () {
      expect(MpvPlayerEngine.computeEffectiveInterpolationFps(60.0), 60.0);
      expect(MpvPlayerEngine.computeEffectiveInterpolationFps(75.0), 75.0);
      // MacBook Pro 120Hz ProMotion 折算为精确 1:2 谐波 60fps
      expect(MpvPlayerEngine.computeEffectiveInterpolationFps(120.0), 60.0);
      // 144Hz 显示器折算为精确 1:2 谐波（同时是 24fps 的 3 倍）72fps
      expect(MpvPlayerEngine.computeEffectiveInterpolationFps(144.0), 72.0);
      expect(MpvPlayerEngine.computeEffectiveInterpolationFps(240.0), 60.0);
    });
  });
}
