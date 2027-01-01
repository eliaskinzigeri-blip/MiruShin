import '../../core/perso_build.dart';
import '../../shared/models/media_item.dart';
import 'series_seasons.dart';

/// A recut version named by the addon, such as « One Piece — Kai ».
bool isKaiTitle(MediaItem item) =>
    RegExp(r' — .*\bkai\b', caseSensitive: false).hasMatch(item.title);

bool _isSerial(MediaItem item) =>
    item.type == MediaType.anime &&
    !item.isReading &&
    const <String>{
      'TV',
      'TV_SHORT',
      'ONA',
    }.contains((item.externalIds['anilist_format'] ?? '').toUpperCase());

/// Keeps one row per anime, where its first season stands in [rows].
///
/// AniList lists every season on its own. Films, specials and sequels with
/// their own name stay. [prefer] picks the season to show; by default it is
/// the first one released.
List<T> onePerAnime<T>(
  List<T> rows,
  MediaItem Function(T row) itemOf, {
  bool Function(T row)? prefer,
  bool keepFirst = false,
}) {
  if (!PersoBuild.groupSeasons) return rows;
  final List<MediaItem> roots = <MediaItem>[
    for (final T row in rows)
      if (_isSerial(itemOf(row)) && !isLaterSeason(itemOf(row))) itemOf(row),
  ];
  final Map<String, int> places = <String, int>{};
  final List<T> kept = <T>[];
  for (final T row in rows) {
    final MediaItem item = itemOf(row);
    if (!_isSerial(item)) {
      kept.add(row);
      continue;
    }
    final String key = animeKey(item, roots);
    final int? place = places[key];
    if (place == null) {
      places[key] = kept.length;
      kept.add(row);
      continue;
    }
    if (keepFirst) continue;
    final T shown = kept[place];
    final bool wanted = prefer?.call(row) ?? false;
    final bool shownWanted = prefer?.call(shown) ?? false;
    if (wanted != shownWanted ? wanted : _comesBefore(item, itemOf(shown))) {
      kept[place] = row;
    }
  }
  return kept;
}

bool _comesBefore(MediaItem a, MediaItem b) {
  final bool later = isLaterSeason(a);
  if (later != isLaterSeason(b)) return !later;
  return a.year > 0 && b.year > 0 && a.year < b.year;
}
