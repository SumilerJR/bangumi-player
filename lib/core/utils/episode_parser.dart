import 'package:path/path.dart' as p;

/// Fallback regex parser for extracting episode numbers from anime filenames.
///
/// Supports integer and decimal episodes (e.g. `01`, `12.5`, `S01E05`,
/// `第08话`, `[03v2]`, `- 07`) while ignoring resolutions, codecs, years,
/// and CRC32 tags.
class EpisodeParser {
  const EpisodeParser._();

  static final RegExp _noisePattern = RegExp(
    r'(?:2160|1080|720|480)[pi]|'
    r'\b(?:x264|x265|h\.?264|h\.?265|hevc|avc|av1|flac|aac|ac3|dts|10bit|8bit|web-?dl|bdrip|webrip)\b|'
    r'\[[0-9A-Fa-f]{8}\]|'
    r'\b(?:19|20)\d{2}\b',
    caseSensitive: false,
  );

  static final List<RegExp> _patterns = [
    // S01E05, S2E12.5, E05, EP05, EP 12.5 (allow '_' or '.' delimiters)
    RegExp(
      r'(?:^|[\s._\-\[\(])(?:S\d{1,2}\s*)?(?:EP?|Episode)\s*0*(\d{1,4}(?:\.\d+)?)(?:v\d+)?(?=$|[\s._\-\]\)]|[^\d.])',
      caseSensitive: false,
    ),
    // Chinese / Japanese episode markers: 第05话, 第12.5集, 第3話
    RegExp(r'第\s*0*(\d{1,4}(?:\.\d+)?)\s*[话話集回]'),
    // Dash-delimited episode number: "Title - 05 [1080p]" or "Title - 12.5v2"
    RegExp(
      r'(?:^|[\s_])-\s*0*(\d{1,4}(?:\.\d+)?)(?:v\d+)?(?:\s|\[|\(|【|$)',
      caseSensitive: false,
    ),
    // Bracketed episode number: "[05]", "[12.5]", "[08v2]", "【03】"
    RegExp(
      r'[\[【]\s*0*(\d{1,4}(?:\.\d+)?)(?:v\d+)?\s*[\]】]',
      caseSensitive: false,
    ),
    // Trailing standalone number before end/tags: "Frieren 14"
    RegExp(r'(?:^|[\s_])0*(\d{1,3}(?:\.\d+)?)(?:v\d+)?$'),
  ];

  /// Parses the episode number from a filename or full path, returning `null`
  /// when no reliable episode number can be extracted.
  static double? parse(String fileNameOrPath) {
    final baseName = p.basenameWithoutExtension(fileNameOrPath).trim();
    if (baseName.isEmpty) {
      return null;
    }

    final cleaned = baseName.replaceAll(_noisePattern, ' ').trim();
    for (final pattern in _patterns) {
      final match = pattern.firstMatch(cleaned);
      if (match != null) {
        final raw = match.group(1);
        if (raw != null) {
          final parsed = double.tryParse(raw);
          if (parsed != null && parsed >= 0) {
            return parsed;
          }
        }
      }
    }
    return null;
  }
}
