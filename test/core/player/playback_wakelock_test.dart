import 'package:bangumi_player/core/player/playback_wakelock.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('PlaybackWakelockManager 防息屏状态机', () {
    test('播放与暂停切换保持严格幂等，且 dispose 自动释放锁', () async {
      var acquires = 0;
      var releases = 0;

      final manager = PlaybackWakelockManager(
        acquireOverride: () async => acquires++,
        releaseOverride: () async => releases++,
        isTestEnvOverride: false,
      );

      expect(manager.isHeld, isFalse);

      // 连续申请两次只触发一次底层锁申请
      await manager.setPlaying(true);
      await manager.setPlaying(true);
      expect(manager.isHeld, isTrue);
      expect(acquires, 1);
      expect(releases, 0);

      // 暂停后立即释放，连续暂停不重复释放
      await manager.setPlaying(false);
      await manager.setPlaying(false);
      expect(manager.isHeld, isFalse);
      expect(acquires, 1);
      expect(releases, 1);

      // 恢复播放再次获取，dispose 时自动回收并拒绝后续申请
      await manager.setPlaying(true);
      expect(manager.isHeld, isTrue);
      expect(acquires, 2);

      await manager.dispose();
      expect(manager.isHeld, isFalse);
      expect(releases, 2);

      await manager.setPlaying(true);
      expect(manager.isHeld, isFalse);
      expect(acquires, 2);
    });
  });
}
