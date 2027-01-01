import '../addons/domain/legacy_js_models.dart';
import 'series_seasons.dart';

/// Where the scans take over from the anime.
typedef AnimeEnd = ({
  /// First chapter to read.
  double chapter,

  /// The anime is still airing: the number follows with some delay.
  bool ongoing,

  /// First chapter after the film that follows, when there is one.
  double? afterFilm,
});

typedef _Part = ({double next, String label});

final RegExp _partPattern = RegExp(
  r'(?:^|/)\s*(?:Vol\.?\s*[\d.]+\s*,?\s*)?Chap\.?\s*(\d+(?:\.\d+)?)'
  r'(\s*Page\s*\d+)?\s*(?:\(([^)]*)\))?',
  caseSensitive: false,
);

/// Reads « Vol 8, Chap 63 (S1) / Vol 21, Chap 181 Page 14 (S3) ».
List<_Part> _parts(String end) => <_Part>[
  for (final RegExpMatch match in _partPattern.allMatches(end))
    (
      // A chapter stopped in the middle is read again.
      next: match[2] != null
          ? double.parse(match[1]!)
          : double.parse(match[1]!).floorToDouble() + 1,
      label: (match[3] ?? '').trim(),
    ),
];

Set<String> _words(String text) => text
    .toLowerCase()
    .split(RegExp(r'[^\p{L}\p{N}]+', unicode: true))
    .where((String word) => word.isNotEmpty)
    .toSet();

/// The chapter that follows the last season available, from the text written
/// by MangaUpdates. Null when it does not clearly speak of that season: an
/// older season would lead to chapters that the anime already tells, and a
/// guess to spoilers.
AnimeEnd? animeEnd(
  String end, {
  required int season,
  required int seasons,
  required String title,
  required int year,
}) {
  final List<_Part> parts = _parts(end);
  if (parts.isEmpty) return null;
  final RegExp film = RegExp(r'\b(movie|film)\b', caseSensitive: false);
  int? found;
  bool ongoing = false;

  // One Piece: « As of EP 1180 ».
  final int current = parts.lastIndexWhere(
    (_Part part) =>
        RegExp(r'\bas of ep', caseSensitive: false).hasMatch(part.label),
  );
  if (current >= 0) {
    found = current;
    ongoing = true;
  }
  if (found == null) {
    int best = -1;
    for (final (int index, _Part part) in parts.indexed) {
      for (final RegExpMatch match in RegExp(
        r'\bS(\d+)(?:P(\d+))?\b',
        caseSensitive: false,
      ).allMatches(part.label)) {
        final int piece = int.parse(match[2] ?? '0');
        if (int.parse(match[1]!) == season && piece >= best) {
          best = piece;
          found = index;
        }
      }
    }
  }
  final bool numbered = parts.any(
    (_Part part) =>
        RegExp(r'\bS\d+', caseSensitive: false).hasMatch(part.label),
  );
  if (found == null && !numbered) {
    // Several adaptations told apart by their year (Hunter x Hunter).
    final int byYear = parts.indexWhere(
      (_Part part) => year > 0 && _words(part.label).contains('$year'),
    );
    if (byYear >= 0) found = byYear;
    if (found == null && seasons == 1) {
      final List<_Part> main = parts
          .where((_Part part) => !film.hasMatch(part.label))
          .toList();
      if (main.length == 1 && main.single.label.isEmpty) {
        found = parts.indexOf(main.single);
      } else {
        // « (Naruto) » and « (Shippuden) »: the last word tells them apart.
        final List<String> words = _words(title).toList();
        for (final (int index, _Part part) in parts.indexed) {
          final Set<String> label = _words(part.label);
          if (label.isNotEmpty &&
              words.isNotEmpty &&
              label.contains(words.last) &&
              words.toSet().containsAll(label)) {
            found = index;
          }
        }
      }
    }
  }
  if (found == null) return null;
  final double chapter = parts[found].next;
  double? afterFilm;
  for (final _Part part in parts.skip(found + 1)) {
    if (film.hasMatch(part.label) && part.next > chapter) {
      afterFilm = part.next;
    }
  }
  return (chapter: chapter, ongoing: ongoing, afterFilm: afterFilm);
}

/// The number of a season as written by the site, « Saison 3 ».
int writtenSeason(LegacyJsSearchResult season) =>
    int.tryParse(
      RegExp(
            r'\bsaison\s*(\d+)',
            caseSensitive: false,
          ).firstMatch(seasonNameOf(season))?[1] ??
          '',
    ) ??
    seasonOf(season);

String chapterLabel(double chapter) =>
    chapter == chapter.roundToDouble() ? '${chapter.round()}' : '$chapter';
