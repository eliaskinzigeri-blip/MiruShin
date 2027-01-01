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
  r'\b(season|saison|part|cour|arc)\b|\b(2nd|3rd|[4-9]th|1\dth)\b|'
  r'\b(ii|iii|iv|v|vi)$|(^|\s)[2-9]$|-hen\b',
  caseSensitive: false,
);

/// Whether AniList names this entry as a later season of the same anime.
/// Naruto Shippuden follows Naruto but is another work.
bool isLaterSeason(MediaItem item) => <String>[
  item.title,
  item.originalTitle,
].any((String name) => _sequelMarker.hasMatch(name.trim()));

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

/// The AniList entries that make one anime with [item], oldest first.
/// Only [item] when the franchise is unknown or [item] is a film or a special.
List<MediaItem> animeEntries(MediaItem item, WatchOrder? order) {
  final List<MediaItem> serial = _serial(order);
  final int index = serial.indexWhere((entry) => entry.id == item.id);
  if (index < 0) return <MediaItem>[item];
  int start = index;
  while (start > 0 && isLaterSeason(serial[start])) {
    start--;
  }
  int end = index + 1;
  while (end < serial.length && isLaterSeason(serial[end])) {
    end++;
  }
  return serial.sublist(start, end);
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
/// [absolute] holds the seasons numbered after the whole show (One Piece).
Map<String, MediaItem> seasonEntries({
  required MediaItem item,
  required SeriesResult series,
  required WatchOrder? order,
  Set<String> absolute = const <String>{},
}) {
  if (!series.isMain || isExtraEntry(item)) {
    return <String, MediaItem>{
      if (series.seasons.length == 1) series.seasons.single.href: item,
    };
  }
  final List<MediaItem> serial = _serial(order);
  final List<MediaItem> own = animeEntries(item, order);
  final List<MediaItem> aligned = own.length == series.seasons.length
      ? own
      : serial.length == series.seasons.length
      ? serial
      : const <MediaItem>[];
  final Map<String, MediaItem> entries = <String, MediaItem>{};
  for (final MediaItem entry in <MediaItem>{...own, ...serial}) {
    final LegacyJsSearchResult? season = _named(entry, series);
    if (season != null) entries.putIfAbsent(season.href, () => entry);
  }
  for (final (int index, MediaItem entry) in aligned.indexed) {
    final String href = series.seasons[index].href;
    if (entries.values.any((known) => known.id == entry.id)) continue;
    entries.putIfAbsent(href, () => entry);
  }
  final LegacyJsSearchResult first = series.seasons.first;
  if (order != null && own.first.id == serial.firstOrNull?.id) {
    entries.putIfAbsent(first.href, () => own.first);
  }
  final MediaItem? whole = own.length == 1 ? entries[first.href] : null;
  if (whole != null) {
    for (final String href in absolute) {
      entries.putIfAbsent(href, () => whole);
    }
  }
  return entries;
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
  final List<String> names = _namesOf(item).map(_plain).toList();
  const Set<String> common = <String>{
    'film', 'films', 'movie', 'the', 'le', 'la', 'les', 'un', 'une', //
    'of', 'de', 'du', 'des', 'et', 'and', 'l', 'd', 's', 'a',
  };
  int best = 0;
  SeriesResult? found;
  bool tied = false;
  for (final SeriesResult film in films) {
    // "RED" must be a word of "One Piece Film: Red".
    final Set<String> series = _plain(film.parent).split(' ').toSet();
    final Set<String> words = _plain(film.ownName)
        .split(' ')
        .where((w) => !common.contains(w) && !series.contains(w))
        .toSet();
    if (words.isEmpty ||
        !names.any((name) => name.split(' ').toSet().containsAll(words))) {
      continue;
    }
    if (words.length == best) tied = true;
    if (words.length > best) {
      best = words.length;
      found = film;
      tied = false;
    }
  }
  if (found != null && !tied) return found;
  if (films.isEmpty) {
    return works.length == 1 && works.single.seasons.length == 1
        ? works.single
        : null;
  }
  // One film on each side: the titles may only differ by their language.
  final int movies = <String>{
    for (final WatchOrderEntry entry in order?.entries ?? const [])
      if (entry.media.format.toUpperCase() == 'MOVIE') entry.media.item.id,
  }.length;
  final List<SeriesResult> real = films.where((f) => f.isFilm).toList();
  final bool movie =
      item.type == MediaType.movie ||
      item.externalIds['anilist_format']?.toUpperCase() == 'MOVIE';
  return movie && movies <= 1 && real.length == 1 ? real.single : null;
}

/// The season that follows, ready to play.
typedef SeasonStep = ({
  LegacyJsSearchResult source,
  MediaItem item,
  int seasonNumber,
  List<LegacyJsEpisode> episodes,
});

/// Pages opened from a season button: open exactly this entry, not the season
/// watched last.
final Set<String> _exactSeasons = <String>{};

void openExactSeason(String mediaId) => _exactSeasons.add(mediaId);
bool takeExactSeason(String mediaId) => _exactSeasons.remove(mediaId);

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
