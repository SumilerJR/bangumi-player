import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:bangumi_player/core/player/video_screenshot_service.dart';
import 'package:bangumi_player/core/utils/external_url_launcher.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Future<ui.Image> _solidImage(int width, int height, Color color) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawRect(
    Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    Paint()..color = color,
  );
  final picture = recorder.endRecording();
  final img = await picture.toImage(width, height);
  picture.dispose();
  return img;
}

Future<ui.Image> _transparentWithBanner(
  int width,
  int height,
  Rect bannerRect,
  Color bannerColor,
) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawRect(bannerRect, Paint()..color = bannerColor);
  final picture = recorder.endRecording();
  final img = await picture.toImage(width, height);
  picture.dispose();
  return img;
}

void main() {
  group('VideoScreenshotService 几何计算、活性校验与双层合成', () {
    test('computeFittedVideoRect 准确裁除 16:10 全屏上下黑边与 4:3 左右柱状黑边', () {
      // 16:9 番剧在 16:10 全屏舞台（1600x1000）中：有效高 900，上下各留 50px 黑边
      final letterboxed = VideoScreenshotService.computeFittedVideoRect(
        boundarySize: const Size(1600, 1000),
        videoSize: const Size(1920, 1080),
      );
      expect(letterboxed.left, closeTo(0, 0.01));
      expect(letterboxed.top, closeTo(50, 0.01));
      expect(letterboxed.width, closeTo(1600, 0.01));
      expect(letterboxed.height, closeTo(900, 0.01));

      // 4:3 老番在 16:9 窗口（1600x900）中：有效宽 1200，左右各留 200px 黑边
      final pillarboxed = VideoScreenshotService.computeFittedVideoRect(
        boundarySize: const Size(1600, 900),
        videoSize: const Size(1440, 1080),
      );
      expect(pillarboxed.left, closeTo(200, 0.01));
      expect(pillarboxed.top, closeTo(0, 0.01));
      expect(pillarboxed.width, closeTo(1200, 0.01));
      expect(pillarboxed.height, closeTo(900, 0.01));
    });

    test('computeCapturePixelRatio 在小窗口开启 4K Anime4K 时自动放大倍率以保留 3840×2160 细节', () {
      final ratio = VideoScreenshotService.computeCapturePixelRatio(
        boundarySize: const Size(960, 540),
        fittedVideoRect: const Rect.fromLTWH(0, 0, 960, 540),
        renderOutputSize: const Size(3840, 2160),
        devicePixelRatio: 2.0,
      );
      expect(ratio, closeTo(4.0, 0.01));

      // 超过 4K 上限时自动钳制防止内存暴涨
      final clamped = VideoScreenshotService.computeCapturePixelRatio(
        boundarySize: const Size(1920, 1080),
        fittedVideoRect: const Rect.fromLTWH(0, 0, 1920, 1080),
        renderOutputSize: const Size(7680, 4320),
        devicePixelRatio: 2.0,
      );
      expect(clamped, closeTo(2.0, 0.01));
    });

    test('isRgbaFrameVisuallyValid 正确识别全透明/纯黑失效纹理与有效视频画面', () {
      const w = 36;
      const h = 36;
      final zeroBuf = ByteData(w * h * 4);
      expect(VideoScreenshotService.isRgbaFrameVisuallyValid(zeroBuf, w, h), isFalse);

      final blackOpaque = ByteData(w * h * 4);
      for (var i = 0; i < w * h; i++) {
        blackOpaque.setUint8(i * 4 + 3, 255);
      }
      expect(
        VideoScreenshotService.isRgbaFrameVisuallyValid(blackOpaque, w, h),
        isFalse,
      );

      // 在中心采样点写入彩色像素
      final cx = w ~/ 2;
      final cy = h ~/ 2;
      final idx = (cy * w + cx) * 4;
      blackOpaque.setUint8(idx, 240);
      blackOpaque.setUint8(idx + 1, 145);
      blackOpaque.setUint8(idx + 2, 153);
      expect(
        VideoScreenshotService.isRgbaFrameVisuallyValid(blackOpaque, w, h),
        isTrue,
      );
    });

    test('composeToPng 正确输出纯净裁切图与叠加透明弹幕层的完整合成图', () async {
      // 模拟含上下 10px 黑边的 100x60 视频图（中间 100x40 为深蓝画面）
      final videoRecorder = ui.PictureRecorder();
      final videoCanvas = Canvas(videoRecorder);
      videoCanvas.drawRect(
        const Rect.fromLTWH(0, 0, 100, 60),
        Paint()..color = const Color(0xFF000000),
      );
      videoCanvas.drawRect(
        const Rect.fromLTWH(0, 10, 100, 40),
        Paint()..color = const Color(0xFF204080),
      );
      final videoPic = videoRecorder.endRecording();
      final videoImg = await videoPic.toImage(100, 60);
      videoPic.dispose();

      // 透明弹幕层：在顶部 (10, 15, 30x10) 绘制纯红弹幕条
      final danmakuImg = await _transparentWithBanner(
        100,
        60,
        const Rect.fromLTWH(10, 15, 30, 10),
        const Color(0xFFFF0000),
      );

      try {
        // 1. 纯净模式（无弹幕，裁去黑边 -> 100x40，全蓝无红）
        final clean = await VideoScreenshotService.composeToPng(
          videoImage: videoImg,
          videoCropRect: const Rect.fromLTWH(0, 10, 100, 40),
        );
        expect(clean.width, 100);
        expect(clean.height, 40);
        expect(clean.pngBytes, isNotEmpty);

        final cleanCodec = await ui.instantiateImageCodec(clean.pngBytes);
        final cleanFrame = await cleanCodec.getNextFrame();
        final cleanRgba = await cleanFrame.image.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        );
        final cleanOffset = (10 * 100 + 20) * 4;
        expect(cleanRgba!.getUint8(cleanOffset), 0x20);
        expect(cleanRgba.getUint8(cleanOffset + 2), 0x80);
        cleanFrame.image.dispose();
        cleanCodec.dispose();

        // 2. 完整模式（含弹幕 -> 叠加红色弹幕条，其余区域仍为蓝色底图）
        final withDanmaku = await VideoScreenshotService.composeToPng(
          videoImage: videoImg,
          danmakuImage: danmakuImg,
          videoCropRect: const Rect.fromLTWH(0, 10, 100, 40),
        );
        expect(withDanmaku.width, 100);
        expect(withDanmaku.height, 40);

        final fullCodec = await ui.instantiateImageCodec(withDanmaku.pngBytes);
        final fullFrame = await fullCodec.getNextFrame();
        final fullRgba = await fullFrame.image.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        );
        // 对应原图 y=20 -> 裁切后 y=10, x=20 处于红色弹幕条内
        final hitOffset = (10 * 100 + 20) * 4;
        expect(fullRgba!.getUint8(hitOffset), greaterThan(220));
        // 底部 y=35, x=20 仍为视频底图蓝
        final missOffset = (35 * 100 + 20) * 4;
        expect(fullRgba.getUint8(missOffset + 2), greaterThan(100));
        fullFrame.image.dispose();
        fullCodec.dispose();
      } finally {
        videoImg.dispose();
        danmakuImg.dispose();
      }
    });

    test('buildFileName 清洗非法路径字符并附加超分与弹幕标识，allocateUniqueFile 避免重名覆盖', () async {
      final name = VideoScreenshotService.buildFileName(
        baseTitle: 'Re:从零开始/异世界?生活*',
        episodeLabel: '第 08 话',
        position: const Duration(minutes: 14, seconds: 22, milliseconds: 350),
        mode: VideoScreenshotMode.withDanmaku,
        enhancementTag: '4K HQ',
      );
      expect(name, 'Re_从零开始_异世界_生活__第08话_14-22-350_4KHQ_弹幕.png');
      expect(name.contains('/'), isFalse);
      expect(name.contains(':'), isFalse);

      final tempDir = await Directory.systemTemp.createTemp('shot_unique_');
      addTearDown(() async {
        if (tempDir.existsSync()) await tempDir.delete(recursive: true);
      });
      final first = VideoScreenshotService.allocateUniqueFile(tempDir, 'a.png');
      await first.writeAsBytes([1, 2, 3]);
      final second = VideoScreenshotService.allocateUniqueFile(tempDir, 'a.png');
      expect(second.path.endsWith('a_1.png'), isTrue);
    });

    test('resolveSaveDirectory 优先定位系统 Pictures/BangumiPlayer 并支持自定义路径', () async {
      final fakeHome = await Directory.systemTemp.createTemp('shot_home_');
      addTearDown(() async {
        if (fakeHome.existsSync()) await fakeHome.delete(recursive: true);
      });
      final pics = Directory('${fakeHome.path}/Pictures')..createSync();
      expect(pics.existsSync(), isTrue);

      final resolved = await VideoScreenshotService.resolveSaveDirectory(
        environmentOverride: {'HOME': fakeHome.path},
        operatingSystemOverride: 'macos',
      );
      expect(resolved.path, '${fakeHome.path}/Pictures/BangumiPlayer');
      expect(resolved.existsSync(), isTrue);

      final customPath = '${fakeHome.path}/CustomShots';
      final customResolved = await VideoScreenshotService.resolveSaveDirectory(
        customDirectory: customPath,
      );
      expect(customResolved.path, customPath);
      expect(customResolved.existsSync(), isTrue);
    });

    test('ExternalUrlLauncher.openLocalDirectory 按平台调用对应文件管理器', () async {
      final calls = <(String, List<String>)>[];
      Future<ProcessResult> fakeRun(String exe, List<String> args) async {
        calls.add((exe, args));
        return ProcessResult(1, 0, '', '');
      }

      expect(
        await ExternalUrlLauncher.openLocalDirectory(
          '/tmp/shots',
          platformOverride: 'macos',
          processRunner: fakeRun,
        ),
        isTrue,
      );
      expect(calls.last.$1, '/usr/bin/open');
      expect(calls.last.$2, ['/tmp/shots']);

      expect(
        await ExternalUrlLauncher.openLocalDirectory(
          r'C:\Users\demo\Pictures\BangumiPlayer',
          platformOverride: 'windows',
          processRunner: fakeRun,
        ),
        isTrue,
      );
      expect(calls.last.$1, 'explorer');
      expect(calls.last.$2, [r'C:\Users\demo\Pictures\BangumiPlayer']);
    });

    test('composeToPng 保留全舞台模式时完整输出黑边内弹幕', () async {
      final video = await _solidImage(80, 50, const Color(0xFF102030));
      final danmaku = await _transparentWithBanner(
        80,
        50,
        const Rect.fromLTWH(0, 0, 80, 6),
        const Color(0xFF00FF00),
      );
      try {
        final out = await VideoScreenshotService.composeToPng(
          videoImage: video,
          danmakuImage: danmaku,
          videoCropRect: const Rect.fromLTWH(0, 8, 80, 34),
          preserveFullStageForDanmaku: true,
        );
        expect(out.width, 80);
        expect(out.height, 50);
      } finally {
        video.dispose();
        danmaku.dispose();
      }
    });
  });
}
