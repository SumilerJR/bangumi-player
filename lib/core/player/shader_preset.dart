import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'player_engine.dart';

/// Resolves and extracts bundled Anime4K GLSL shaders to disk so `libmpv`
/// can load them via the `glsl-shaders` property.
class ShaderPresetManager {
  const ShaderPresetManager._();

  static const Map<ShaderPreset, List<String>> _presetAssets = {
    ShaderPreset.off: [],
    ShaderPreset.anime4kFast: [
      'assets/shaders/Anime4K_Clamp_Highlights.glsl',
      'assets/shaders/Anime4K_Restore_CNN_M.glsl',
      'assets/shaders/Anime4K_Upscale_CNN_x2_M.glsl',
    ],
    ShaderPreset.anime4kQuality: [
      'assets/shaders/Anime4K_Clamp_Highlights.glsl',
      'assets/shaders/Anime4K_Restore_CNN_M.glsl',
      'assets/shaders/Anime4K_Upscale_CNN_x2_M.glsl',
    ],
  };

  /// Extracts required shader files for [preset] and returns the platform
  /// path-list string expected by mpv (`:` on POSIX, `;` on Windows).
  static Future<String> resolveShaderPaths(ShaderPreset preset) async {
    final assets = _presetAssets[preset] ?? const [];
    if (assets.isEmpty) {
      return '';
    }

    final supportDir = await getApplicationSupportDirectory();
    final shaderDir = Directory(p.join(supportDir.path, 'shaders'));
    if (!shaderDir.existsSync()) {
      await shaderDir.create(recursive: true);
    }

    final resolvedPaths = <String>[];
    for (final assetPath in assets) {
      try {
        final data = await rootBundle.load(assetPath);
        final outFile = File(p.join(shaderDir.path, p.basename(assetPath)));
        if (!outFile.existsSync()) {
          await outFile.writeAsBytes(
            data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
            flush: true,
          );
        }
        resolvedPaths.add(outFile.path);
      } catch (_) {
        // Bundled GLSL assets will be populated in M4; skip gracefully if absent.
      }
    }

    final separator = Platform.isWindows ? ';' : ':';
    return resolvedPaths.join(separator);
  }
}
