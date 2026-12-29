import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'player_engine.dart';

/// 播放器一键视频帧截图模式。
enum VideoScreenshotMode {
  /// 纯净截图（无弹幕）：保留 Anime4K 超分、VapourSynth 补帧当前帧及内封/外挂 ASS 字幕，去除黑边、弹幕与控条。
  cleanVideo(
    label: '纯净截图（无弹幕）',
    shortTag: '纯净截图',
    shortcutHint: 'S',
  ),

  /// 完整截图（含弹幕）：在超分与字幕画面之上叠加当前在屏矢量弹幕，去除底部/顶部控条 OSD。
  withDanmaku(
    label: '完整截图（含弹幕）',
    shortTag: '含弹幕截图',
    shortcutHint: 'Shift + S',
  );

  const VideoScreenshotMode({
    required this.label,
    required this.shortTag,
    required this.shortcutHint,
  });

  final String label;
  final String shortTag;
  final String shortcutHint;
}

/// 一次截图捕获与保存的结果摘要。
class VideoScreenshotResult {
  const VideoScreenshotResult({
    required this.filePath,
    required this.directoryPath,
    required this.width,
    required this.height,
    required this.mode,
    required this.capturedWithEnhancement,
    this.enhancementLabel,
    this.usedNativeFallback = false,
  });

  final String filePath;
  final String directoryPath;
  final int width;
  final int height;
  final VideoScreenshotMode mode;

  /// 是否实际保留了 Anime4K 超分着色器渲染效果。
  final bool capturedWithEnhancement;
  final String? enhancementLabel;

  /// 若当前驱动/图形后端无法直读 GPU 纹理层并自动回退至 `libmpv` 原生帧抓取，则为 `true`。
  final bool usedNativeFallback;

  String get resolutionLabel => '$width×$height';
}

/// 截图路径与命名模板支持的参数元信息（供解析引擎与设置页可点击参数标签共用）。
class VideoScreenshotTemplateToken {
  const VideoScreenshotTemplateToken({
    required this.token,
    required this.label,
    required this.example,
  });

  final String token;
  final String label;
  final String example;
}

/// 设置页快捷模板预设。
class VideoScreenshotTemplatePreset {
  const VideoScreenshotTemplatePreset({
    required this.label,
    required this.template,
  });

  final String label;
  final String template;
}

/// 模板解析后的安全相对路径（相对于用户配置的截图根目录）。
class ResolvedScreenshotPath {
  const ResolvedScreenshotPath({
    required this.subDirectories,
    required this.fileName,
  });

  final List<String> subDirectories;
  final String fileName;

  String get relativePosixPath =>
      [...subDirectories, fileName].join('/');
}

/// 跨平台（macOS / Windows）视频帧高分截图与弹幕合成服务：
/// - 优先通过 `RepaintBoundary` 捕获 `media_kit_video` GPU 纹理层，完整保留 Anime4K GLSL 4K 超分、
///   VapourSynth 补帧当前帧与 `libass` 矢量字幕；
/// - 捕获后自动执行 9×9 采样活性校验，若遇到不支持 `TextureLayer` 直读的显卡驱动自动平滑回退至
///   `libmpv` 原生 `screenshot-raw subtitles` 保证截图绝不黑屏或失败；
/// - 「含弹幕完整截图」同帧抓取独立的纯 Flutter Canvas 弹幕透明层并在 `dart:ui` 中按高分精确合成。
class VideoScreenshotService {
  const VideoScreenshotService._();

  /// 单边最大输出分辨率限制（覆盖 4K `3840×2160`，防止超宽屏内存暴涨）。
  static const int maxCaptureDimension = 3840;

  /// 默认截图子目录与文件命名模板：
  /// 按作品单层分目录（`作品名-BangumiID`），文件名为 `EP08_06m44s_20261228-182209_4K_DM.png`（空参数自动折叠）。
  static const String defaultPathTemplate =
      '{title}-{subject_id}/{ep}_{pos}_{datetime}_{quality}_{danmaku}';

  /// 含弹幕截图在 `{danmaku}` 占位符中的短标识（与 `EP08` / `SP01` / `4K` 保持统一大写英文风格）。
  static const String danmakuFileTag = 'DM';

  /// 模板支持的全部可用参数清单（供设置页渲染可点击插入胶囊与说明）。
  static const List<VideoScreenshotTemplateToken> templateTokens = [
    VideoScreenshotTemplateToken(
      token: '{title}',
      label: '作品名',
      example: 'FX战士久留美',
    ),
    VideoScreenshotTemplateToken(
      token: '{subject_id}',
      label: 'Bangumi ID',
      example: '501234',
    ),
    VideoScreenshotTemplateToken(
      token: '{ep}',
      label: '剧集编号',
      example: 'EP08 / SP01',
    ),
    VideoScreenshotTemplateToken(
      token: '{ep_title}',
      label: '单集标题',
      example: '没有未实现损失最棒了',
    ),
    VideoScreenshotTemplateToken(
      token: '{pos}',
      label: '片内时间(秒)',
      example: '06m44s',
    ),
    VideoScreenshotTemplateToken(
      token: '{pos_ms}',
      label: '片内时间(厘秒)',
      example: '06m44.57s',
    ),
    VideoScreenshotTemplateToken(
      token: '{datetime}',
      label: '截图时间',
      example: '20261228-182209',
    ),
    VideoScreenshotTemplateToken(
      token: '{date}',
      label: '截图日期',
      example: '2026-12-28',
    ),
    VideoScreenshotTemplateToken(
      token: '{time}',
      label: '截图时刻',
      example: '18-22-09',
    ),
    VideoScreenshotTemplateToken(
      token: '{quality}',
      label: '超分画质',
      example: '4K / 4K-HQ',
    ),
    VideoScreenshotTemplateToken(
      token: '{danmaku}',
      label: '含弹幕标记',
      example: 'DM',
    ),
    VideoScreenshotTemplateToken(
      token: '{res}',
      label: '分辨率',
      example: '3840x2160',
    ),
  ];

  /// 设置页提供的一键切换常用路径模板预设。
  static const List<VideoScreenshotTemplatePreset> templatePresets = [
    VideoScreenshotTemplatePreset(
      label: '番剧分目录（默认）',
      template: defaultPathTemplate,
    ),
    VideoScreenshotTemplatePreset(
      label: '番剧分目录 + 单集标题',
      template:
          '{title}-{subject_id}/{ep}_{ep_title}_{pos}_{datetime}_{quality}_{danmaku}',
    ),
    VideoScreenshotTemplatePreset(
      label: '扁平不建子文件夹',
      template: '{title}_{ep}_{pos}_{datetime}_{quality}_{danmaku}',
    ),
  ];

  /// 解析默认截图目录：优先使用用户系统图片目录 `Pictures/BangumiPlayer`，不可用时回退至应用文档目录。
  static Future<Directory> resolveSaveDirectory({
    String? customDirectory,
    Map<String, String>? environmentOverride,
    String? operatingSystemOverride,
    Future<Directory> Function()? documentsDirProvider,
  }) async {
    final custom = customDirectory?.trim() ?? '';
    if (custom.isNotEmpty) {
      final dir = Directory(custom);
      if (!dir.existsSync()) {
        await dir.create(recursive: true);
      }
      return dir;
    }

    final env = environmentOverride ?? Platform.environment;
    final os = operatingSystemOverride ?? Platform.operatingSystem;
    String? home;
    if (os == 'windows') {
      home = env['USERPROFILE'] ?? env['HOME'];
    } else {
      home = env['HOME'];
    }

    if (home != null && home.trim().isNotEmpty) {
      final picturesDir = Directory(p.join(home, 'Pictures'));
      if (picturesDir.existsSync()) {
        final target = Directory(p.join(picturesDir.path, 'BangumiPlayer'));
        if (!target.existsSync()) {
          await target.create(recursive: true);
        }
        return target;
      }
    }

    final docs = await (documentsDirProvider ?? getApplicationDocumentsDirectory)();
    final fallback = Directory(p.join(docs.path, 'BangumiPlayer_Screenshots'));
    if (!fallback.existsSync()) {
      await fallback.create(recursive: true);
    }
    return fallback;
  }

  /// 计算 `BoxFit.contain` 下实际视频画面在舞台容器内的有效逻辑矩形（用于裁去全屏 16:10 黑边或 4:3 柱状黑边）。
  static Rect computeFittedVideoRect({
    required Size boundarySize,
    required Size? videoSize,
  }) {
    if (boundarySize.width <= 0 || boundarySize.height <= 0) {
      return Rect.zero;
    }
    if (videoSize == null || videoSize.width <= 0 || videoSize.height <= 0) {
      return Offset.zero & boundarySize;
    }
    final fitted = applyBoxFit(BoxFit.contain, videoSize, boundarySize);
    final dst = fitted.destination;
    final dx = ((boundarySize.width - dst.width) / 2.0).clamp(
      0.0,
      boundarySize.width,
    );
    final dy = ((boundarySize.height - dst.height) / 2.0).clamp(
      0.0,
      boundarySize.height,
    );
    return Rect.fromLTWH(dx, dy, dst.width, dst.height);
  }

  /// 根据当前舞台逻辑尺寸与 GPU FBO 目标分辨率（如 4K `3840×2160`）计算高分抓取倍率，
  /// 确保即便在较小桌面窗口下也能 1:1 保留 Anime4K 4K / 2K / 1080p 超分细节。
  static double computeCapturePixelRatio({
    required Size boundarySize,
    required Rect fittedVideoRect,
    required Size? renderOutputSize,
    required double devicePixelRatio,
  }) {
    final safeDpr =
        (devicePixelRatio.isFinite && devicePixelRatio >= 1.0)
            ? devicePixelRatio
            : 1.0;
    if (boundarySize.width <= 0 || boundarySize.height <= 0) {
      return safeDpr;
    }

    double desiredRatio = safeDpr;
    if (renderOutputSize != null &&
        renderOutputSize.width > 0 &&
        renderOutputSize.height > 0 &&
        fittedVideoRect.width > 0 &&
        fittedVideoRect.height > 0) {
      final ratioW = renderOutputSize.width / fittedVideoRect.width;
      final ratioH = renderOutputSize.height / fittedVideoRect.height;
      final fboRatio = math.max(ratioW, ratioH);
      if (fboRatio.isFinite && fboRatio > desiredRatio) {
        desiredRatio = fboRatio;
      }
    }

    // 限制抓取后的整张舞台缓冲单边不超过 maxCaptureDimension（4K），兼顾极清画质与内存安全。
    final maxByWidth = maxCaptureDimension / boundarySize.width;
    final maxByHeight = maxCaptureDimension / boundarySize.height;
    final upperBound = math.max(1.0, math.min(maxByWidth, maxByHeight));
    return desiredRatio.clamp(1.0, math.min(upperBound, 4.5));
  }

  /// 9×9 网格快速采样校验 RGBA 帧数据是否有效（区分真实视频画面与全透明/全零异常黑屏）。
  static bool isRgbaFrameVisuallyValid(
    ByteData rgbaBytes,
    int width,
    int height, {
    Rect? normalizedRegion,
  }) {
    if (width <= 0 || height <= 0) return false;
    final expectedBytes = width * height * 4;
    if (rgbaBytes.lengthInBytes < expectedBytes) return false;

    final minX = normalizedRegion != null
        ? (normalizedRegion.left * width).floor().clamp(0, width - 1)
        : 0;
    final maxX = normalizedRegion != null
        ? (normalizedRegion.right * width).ceil().clamp(minX + 1, width)
        : width;
    final minY = normalizedRegion != null
        ? (normalizedRegion.top * height).floor().clamp(0, height - 1)
        : 0;
    final maxY = normalizedRegion != null
        ? (normalizedRegion.bottom * height).ceil().clamp(minY + 1, height)
        : height;

    final spanW = maxX - minX;
    final spanH = maxY - minY;
    if (spanW <= 0 || spanH <= 0) return false;

    const grid = 9;
    var nonZeroRgbCount = 0;
    var opaqueCount = 0;

    for (var gy = 0; gy < grid; gy++) {
      final y = minY + (((gy + 0.5) / grid) * spanH).floor().clamp(0, spanH - 1);
      for (var gx = 0; gx < grid; gx++) {
        final x =
            minX + (((gx + 0.5) / grid) * spanW).floor().clamp(0, spanW - 1);
        final offset = (y * width + x) * 4;
        final r = rgbaBytes.getUint8(offset);
        final g = rgbaBytes.getUint8(offset + 1);
        final b = rgbaBytes.getUint8(offset + 2);
        final a = rgbaBytes.getUint8(offset + 3);
        if (a > 0) opaqueCount++;
        if (r > 2 || g > 2 || b > 2) nonZeroRgbCount++;
      }
    }

    // 至少存在非透明且非全零像素才视为成功捕获 GPU 纹理帧
    return opaqueCount > 0 && nonZeroRgbCount > 0;
  }

  /// 格式化规范英文剧集编号：正片 `EP08`（小数集 `EP12.5`）、特典 `SP01`、`OP01`、`ED01`。
  static String formatEpisodeCode({
    double? episodeSort,
    int? episodeType,
    String? episodeLabel,
  }) {
    String formatNumber(double n) {
      if (n.truncateToDouble() == n) {
        final v = n.toInt();
        return v < 10 ? v.toString().padLeft(2, '0') : '$v';
      }
      return n.toString();
    }

    if (episodeSort != null && episodeSort.isFinite && episodeSort > 0) {
      final prefix = switch (episodeType) {
        1 => 'SP',
        2 => 'OP',
        3 => 'ED',
        4 => 'PV',
        5 => 'MAD',
        6 => 'OTHER',
        _ => 'EP',
      };
      return '$prefix${formatNumber(episodeSort)}';
    }

    final raw = episodeLabel?.trim() ?? '';
    if (raw.isEmpty) return '';

    final specialMatch = RegExp(
      r'^(SP|OVA|OAD|OP|ED|PV|EP)\s*(\d+(?:\.\d+)?)$',
      caseSensitive: false,
    ).firstMatch(raw);
    if (specialMatch != null) {
      final prefix = specialMatch.group(1)!.toUpperCase();
      final numVal = double.tryParse(specialMatch.group(2)!);
      if (numVal != null && numVal > 0) {
        return '$prefix${formatNumber(numVal)}';
      }
    }

    final cnMatch = RegExp(
      r'^第\s*(\d+(?:\.\d+)?)\s*[话話集]$',
    ).firstMatch(raw);
    if (cnMatch != null) {
      final numVal = double.tryParse(cnMatch.group(1)!);
      if (numVal != null && numVal > 0) {
        return 'EP${formatNumber(numVal)}';
      }
    }

    return _sanitizePathComponent(raw.replaceAll(' ', ''), fallback: '');
  }

  /// 格式化片内播放时间（秒级字母单位）：`06m44s`，超过 1 小时自动为 `1h06m44s`。
  static String formatPositionCompact(Duration position) {
    final totalSec = position.isNegative ? 0 : position.inSeconds;
    final hours = totalSec ~/ 3600;
    final minutes = (totalSec % 3600) ~/ 60;
    final seconds = totalSec % 60;
    final mm = minutes.toString().padLeft(2, '0');
    final ss = seconds.toString().padLeft(2, '0');
    return hours > 0 ? '${hours}h${mm}m${ss}s' : '${mm}m${ss}s';
  }

  /// 格式化片内播放时间（厘秒精度）：`06m44.57s`，超过 1 小时为 `1h06m44.57s`。
  static String formatPositionCentis(Duration position) {
    final totalMs = position.isNegative ? 0 : position.inMilliseconds;
    final hours = totalMs ~/ 3600000;
    final minutes = (totalMs % 3600000) ~/ 60000;
    final seconds = (totalMs % 60000) ~/ 1000;
    final centis = (totalMs % 1000) ~/ 10;
    final mm = minutes.toString().padLeft(2, '0');
    final ss = seconds.toString().padLeft(2, '0');
    final cc = centis.toString().padLeft(2, '0');
    return hours > 0 ? '${hours}h${mm}m$ss.${cc}s' : '${mm}m$ss.${cc}s';
  }

  /// 将 Anime4K 预设转换为紧凑干净的英文文件名画质标记（原画直出返回空串）。
  static String formatQualityTag(ShaderPreset preset) {
    return switch (preset) {
      ShaderPreset.off => '',
      ShaderPreset.anime4kRestore => 'Restore',
      ShaderPreset.anime4kFast => '4K',
      ShaderPreset.anime4kSoft => '4K-Soft',
      ShaderPreset.anime4kQuality => '4K-HQ',
    };
  }

  /// 按路径模板解析相对子目录列表与安全文件名（自动折叠空参数相邻分隔符并阻断路径穿越）。
  static ResolvedScreenshotPath resolvePathFromTemplate({
    String? template,
    required String baseTitle,
    int? subjectId,
    double? episodeSort,
    int? episodeType,
    String? episodeLabel,
    String? episodeTitle,
    required Duration position,
    DateTime? capturedAt,
    required VideoScreenshotMode mode,
    String? qualityTag,
    int? width,
    int? height,
  }) {
    final effectiveTemplate =
        (template != null && template.trim().isNotEmpty)
            ? template.trim()
            : defaultPathTemplate;
    final ts = capturedAt ?? DateTime.now();

    final yyyy = ts.year.toString().padLeft(4, '0');
    final mo = ts.month.toString().padLeft(2, '0');
    final dd = ts.day.toString().padLeft(2, '0');
    final hh = ts.hour.toString().padLeft(2, '0');
    final mi = ts.minute.toString().padLeft(2, '0');
    final ss = ts.second.toString().padLeft(2, '0');

    final safeTitle = _sanitizePathComponent(baseTitle, fallback: 'Bangumi');
    final safeSubjectId =
        (subjectId != null && subjectId > 0) ? '$subjectId' : '';
    final safeEp = formatEpisodeCode(
      episodeSort: episodeSort,
      episodeType: episodeType,
      episodeLabel: episodeLabel,
    );
    final safeEpTitle =
        (episodeTitle != null && episodeTitle.trim().isNotEmpty)
            ? _sanitizePathComponent(
                episodeTitle,
                fallback: '',
                maxLength: 36,
              )
            : '';
    final safeQuality = (qualityTag != null && qualityTag.trim().isNotEmpty)
        ? _sanitizePathComponent(
            qualityTag.trim().replaceAll(' ', '-'),
            fallback: '',
            maxLength: 20,
          )
        : '';
    final safeDanmaku =
        mode == VideoScreenshotMode.withDanmaku ? danmakuFileTag : '';
    final safeRes =
        (width != null && height != null && width > 0 && height > 0)
            ? '${width}x$height'
            : '';

    final values = <String, String>{
      'title': safeTitle,
      'subject_id': safeSubjectId,
      'ep': safeEp,
      'ep_title': safeEpTitle,
      'pos': formatPositionCompact(position),
      'pos_ms': formatPositionCentis(position),
      'datetime': '$yyyy$mo$dd-$hh$mi$ss',
      'date': '$yyyy-$mo-$dd',
      'time': '$hh-$mi-$ss',
      'quality': safeQuality,
      'danmaku': safeDanmaku,
      'res': safeRes,
    };

    var normalizedTemplate = effectiveTemplate.replaceAll('\\', '/');
    if (normalizedTemplate.toLowerCase().endsWith('.png')) {
      normalizedTemplate =
          normalizedTemplate.substring(0, normalizedTemplate.length - 4);
    }

    final rawSegments = normalizedTemplate.split('/');
    final resolvedSegments = <String>[];

    for (var i = 0; i < rawSegments.length; i++) {
      final isLast = i == rawSegments.length - 1;
      final seg = _renderTemplateSegment(
        rawSegments[i],
        values,
        maxLength: isLast ? 120 : 80,
      );
      if (seg.isNotEmpty) {
        resolvedSegments.add(seg);
      }
    }

    if (resolvedSegments.isEmpty) {
      final fallbackStem = [
        safeTitle,
        if (safeEp.isNotEmpty) safeEp,
        values['pos']!,
        values['datetime']!,
      ].join('_');
      return ResolvedScreenshotPath(
        subDirectories: const [],
        fileName: '$fallbackStem.png',
      );
    }

    final fileStem = resolvedSegments.last;
    final subDirs = resolvedSegments.length > 1
        ? resolvedSegments.sublist(0, resolvedSegments.length - 1)
        : const <String>[];
    return ResolvedScreenshotPath(
      subDirectories: subDirs,
      fileName: '$fileStem.png',
    );
  }

  /// 使用内置示例数据实时预览模板输出路径（供设置页实时展示效果）。
  static String buildPreviewPath({
    required String template,
    String? customRootDirectory,
    required VideoScreenshotMode mode,
    bool includeSubjectId = true,
    bool includeQuality = true,
    DateTime? sampleTime,
  }) {
    final resolved = resolvePathFromTemplate(
      template: template,
      baseTitle: 'FX战士久留美',
      subjectId: includeSubjectId ? 501234 : null,
      episodeSort: 8,
      episodeType: 0,
      episodeTitle: '没有未实现损失最棒了',
      position: const Duration(minutes: 6, seconds: 44, milliseconds: 570),
      capturedAt: sampleTime ?? DateTime(2026, 12, 28, 18, 22, 9),
      mode: mode,
      qualityTag: includeQuality ? '4K' : null,
      width: 3840,
      height: 2160,
    );
    final root = customRootDirectory?.trim() ?? '';
    final rootPrefix = root.isNotEmpty ? root.replaceAll('\\', '/') : 'Pictures/BangumiPlayer';
    final cleanPrefix = rootPrefix.endsWith('/')
        ? rootPrefix.substring(0, rootPrefix.length - 1)
        : rootPrefix;
    return '$cleanPrefix/${resolved.relativePosixPath}';
  }

  /// 生成跨平台安全文件名（兼容直接调用场景，默认输出扁平文件名）。
  static String buildFileName({
    required String baseTitle,
    String? episodeLabel,
    required Duration position,
    required VideoScreenshotMode mode,
    String? enhancementTag,
    DateTime? capturedAt,
  }) {
    final resolved = resolvePathFromTemplate(
      template: '{title}_{ep}_{pos}_{datetime}_{quality}_{danmaku}',
      baseTitle: baseTitle,
      episodeLabel: episodeLabel,
      position: position,
      capturedAt: capturedAt,
      mode: mode,
      qualityTag: enhancementTag,
    );
    return resolved.fileName;
  }

  static String _renderTemplateSegment(
    String rawSegment,
    Map<String, String> values, {
    required int maxLength,
  }) {
    final trimmed = rawSegment.trim();
    if (trimmed.isEmpty || trimmed == '.' || trimmed == '..') return '';

    const sentinel = '\u0000';
    var rendered = trimmed.replaceAllMapped(
      RegExp(r'\{([a-zA-Z0-9_]+)\}'),
      (m) {
        final key = m.group(1)!.toLowerCase();
        if (!values.containsKey(key)) {
          return m.group(0)!;
        }
        final v = values[key]!;
        return v.isEmpty ? sentinel : v;
      },
    );

    // 1. 剥离仅包裹空参数的成对括号，如 `[{quality}]` -> `\u0000`
    rendered = rendered.replaceAll(
      RegExp(r'[\(\[【（]\s*\u0000+\s*[\)\]】）]'),
      sentinel,
    );
    // 2. 合并相邻空参数及其中间分隔符
    rendered = rendered.replaceAll(
      RegExp(r'\u0000(?:[\s_\-\.·]+\u0000)+'),
      sentinel,
    );
    // 3. 空参数夹在两个非空内容之间时仅保留单侧分隔符
    rendered = rendered.replaceAllMapped(
      RegExp(r'([\s_\-\.·])\u0000[\s_\-\.·]+'),
      (m) => m.group(1)!,
    );
    // 4. 清理段首与段尾因空参数残留的分隔符
    rendered = rendered.replaceAll(RegExp(r'^\u0000+[\s_\-\.·]*'), '');
    rendered = rendered.replaceAll(RegExp(r'[\s_\-\.·]*\u0000+$'), '');
    rendered = rendered.replaceAll(sentinel, '');

    final sanitized = _sanitizePathComponent(
      rendered,
      fallback: '',
      maxLength: maxLength,
    );
    if (sanitized == '.' || sanitized == '..') return '';
    return sanitized;
  }

  static String _sanitizePathComponent(
    String raw, {
    required String fallback,
    int maxLength = 56,
  }) {
    var cleaned = raw
        .replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1F\x7F]'), '_')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    cleaned = cleaned.replaceAll(RegExp(r'^\.+|\.+$'), '').trim();
    if (cleaned.isEmpty) return fallback;
    if (cleaned.length > maxLength) {
      cleaned = cleaned.substring(0, maxLength).trim();
    }
    return cleaned.isEmpty ? fallback : cleaned;
  }

  /// 若 `rootDir` 下已存在模板对应的子目录，则返回该子目录路径；否则回退返回 `rootDir.path`。
  static String resolveExistingSubdirectoryPath(
    Directory rootDir,
    List<String> subDirectories,
  ) {
    if (subDirectories.isEmpty) return rootDir.path;
    final subDir = Directory(p.joinAll([rootDir.path, ...subDirectories]));
    return subDir.existsSync() ? subDir.path : rootDir.path;
  }

  /// 确保目标目录内不会覆盖同名截图文件（若存在冲突则依次追加 `_1`、`_2`）。
  static File allocateUniqueFile(Directory directory, String fileName) {
    var candidate = File(p.join(directory.path, fileName));
    if (!candidate.existsSync()) return candidate;
    final stem = p.basenameWithoutExtension(fileName);
    final ext = p.extension(fileName);
    for (var i = 1; i <= 999; i++) {
      candidate = File(p.join(directory.path, '${stem}_$i$ext'));
      if (!candidate.existsSync()) return candidate;
    }
    final ts = DateTime.now().millisecondsSinceEpoch;
    return File(p.join(directory.path, '${stem}_$ts$ext'));
  }

  /// 将底图（按可选 `videoCropRect` 裁切去黑边）与可选透明弹幕叠加层合成为最终高分 PNG 字节流。
  static Future<({Uint8List pngBytes, int width, int height})> composeToPng({
    required ui.Image videoImage,
    ui.Image? danmakuImage,
    Rect? videoCropRect,
    bool preserveFullStageForDanmaku = false,
  }) async {
    final srcVideoRect = videoCropRect ??
        Rect.fromLTWH(
          0,
          0,
          videoImage.width.toDouble(),
          videoImage.height.toDouble(),
        );

    final bool keepFullStage =
        danmakuImage != null && preserveFullStageForDanmaku;

    final int outW = keepFullStage
        ? videoImage.width
        : math.max(1, srcVideoRect.width.round());
    final int outH = keepFullStage
        ? videoImage.height
        : math.max(1, srcVideoRect.height.round());

    final dstRect = Rect.fromLTWH(0, 0, outW.toDouble(), outH.toDouble());
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder, dstRect);

    final paint = Paint()
      ..isAntiAlias = true
      ..filterQuality = FilterQuality.high;

    if (keepFullStage) {
      canvas.drawImageRect(
        videoImage,
        Rect.fromLTWH(
          0,
          0,
          videoImage.width.toDouble(),
          videoImage.height.toDouble(),
        ),
        dstRect,
        paint,
      );
      canvas.drawImageRect(
        danmakuImage,
        Rect.fromLTWH(
          0,
          0,
          danmakuImage.width.toDouble(),
          danmakuImage.height.toDouble(),
        ),
        dstRect,
        paint,
      );
    } else {
      canvas.drawImageRect(videoImage, srcVideoRect, dstRect, paint);
      if (danmakuImage != null) {
        final scaleX = danmakuImage.width / videoImage.width;
        final scaleY = danmakuImage.height / videoImage.height;
        final danmakuSrcRect = Rect.fromLTWH(
          srcVideoRect.left * scaleX,
          srcVideoRect.top * scaleY,
          srcVideoRect.width * scaleX,
          srcVideoRect.height * scaleY,
        );
        canvas.drawImageRect(danmakuImage, danmakuSrcRect, dstRect, paint);
      }
    }

    final picture = recorder.endRecording();
    ui.Image? outputImage;
    try {
      outputImage = await picture.toImage(outW, outH);
      final byteData = await outputImage.toByteData(
        format: ui.ImageByteFormat.png,
      );
      if (byteData == null) {
        throw StateError('无法将截图编码为 PNG 格式');
      }
      return (
        pngBytes: byteData.buffer.asUint8List(
          byteData.offsetInBytes,
          byteData.lengthInBytes,
        ),
        width: outW,
        height: outH,
      );
    } finally {
      outputImage?.dispose();
      picture.dispose();
    }
  }

  /// 执行一次完整的播放器画面截取并落盘保存。
  static Future<VideoScreenshotResult> captureAndSave({
    required VideoScreenshotMode mode,
    required GlobalKey videoBoundaryKey,
    required GlobalKey danmakuBoundaryKey,
    required PlayerEngine engine,
    required double devicePixelRatio,
    required String baseTitle,
    int? subjectId,
    double? episodeSort,
    int? episodeType,
    String? episodeLabel,
    String? episodeTitle,
    required Duration position,
    String? customSaveDirectory,
    String? pathTemplate,
    bool danmakuEnabled = true,
  }) async {
    final videoBoundary =
        videoBoundaryKey.currentContext?.findRenderObject()
            as RenderRepaintBoundary?;
    if (videoBoundary == null || !videoBoundary.hasSize) {
      throw StateError('当前视频画布尚未就绪，无法截图');
    }

    final boundarySize = videoBoundary.size;
    final sourceSize = engine.sourceVideoSize;
    final renderOutputSize = engine.currentRenderOutputSize;
    final fittedRect = computeFittedVideoRect(
      boundarySize: boundarySize,
      videoSize: sourceSize,
    );
    final captureRatio = computeCapturePixelRatio(
      boundarySize: boundarySize,
      fittedVideoRect: fittedRect,
      renderOutputSize: renderOutputSize,
      devicePixelRatio: devicePixelRatio,
    );

    final shaderActive = engine.activeShaderPreset != ShaderPreset.off;
    final enhancementBadge = engine.activeShaderPreset.shortBadge;

    ui.Image? videoImage;
    ui.Image? danmakuImage;
    var usedNativeFallback = false;
    var capturedFromGpuTexture = false;

    try {
      // 同帧优先捕获 GPU 视频纹理层（含 Anime4K 超分 + 补帧 + libass ASS 字幕）与透明弹幕层
      final danmakuBoundary =
          (mode == VideoScreenshotMode.withDanmaku && danmakuEnabled)
              ? (danmakuBoundaryKey.currentContext?.findRenderObject()
                  as RenderRepaintBoundary?)
              : null;

      final videoFuture = videoBoundary.toImage(pixelRatio: captureRatio);
      final danmakuFuture = (danmakuBoundary != null && danmakuBoundary.hasSize)
          ? danmakuBoundary.toImage(pixelRatio: captureRatio)
          : Future<ui.Image?>.value(null);

      videoImage = await videoFuture;
      danmakuImage = await danmakuFuture;

      // 活性校验：检查 GPU 纹理层是否捕获到真实画面而非驱动异常空白帧
      final rawRgba = await videoImage.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      );
      final normalizedCrop = Rect.fromLTWH(
        (fittedRect.left / boundarySize.width).clamp(0.0, 1.0),
        (fittedRect.top / boundarySize.height).clamp(0.0, 1.0),
        (fittedRect.width / boundarySize.width).clamp(0.0, 1.0),
        (fittedRect.height / boundarySize.height).clamp(0.0, 1.0),
      );
      final gpuValid =
          rawRgba != null &&
          isRgbaFrameVisuallyValid(
            rawRgba,
            videoImage.width,
            videoImage.height,
            normalizedRegion: normalizedCrop,
          );

      if (gpuValid) {
        capturedFromGpuTexture = true;
      } else {
        // 自动兜底：回退至 libmpv 原生 screenshot-raw subtitles 捕获含字幕原画帧
        final nativeBytes = await engine.captureNativeRawScreenshot(
          includeSubtitles: true,
        );
        if (nativeBytes != null && nativeBytes.isNotEmpty) {
          final codec = await ui.instantiateImageCodec(nativeBytes);
          try {
            final frame = await codec.getNextFrame();
            videoImage.dispose();
            videoImage = frame.image;
            usedNativeFallback = true;
          } finally {
            codec.dispose();
          }
        }
      }

      // 判断是否存在明显黑边（如 16:10 全屏）：纯净截图始终裁去黑边，含弹幕截图保留完整舞台避免裁断顶/底弹幕
      final hasLetterbox =
          (fittedRect.width < boundarySize.width - 4.0) ||
          (fittedRect.height < boundarySize.height - 4.0);

      final Rect? cropRectInPixels;
      if (usedNativeFallback) {
        // libmpv 原生帧本身已无黑边
        cropRectInPixels = null;
      } else {
        final scaleX = videoImage.width / boundarySize.width;
        final scaleY = videoImage.height / boundarySize.height;
        cropRectInPixels = Rect.fromLTWH(
          fittedRect.left * scaleX,
          fittedRect.top * scaleY,
          fittedRect.width * scaleX,
          fittedRect.height * scaleY,
        );
      }

      final composed = await composeToPng(
        videoImage: videoImage,
        danmakuImage: danmakuImage,
        videoCropRect: cropRectInPixels,
        preserveFullStageForDanmaku:
            !usedNativeFallback && hasLetterbox && danmakuImage != null,
      );

      final rootDir = await resolveSaveDirectory(
        customDirectory: customSaveDirectory,
      );
      final qualityTag = (shaderActive && capturedFromGpuTexture)
          ? formatQualityTag(engine.activeShaderPreset)
          : null;
      final resolvedPath = resolvePathFromTemplate(
        template: pathTemplate,
        baseTitle: baseTitle,
        subjectId: subjectId,
        episodeSort: episodeSort,
        episodeType: episodeType,
        episodeLabel: episodeLabel,
        episodeTitle: episodeTitle,
        position: position,
        mode: mode,
        qualityTag: qualityTag,
        width: composed.width,
        height: composed.height,
      );
      final targetDir = resolvedPath.subDirectories.isEmpty
          ? rootDir
          : Directory(p.joinAll([rootDir.path, ...resolvedPath.subDirectories]));
      if (!targetDir.existsSync()) {
        await targetDir.create(recursive: true);
      }
      final targetFile = allocateUniqueFile(targetDir, resolvedPath.fileName);
      await targetFile.writeAsBytes(composed.pngBytes, flush: true);

      return VideoScreenshotResult(
        filePath: targetFile.path,
        directoryPath: targetDir.path,
        width: composed.width,
        height: composed.height,
        mode: mode,
        capturedWithEnhancement: shaderActive && capturedFromGpuTexture,
        enhancementLabel:
            (shaderActive && capturedFromGpuTexture) ? enhancementBadge : null,
        usedNativeFallback: usedNativeFallback,
      );
    } finally {
      videoImage?.dispose();
      danmakuImage?.dispose();
    }
  }
}
