import 'package:material_ui/material_ui.dart';

/// 轻量级统一 Bangumi 图片组件（直接使用服务端 `medium` `/r/800/` 图源 + 原生 `Image.network`）：
///
/// 由于封面已在 URL 层统一规范为服务端预缩放的 `medium`（800 宽，约 150~220 KB，解码占内存约 3.4 MiB），
/// 客户端无需再传 `cacheWidth` 做二次 `ResizeImage` 降采样，直接以原始 `NetworkImage` 存入 300 MiB 桌面端缓存池，
/// 单次会话可常驻约 90 张原汁原味的 800 宽封面，列表上下往返滚动与进入详情页均零延迟命中。
class BangumiCachedImage extends StatelessWidget {
  const BangumiCachedImage({
    super.key,
    required this.url,
    required this.fallback,
    this.fit = BoxFit.cover,
    this.alignment = Alignment.center,
  });

  static bool _configured = false;

  /// 将桌面端内存位图缓存控制在 120 MiB / 240 张（可同时常驻约 36~40 张 `medium` 800 宽封面，兼顾滚动流畅与低内存占用）。
  static void ensureDesktopImageCacheConfigured() {
    if (_configured) return;
    _configured = true;
    final cache = PaintingBinding.instance.imageCache;
    cache.maximumSize = 240;
    cache.maximumSizeBytes = 120 * 1024 * 1024;
  }

  final String? url;
  final Widget fallback;
  final BoxFit fit;
  final Alignment alignment;

  @override
  Widget build(BuildContext context) {
    ensureDesktopImageCacheConfigured();
    final raw = url?.trim();
    if (raw == null || raw.isEmpty) return fallback;

    return Image.network(
      raw,
      fit: fit,
      alignment: alignment,
      gaplessPlayback: true,
      excludeFromSemantics: true,
      frameBuilder: (_, child, frame, wasSynchronouslyLoaded) {
        if (wasSynchronouslyLoaded || frame != null) return child;
        return fallback;
      },
      errorBuilder: (_, _, _) => fallback,
    );
  }
}
