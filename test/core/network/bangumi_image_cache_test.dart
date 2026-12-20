import 'package:bangumi_player/core/network/bangumi_image_cache.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('BangumiCachedImage 将桌面端 ImageCache 收敛至 120MiB/240张 并直接使用 NetworkImage',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: SizedBox(
          width: 180,
          height: 256,
          child: BangumiCachedImage(
            url: 'https://lain.bgm.tv/r/800/pic/cover/l/75/c1/431767.jpg',
            fallback: Text('占位图'),
          ),
        ),
      ),
    );

    final cache = PaintingBinding.instance.imageCache;
    expect(cache.maximumSize, 240);
    expect(cache.maximumSizeBytes, 120 * 1024 * 1024);

    final img = tester.widget<Image>(find.byType(Image));
    expect(img.image, isA<NetworkImage>());
    expect(tester.takeException(), isNull);
  });
}
