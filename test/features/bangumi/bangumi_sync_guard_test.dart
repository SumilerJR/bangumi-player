import 'package:bangumi_player/features/bangumi/domain/bangumi_models.dart';
import 'package:bangumi_player/features/bangumi/domain/bangumi_sync_guard.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('BangumiSyncGuard.extractSubjectIdFromUrl', () {
    test('extracts subject id from standard bgm.tv and bangumi.tv URLs', () {
      expect(
        BangumiSyncGuard.extractSubjectIdFromUrl(
          'https://bgm.tv/subject/400602',
        ),
        equals(400602),
      );
      expect(
        BangumiSyncGuard.extractSubjectIdFromUrl(
          'http://bangumi.tv/subject/12345?from=dandan',
        ),
        equals(12345),
      );
      expect(BangumiSyncGuard.extractSubjectIdFromUrl(''), isNull);
      expect(BangumiSyncGuard.extractSubjectIdFromUrl(null), isNull);
      expect(
        BangumiSyncGuard.extractSubjectIdFromUrl('https://bgm.tv/ep/999'),
        isNull,
      );
    });
  });

  group('BangumiSyncGuard watching-only state machine', () {
    test('allows marking episode watched ONLY when Bangumi status is doing (3)', () {
      final result = BangumiSyncGuard.evaluateEligibility(
        hasToken: true,
        bgmSubjectId: 400602,
        bgmEpisodeId: 123456,
        bangumiCollectionType: BangumiCollectionType.doing,
        alreadySynced: false,
        progressRatio: 0.86,
        threshold: 0.85,
      );
      expect(result, equals(BangumiSyncOutcome.synced));
    });

    test('skips non-watching states (uncollected, wish, collect, onHold, dropped)', () {
      for (final status in <int?>[
        null,
        BangumiCollectionType.wish,
        BangumiCollectionType.collect,
        BangumiCollectionType.onHold,
        BangumiCollectionType.dropped,
      ]) {
        final result = BangumiSyncGuard.evaluateEligibility(
          hasToken: true,
          bgmSubjectId: 400602,
          bgmEpisodeId: 123456,
          bangumiCollectionType: status,
          alreadySynced: false,
          progressRatio: 0.95,
          threshold: 0.85,
        );
        expect(
          result,
          equals(BangumiSyncOutcome.skippedNotWatching),
          reason: 'Collection status $status must not trigger episode marking',
        );
      }
    });

    test('skips when below threshold, already synced, or missing token/mapping', () {
      expect(
        BangumiSyncGuard.evaluateEligibility(
          hasToken: true,
          bgmSubjectId: 400602,
          bgmEpisodeId: 123456,
          bangumiCollectionType: BangumiCollectionType.doing,
          alreadySynced: false,
          progressRatio: 0.50,
          threshold: 0.85,
        ),
        equals(BangumiSyncOutcome.skippedBelowThreshold),
      );

      expect(
        BangumiSyncGuard.evaluateEligibility(
          hasToken: true,
          bgmSubjectId: 400602,
          bgmEpisodeId: 123456,
          bangumiCollectionType: BangumiCollectionType.doing,
          alreadySynced: true,
          progressRatio: 0.99,
          threshold: 0.85,
        ),
        equals(BangumiSyncOutcome.skippedAlreadySynced),
      );

      expect(
        BangumiSyncGuard.evaluateEligibility(
          hasToken: false,
          bgmSubjectId: 400602,
          bgmEpisodeId: 123456,
          bangumiCollectionType: BangumiCollectionType.doing,
          alreadySynced: false,
          progressRatio: 0.95,
          threshold: 0.85,
        ),
        equals(BangumiSyncOutcome.skippedNoToken),
      );

      expect(
        BangumiSyncGuard.evaluateEligibility(
          hasToken: true,
          bgmSubjectId: 400602,
          bgmEpisodeId: null,
          bangumiCollectionType: BangumiCollectionType.doing,
          alreadySynced: false,
          progressRatio: 0.95,
          threshold: 0.85,
        ),
        equals(BangumiSyncOutcome.skippedNoMapping),
      );
    });
  });
}
