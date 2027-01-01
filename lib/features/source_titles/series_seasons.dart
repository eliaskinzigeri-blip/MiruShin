import 'dart:convert';
import 'dart:math' as math;

import 'package:shared_preferences/shared_preferences.dart';

import '../../shared/models/media_item.dart';
import '../addons/domain/legacy_js_models.dart';
import '../addons/domain/legacy_js_parsers.dart';
import '../media_details/domain/watch_order.dart';
import 'source_title.dart';

/// One work in the source list, with the seasons found behind it.
class SeriesResult extends LegacyJsSearchResult {
  SeriesResult({required LegacyJsSearchResult work, required this.seasons})
    : super(
        addonId: work.addonId,
        addonName: work.addonName,
        title: work.title,
        image: work.image,
        href: work.href,
        languageCode: work.languageCode,
        query: work.query,
        score: seasons.fold(
          work.score,
          (double best, LegacyJsSearchResult s) => math.max(best, s.score),
        ),
        raw: work.raw,
      );

  final List<LegacyJsSearchResult> seasons;

  Map<dynamic, dynamic> get _work => seasons.first.raw['series'] as Map;

  /// A film, as opposed to a series or a special version.
  bool get isFilm => _work['kind'] == 'film';

  /// The regular seasons, as opposed to films, specials and recut versions.
  bool get isMain => _work['kind'] == null || _work['kind'] == 'main';

  /// Name of the film or version alone, without the name of the series.
  String get ownName => '${_work['name'] ?? ''}'.trim();
  String get parent => '${_work['parent'] ?? title}'.trim();

  LegacyJsSearchResult? after(LegacyJsSearchResult season) =>
      seasons.where((next) => seasonOf(next) > seasonOf(season)).firstOrNull;
}

int seasonOf(LegacyJsSearchResult result) => switch (result.raw['season']) {
  final int season when season > 0 => season,
  _ => 1,
};

String seasonNameOf(LegacyJsSearchResult result) {
  final Object? name = result.raw['seasonName'];
  return name is String && name.trim().isNotEmpty ? name.trim() : result.title;
}

/// Groups season rows by work. Results without that information stay as is.
/// Unrelated works are dropped as soon as a good match exists.
List<LegacyJsSearchResult> groupSeries(List<LegacyJsSearchResult> results) {
  final Map<String, List<LegacyJsSearchResult>> groups =
      <String, List<LegacyJsSearchResult>>{};
  for (final LegacyJsSearchResult result in results) {
    groups
        .putIfAbsent('${result.addonId}:${wholeSeries(result).href}', () => [])
        .add(result);
  }
  final List<LegacyJsSearchResult> works = <LegacyJsSearchResult>[
    for (final List<LegacyJsSearchResult> seasons in groups.values)
      if (seasons.first.raw['series'] is Map)
        SeriesResult(
          work: wholeSeries(seasons.first),
          seasons: seasons.toList()
            ..sort((a, b) => seasonOf(a).compareTo(seasonOf(b))),
        )
      else
        ...seasons,
  ]..sort((a, b) => b.score.compareTo(a.score));
  if (works.isEmpty || works.first.score < 0.8) return works;
  return works.where((work) => work.score >= 0.6).toList(growable: false);
}

List<String> _namesOf(MediaItem item) => <String>[
  item.title,
  item.originalTitle,
  ...item.aliases,
].where((String name) => name.trim().isNotEmpty).toList(growable: false);

final RegExp _sequelMarker = RegExp(
  r'\b(season|saison|part|cour|arc|zenpen|kouhen)\b|'
  r'\b(2nd|3rd|[4-9]th|1\dth)\b|\b(ii|iii|iv|v|vi)$|(^|\s)[2-9]$|-hen\b',
  caseSensitive: false,
);

/// Whether AniList names this entry as a later season of the same anime.
/// Naruto Shippuden follows Naruto but is another work.
bool isLaterSeason(MediaItem item) => <String>[
  item.title,
  item.originalTitle,
].any((String name) => _sequelMarker.hasMatch(name.trim()));

bool _isSecondPart(MediaItem item) =>
    <String>[item.title, item.originalTitle].any(
      (String name) => RegExp(
        r'\b(part|cour)\s*([2-9]|ii|iii)\b|\b[2-9](nd|rd|th) cour\b|\bkouhen\b',
        caseSensitive: false,
      ).hasMatch(name),
    );

List<MediaItem> _serial(WatchOrder? order) => <MediaItem>[
  for (final WatchOrderEntry entry in order?.entries ?? const [])
    if (entry.isMainline &&
        const <String>{
          'TV',
          'TV_SHORT',
          'ONA',
        }.contains(entry.media.format.toUpperCase().replaceAll(' ', '_')))
      entry.media.item,
];

/// The first season that [entry] goes on with, or itself. Spin-offs can be
/// released in between, so the name has to start the same way.
MediaItem _rootOf(MediaItem entry, List<MediaItem> serial) {
  if (!isLaterSeason(entry)) return entry;
  final List<String> names = <String>[
    entry.title,
    entry.originalTitle,
  ].map(_plain).where((name) => name.isNotEmpty).toList();
  MediaItem root = entry;
  int longest = 0;
  for (final MediaItem other in serial) {
    if (other.id == entry.id) break;
    if (isLaterSeason(other)) continue;
    for (final String base in <String>[
      other.title,
      other.originalTitle,
    ].map(_plain)) {
      if (base.length > longest &&
          names.any((name) => '$name '.startsWith('$base '))) {
        root = other;
        longest = base.length;
      }
    }
  }
  return root;
}

/// The AniList entries that make one anime with [item], oldest first.
/// Only [item] when the franchise is unknown or [item] is a film or a special.
List<MediaItem> animeEntries(MediaItem item, WatchOrder? order) {
  final List<MediaItem> serial = _serial(order);
  if (!serial.any((entry) => entry.id == item.id)) return <MediaItem>[item];
  final MediaItem root = _rootOf(item, serial);
  return serial
      .where((entry) => _rootOf(entry, serial).id == root.id)
      .toList(growable: false);
}

/// The same key for every season of an anime, from the names alone.
/// [roots] are the first seasons at hand.
String animeKey(MediaItem item, Iterable<MediaItem> roots) {
  if (!isLaterSeason(item)) return item.id;
  final List<String> names = <String>[
    item.title,
    item.originalTitle,
  ].where((name) => name.trim().isNotEmpty).toList();
  String? found;
  int longest = 0;
  for (final MediaItem root in roots) {
    for (final String base in <String>[
      root.title,
      root.originalTitle,
    ].map(_plain)) {
      if (base.length > longest &&
          names.any((name) => '${_plain(name)} '.startsWith('$base '))) {
        found = root.id;
        longest = base.length;
      }
    }
  }
  if (found != null) return found;
  // Two later seasons without the first one: compare what comes before.
  final String name = names.first;
  final int colon = name.indexOf(': ');
  final int marker = _sequelMarker.firstMatch(name)?.start ?? name.length;
  return 'name:${_plain(name.substring(0, colon > 0 && colon < marker ? colon : marker))}';
}

bool isExtraEntry(MediaItem item) =>
    item.type == MediaType.movie ||
    const <String>{
      'MOVIE',
      'OVA',
      'SPECIAL',
      'MUSIC',
    }.contains((item.externalIds['anilist_format'] ?? '').toUpperCase());

LegacyJsSearchResult? _named(MediaItem item, SeriesResult series) {
  final List<LegacyJsSearchResult> matches = series.seasons
      .where(
        (season) => sourceTitleNames(season).any(
          (name) => _namesOf(
            item,
          ).any((title) => legacyJsTitleSimilarity(name, title) >= 0.97),
        ),
      )
      .toList(growable: false);
  return matches.length == 1 ? matches.single : null;
}

/// The AniList entry of each season of [series], by href. A season without a
/// certain entry is absent: its progress must not be sent to another one.
///
/// [episodes] holds the lists already read. They tell sagas numbered after the
/// whole show (One Piece), and seasons that AniList names after their arc.
Map<String, MediaItem> seasonEntries({
  required MediaItem item,
  required SeriesResult series,
  required WatchOrder? order,
  Map<String, List<LegacyJsEpisode>> episodes = const {},
}) {
  if (!series.isMain || isExtraEntry(item)) {
    return <String, MediaItem>{
      if (series.seasons.length == 1) series.seasons.single.href: item,
    };
  }
  final List<MediaItem> serial = _serial(order);
  final List<MediaItem> own = animeEntries(item, order);
  final Map<String, MediaItem> entries = <String, MediaItem>{};
  for (final MediaItem entry in <MediaItem>{...own, ...serial}) {
    final LegacyJsSearchResult? season = _named(entry, series);
    if (season != null) entries.putIfAbsent(season.href, () => entry);
  }
  void add(String href, MediaItem entry) {
    if (!entries.values.any((known) => known.id == entry.id)) {
      entries.putIfAbsent(href, () => entry);
    }
  }

  final String first = series.seasons.first.href;
  if (order != null && own.first.id == serial.firstOrNull?.id) {
    add(first, own.first);
  }
  _alignByLength(series.seasons, own, episodes, entries).forEach(add);
  // The addon keeps the parts of a season together.
  final List<MediaItem> whole = own
      .where((entry) => !_isSecondPart(entry))
      .toList(growable: false);
  for (final List<MediaItem> list in <List<MediaItem>>[own, whole, serial]) {
    if (list.length != series.seasons.length) continue;
    for (final (int index, MediaItem entry) in list.indexed) {
      add(series.seasons[index].href, entry);
    }
  }
  final MediaItem? show = entries[first];
  for (final LegacyJsSearchResult season in series.seasons.skip(1)) {
    final double number = episodes[season.href]?.firstOrNull?.number ?? 1;
    if (show != null &&
        number > 1 &&
        (show.episodeCount == null || show.episodeCount! >= number)) {
      entries.putIfAbsent(season.href, () => show);
    }
  }
  return entries;
}

/// Seasons and entries follow the same order. A season of the addon can hold
/// several entries (two parts), and an entry can have no season here.
/// Returns nothing unless one single reading is possible.
Map<String, MediaItem> _alignByLength(
  List<LegacyJsSearchResult> seasons,
  List<MediaItem> entries,
  Map<String, List<LegacyJsEpisode>> episodes,
  Map<String, MediaItem> known,
) {
  final List<List<int>> solutions = <List<int>>[];
  void search(int season, int from, List<int> chosen) {
    if (solutions.length > 1) return;
    if (season == seasons.length) {
      solutions.add(chosen);
      return;
    }
    final String href = seasons[season].href;
    final int length =
        episodes[href]
            ?.where((e) => e.number == e.number.roundToDouble())
            .length ??
        0;
    final MediaItem? fixed = known[href];
    for (int start = from; start < entries.length; start++) {
      if (fixed != null && entries[start].id != fixed.id) continue;
      int total = 0;
      int end = start;
      while (end < entries.length && total < length) {
        final int? count = entries[end].episodeCount;
        if (count == null || count <= 0) break;
        total += count;
        end++;
      }
      if (length > 0 && total == length) {
        search(season + 1, end, <int>[...chosen, start]);
      } else if (fixed != null) {
        search(season + 1, start + 1, <int>[...chosen, start]);
      }
    }
  }

  search(0, 0, const <int>[]);
  if (solutions.length != 1) return const <String, MediaItem>{};
  return <String, MediaItem>{
    for (final (int season, int entry) in solutions.single.indexed)
      seasons[season].href: entries[entry],
  };
}

String _plain(String text) => text
    .toLowerCase()
    .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ')
    .trim();

/// The work of the addon that [item] stands for, or null when unsure.
SeriesResult? workFor(
  MediaItem item,
  List<LegacyJsSearchResult> results,
  WatchOrder? order,
) {
  final List<SeriesResult> works = results.whereType<SeriesResult>().toList();
  if (!isExtraEntry(item)) {
    final List<SeriesResult> main = works
        .where((work) => work.isMain && work.score >= 0.6)
        .toList(growable: false);
    return main.firstOrNull;
  }
  final List<SeriesResult> films = works
      .where((work) => !work.isMain)
      .toList(growable: false);
  final SeriesResult? named = _filmNamed(item, films);
  if (named != null) return named;
  if (films.isEmpty) {
    return works.length == 1 && works.single.seasons.length == 1
        ? works.single
        : null;
  }
  if (!_isMovie(item)) return null;
  // Japanese and French titles cannot be compared. Both lists follow the
  // order of release, so films between two known ones match one by one.
  final List<MediaItem> movies = <MediaItem>[
    for (final WatchOrderEntry entry in order?.entries ?? const [])
      if (_isMovie(entry.media.item) ||
          entry.media.format.toUpperCase() == 'MOVIE')
        entry.media.item,
  ];
  final List<SeriesResult> real = films.where((f) => f.isFilm).toList();
  final int index = movies.indexWhere((movie) => movie.id == item.id);
  if (movies.length <= 1) return real.length == 1 ? real.single : null;
  if (index < 0) return null;
  int anchor(MediaItem movie) {
    final SeriesResult? film = _filmNamed(movie, films);
    return film == null ? -1 : real.indexOf(film);
  }

  int before = index - 1, after = index + 1;
  while (before >= 0 && anchor(movies[before]) < 0) {
    before--;
  }
  while (after < movies.length && anchor(movies[after]) < 0) {
    after++;
  }
  final int from = before < 0 ? -1 : anchor(movies[before]);
  final int to = after == movies.length ? real.length : anchor(movies[after]);
  // At least one known film, and as many unknown ones on both sides.
  if ((before < 0 && after == movies.length) || to - from != after - before) {
    return null;
  }
  return real[from + index - before];
}

bool _isMovie(MediaItem item) =>
    item.type == MediaType.movie ||
    item.externalIds['anilist_format']?.toUpperCase() == 'MOVIE';

/// Synonyms are written by users and can name another film: titles first.
SeriesResult? _filmNamed(MediaItem item, List<SeriesResult> films) =>
    _filmIn(<String>[item.title, item.originalTitle], films) ??
    _filmIn(item.aliases, films);

SeriesResult? _filmIn(List<String> titles, List<SeriesResult> films) {
  final List<String> names = titles.map(_plain).toList();
  const Set<String> common = <String>{
    'film', 'films', 'movie', 'the', 'le', 'la', 'les', 'un', 'une', //
    'of', 'de', 'du', 'des', 'et', 'and', 'l', 'd', 's', 'a',
  };
  int best = 0;
  final List<SeriesResult> found = <SeriesResult>[];
  for (final SeriesResult film in films) {
    // "RED" must be a word of "One Piece Film: Red".
    final Set<String> series = _plain(film.parent).split(' ').toSet();
    final Set<String> words = _plain(film.ownName)
        .split(' ')
        .where((w) => !common.contains(w) && !series.contains(w))
        .toSet();
    if (words.isEmpty ||
        words.length < best ||
        !names.any((name) => name.split(' ').toSet().containsAll(words))) {
      continue;
    }
    if (words.length > best) found.clear();
    best = words.length;
    found.add(film);
  }
  return found.length == 1 ? found.single : null;
}

/// The season that follows, ready to play.
typedef SeasonStep = ({
  LegacyJsSearchResult source,
  MediaItem item,
  int seasonNumber,
  List<LegacyJsEpisode> episodes,
});

/// Remembers the season watched last, so that the page of the anime goes on
/// with it.
abstract final class LastSeason {
  static String _key(String rootId) => 'perso.lastSeason.$rootId';

  static Future<MediaItem?> of(String rootId) async {
    try {
      final String? saved = (await SharedPreferences.getInstance()).getString(
        _key(rootId),
      );
      return saved == null
          ? null
          : MediaItem.fromJson(jsonDecode(saved) as Map<String, dynamic>);
    } on Object {
      return null;
    }
  }

  static Future<void> save(String rootId, MediaItem item) async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key(rootId), jsonEncode(item.toJson()));
  }
}
