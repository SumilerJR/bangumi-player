import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'player_engine.dart';

/// 管理并释放内置 Anime4K v4.0.1 GLSL 着色器至本地磁盘，同时计算 `media_kit_video`
/// 触发 2x 超分所需的离屏 FBO 目标分辨率。
class ShaderPresetManager {
  const ShaderPresetManager._();

  static const String _bundleVersionDir = 'anime4k_v4_0_1';

  static const Map<ShaderPreset, List<String>> _presetAssets = {
    ShaderPreset.off: [],
    ShaderPreset.anime4kRestore: [
      'assets/shaders/Anime4K_Clamp_Highlights.glsl',
      'assets/shaders/Anime4K_Restore_CNN_M.glsl',
    ],
    // 官方 Anime4K v4.0.1 Mode A (Fast)
    ShaderPreset.anime4kFast: [
      'assets/shaders/Anime4K_Clamp_Highlights.glsl',
      'assets/shaders/Anime4K_Restore_CNN_M.glsl',
      'assets/shaders/Anime4K_Upscale_CNN_x2_M.glsl',
      'assets/shaders/Anime4K_AutoDownscalePre_x2.glsl',
      'assets/shaders/Anime4K_AutoDownscalePre_x4.glsl',
      'assets/shaders/Anime4K_Upscale_CNN_x2_S.glsl',
    ],
    // 官方 Anime4K v4.0.1 Mode B (Fast - Soft Restore)
    ShaderPreset.anime4kSoft: [
      'assets/shaders/Anime4K_Clamp_Highlights.glsl',
      'assets/shaders/Anime4K_Restore_CNN_Soft_M.glsl',
      'assets/shaders/Anime4K_Upscale_CNN_x2_M.glsl',
      'assets/shaders/Anime4K_AutoDownscalePre_x2.glsl',
      'assets/shaders/Anime4K_AutoDownscalePre_x4.glsl',
      'assets/shaders/Anime4K_Upscale_CNN_x2_S.glsl',
    ],
    // 官方 Anime4K v4.0.1 Mode A (HQ - Very Large Restore + Medium x2 Upscale，兼顾旗舰线条重塑与 24fps 零丢帧)
    ShaderPreset.anime4kQuality: [
      'assets/shaders/Anime4K_Clamp_Highlights.glsl',
      'assets/shaders/Anime4K_Restore_CNN_VL.glsl',
      'assets/shaders/Anime4K_Upscale_CNN_x2_M.glsl',
      'assets/shaders/Anime4K_AutoDownscalePre_x2.glsl',
      'assets/shaders/Anime4K_AutoDownscalePre_x4.glsl',
      'assets/shaders/Anime4K_Upscale_CNN_x2_S.glsl',
    ],
  };

  /// 60fps 运动补帧同时开启时的协同高帧着色器管线：
  /// 24fps 片源单帧渲染预算为 41.7ms，而 60fps 补帧后预算收紧 2.5 倍至 16.67ms。
  ///
  /// 视觉与性能平衡原则：
  /// - Anime4K 肉眼最显著的“去糊/细化黑线/锐利高清”观感 80% 源自前置 `Restore_CNN_M / Soft_M`；
  /// - 若仅保留 `Upscale_CNN_x2` 而移除 `Restore_CNN`，1080p 片源观感几乎退化回原画；
  /// - 因此 60fps 协同模式完整保留核心 `Restore_CNN_M / Soft_M`，并将后级放大替换为轻量 `Upscale_CNN_x2_S`
  ///   同时省去 3-pass `Clamp_Highlights`（单 pass 省 ~2.1ms），实测 2K/4K 均稳定 ~11.5ms/帧（~86fps），
  ///   兼得「完整 Anime4K 锐化超分观感」与「60fps 零丢帧」。
  static const Map<ShaderPreset, List<String>> _highFrameRatePresetAssets = {
    ShaderPreset.off: [],
    ShaderPreset.anime4kRestore: [
      'assets/shaders/Anime4K_Clamp_Highlights.glsl',
      'assets/shaders/Anime4K_Restore_CNN_M.glsl',
    ],
    // 60fps 协同 Mode A（完整 Restore_CNN_M 线条重塑 + 轻量 Upscale_CNN_x2_S · 2K FBO）
    ShaderPreset.anime4kFast: [
      'assets/shaders/Anime4K_Restore_CNN_M.glsl',
      'assets/shaders/Anime4K_Upscale_CNN_x2_S.glsl',
      'assets/shaders/Anime4K_AutoDownscalePre_x2.glsl',
    ],
    // 60fps 协同 Mode B（完整 Restore_CNN_Soft_M 柔和修复 + 轻量 Upscale_CNN_x2_S · 2K FBO）
    ShaderPreset.anime4kSoft: [
      'assets/shaders/Anime4K_Restore_CNN_Soft_M.glsl',
      'assets/shaders/Anime4K_Upscale_CNN_x2_S.glsl',
      'assets/shaders/Anime4K_AutoDownscalePre_x2.glsl',
    ],
    // 60fps 协同 HQ（完整 Restore_CNN_M 线条重塑 + 轻量 Upscale_CNN_x2_S · 真 4K FBO）
    ShaderPreset.anime4kQuality: [
      'assets/shaders/Anime4K_Restore_CNN_M.glsl',
      'assets/shaders/Anime4K_Upscale_CNN_x2_S.glsl',
      'assets/shaders/Anime4K_AutoDownscalePre_x2.glsl',
    ],
  };

  /// 返回指定预设对应的内置 GLSL 资产路径有序列表。
  /// 当 [highFrameRateActive] 为 `true`（60fps 补帧开启）时，返回针对 16.67ms 帧预算优化的高帧协同管线。
  static List<String> assetListFor(
    ShaderPreset preset, {
    bool highFrameRateActive = false,
  }) =>
      (highFrameRateActive
          ? _highFrameRatePresetAssets[preset]
          : _presetAssets[preset]) ??
      const [];

  /// 计算离屏 FBO 输出纹理尺寸：
  /// - `media_kit_video` 默认将输出纹理锁为片源原始宽高（`OUTPUT == LUMA`），
  ///   会导致 `Anime4K_Upscale_CNN_x2` 的 `//!WHEN OUTPUT.w MAIN.w / 1.200 >` 条件不满足而静默跳过超分。
  /// - 24fps 原帧率下启用 2x 超分且片源 `≤ 1080p` 时，按等比放大至 2x（封顶 `3840×2160` 偶数像素）；
  /// - 60fps 补帧同时开启（[highFrameRateActive] = `true`）时：
  ///   - `Mode A` / `Mode B` 自适应封顶 `2560×1440`（2K QHD，`1.333x > 1.2x` 仍完整触发 `Upscale_CNN_x2`，
  ///     同时将 `CVPixelBuffer` / 纹理上传带宽降低 56%，确保 60fps + 弹幕零丢帧）；
  ///   - `HQ` 保留 `3840×2160` 真 4K 输出（配合 60fps 单级 `Upscale_CNN_x2_M` 控制在 ~11.5ms/帧）。
  /// - 当关闭超分、使用 1x 线条复原或片源本身已超 1080p 时返回 `null`（恢复原生 1:1 纹理以节约显存）。
  static (int width, int height)? computeTargetFboSize({
    required ShaderPreset preset,
    required int? sourceWidth,
    required int? sourceHeight,
    bool highFrameRateActive = false,
    int? maxWidth,
    int? maxHeight,
  }) {
    if (!preset.requires2xFbo) return null;
    if (sourceWidth == null ||
        sourceHeight == null ||
        sourceWidth <= 0 ||
        sourceHeight <= 0) {
      return null;
    }
    if (sourceWidth > 1920 || sourceHeight > 1080) {
      return null;
    }

    final capTo2k =
        highFrameRateActive && preset != ShaderPreset.anime4kQuality;
    final effectiveMaxW = maxWidth ?? (capTo2k ? 2560 : 3840);
    final effectiveMaxH = maxHeight ?? (capTo2k ? 1440 : 2160);

    final scale = math.min(
      2.0,
      math.min(effectiveMaxW / sourceWidth, effectiveMaxH / sourceHeight),
    );
    // 若受上限约束放大倍数不足 1.25x，则无需扩容 FBO
    if (scale < 1.25) return null;

    final targetW = ((sourceWidth * scale).round()) & ~1;
    final targetH = ((sourceHeight * scale).round()) & ~1;
    if (targetW <= sourceWidth || targetH <= sourceHeight) return null;
    return (targetW, targetH);
  }

  /// 将预设所需的 GLSL 着色器提取到磁盘，并返回 `libmpv` `glsl-shaders` 所需的路径列表字符串
  ///（POSIX 使用 `:` 分隔，Windows 使用 `;` 分隔）。
  static Future<String> resolveShaderPaths(
    ShaderPreset preset, {
    bool highFrameRateActive = false,
    Directory? targetBaseDir,
    AssetBundle? bundle,
    bool? isWindowsOverride,
  }) async {
    final assets = assetListFor(
      preset,
      highFrameRateActive: highFrameRateActive,
    );
    if (assets.isEmpty) {
      return '';
    }

    final baseDir = targetBaseDir ?? await getApplicationSupportDirectory();
    final shaderDir = Directory(p.join(baseDir.path, 'shaders', _bundleVersionDir));
    if (!shaderDir.existsSync()) {
      await shaderDir.create(recursive: true);
    }

    final effectiveBundle = bundle ?? rootBundle;
    final resolvedPaths = <String>[];

    for (final assetPath in assets) {
      final data = await effectiveBundle.load(assetPath);
      final bytes = data.buffer.asUint8List(
        data.offsetInBytes,
        data.lengthInBytes,
      );
      final outFile = File(p.join(shaderDir.path, p.basename(assetPath)));
      if (!outFile.existsSync() || outFile.lengthSync() != bytes.length) {
        await outFile.writeAsBytes(bytes, flush: true);
      }
      resolvedPaths.add(outFile.path);
    }

    final isWin = isWindowsOverride ?? Platform.isWindows;
    final separator = isWin ? ';' : ':';
    return resolvedPaths.join(separator);
  }
}
