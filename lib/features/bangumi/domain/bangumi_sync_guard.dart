import 'bangumi_models.dart';

/// Enforces the "Bangumi-first, read-heavy / write-minimal" sync state machine:
///
/// - Never creates or mutates subject-level collection status on Bangumi.
/// - Only allows marking a single episode as watched (`type = 2`) when the
///   anime is currently in Bangumi's **"Watching" (`doing = 3`)** state.
class BangumiSyncGuard {
  const BangumiSyncGuard._();

  static final RegExp _subjectIdRegex = RegExp(r'/subject/(\d+)');

  /// Extracts `bgm_subject_id` from DanDanPlay's `bangumi.bangumiUrl`.
  static int? extractSubjectIdFromUrl(String? bangumiUrl) {
    if (bangumiUrl == null || bangumiUrl.trim().isEmpty) {
      return null;
    }
    final match = _subjectIdRegex.firstMatch(bangumiUrl);
    if (match == null) return null;
    return int.tryParse(match.group(1)!);
  }

  /// Evaluates whether a single episode is eligible to be marked watched on
  /// Bangumi without mutating the subject's collection status.
  static BangumiSyncOutcome evaluateEligibility({
    required bool hasToken,
    required int? bgmSubjectId,
    required int? bgmEpisodeId,
    required int? bangumiCollectionType,
    required bool alreadySynced,
    required double progressRatio,
    required double threshold,
  }) {
    if (!hasToken) {
      return BangumiSyncOutcome.skippedNoToken;
    }
    if (bgmSubjectId == null || bgmEpisodeId == null) {
      return BangumiSyncOutcome.skippedNoMapping;
    }
    if (alreadySynced) {
      return BangumiSyncOutcome.skippedAlreadySynced;
    }
    if (progressRatio < threshold) {
      return BangumiSyncOutcome.skippedBelowThreshold;
    }
    if (bangumiCollectionType != BangumiCollectionType.doing) {
      return BangumiSyncOutcome.skippedNotWatching;
    }
    return BangumiSyncOutcome.synced;
  }

  /// Convenience predicate for checking whether marking watched is allowed.
  static bool canMarkEpisodeWatched({
    required int? bangumiCollectionType,
    required bool alreadySynced,
    required double progressRatio,
    required double threshold,
  }) {
    return !alreadySynced &&
        bangumiCollectionType == BangumiCollectionType.doing &&
        progressRatio >= threshold;
  }
}
