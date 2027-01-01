import 'dart:convert';

import '../../shared/models/media_item.dart';
import '../addons/domain/legacy_js_models.dart';
import '../addons/domain/legacy_js_parsers.dart';

/// Titles known only to an installed addon, absent from AniList and TMDB.
///
/// The ID holds the kind and the title, so a saved entry or a history row can
/// be reopened after the addon changes its address.
const String sourceTitlePrefix = 'source:';
const String sourceTitleRatingKey = 'source_rating';

bool isSourceTitleId(String id) => id.startsWith(sourceTitlePrefix);

String sourceTitleId(String title, {required bool reading}) =>
    '$sourceTitlePrefix${reading ? 'manga' : 'anime'}:'
    '${base64Url.encode(utf8.encode(title)).replaceAll('=', '')}';

({String title, bool reading})? parseSourceTitleId(String id) {
  final List<String> parts = id.split(':');
  if (parts.length != 3 || '${parts.first}:' != sourceTitlePrefix) return null;
  if (parts[1] != 'manga' && parts[1] != 'anime') return null;
  try {
    final String title = utf8.decode(
      base64Url.decode(base64Url.normalize(parts[2])),
    );
    if (title.trim().isEmpty) return null;
    return (title: title, reading: parts[1] == 'manga');
  } on FormatException {
    return null;
  }
}

/// The whole work behind a result for one season, when the addon says so.
/// Its episodes carry their season, which feeds the season picker.
LegacyJsSearchResult wholeSeries(LegacyJsSearchResult result) {
  final Object? series = result.raw['series'];
  if (series is! Map) return result;
  final Object? href = series['href'], title = series['title'];
  if (href is! String || href.isEmpty || title is! String || title.isEmpty) {
    return result;
  }
  final Object? image = series['image'];
  return LegacyJsSearchResult(
    addonId: result.addonId,
    addonName: result.addonName,
    title: title,
    image: image is String && image.isNotEmpty ? image : result.image,
    href: href,
    languageCode: result.languageCode,
    query: result.query,
    score: result.score,
    raw: <String, dynamic>{
      if (series['aliases'] is List) 'aliases': series['aliases'],
      if (result.raw['classification'] != null)
        'classification': result.raw['classification'],
    },
  );
}

List<String> sourceTitleNames(LegacyJsSearchResult result) {
  final Object? aliases = result.raw['aliases'];
  return <String>[
    result.title,
    if (aliases is List) ...aliases.whereType<String>().take(5),
  ];
}

double _bestMatch(Iterable<String> names, Iterable<String> others) {
  double best = 0;
  for (final String name in names) {
    for (final String other in others) {
      final double score = legacyJsTitleSimilarity(name, other);
      if (score > best) best = score;
    }
  }
  return best;
}

/// Keeps the works that answer [query] and that the catalog does not list.
/// A title contained in another scores 0.82, hence the two thresholds.
List<LegacyJsSearchResult> missingFromCatalog({
  required String query,
  required Iterable<LegacyJsSearchResult> results,
  required Iterable<MediaItem> catalog,
}) {
  final Map<String, LegacyJsSearchResult> works =
      <String, LegacyJsSearchResult>{};
  for (final LegacyJsSearchResult result in results.map(wholeSeries)) {
    works.putIfAbsent(result.title.trim().toLowerCase(), () => result);
  }
  final List<String> known = <String>[
    for (final MediaItem item in catalog) ...<String>[
      item.title,
      item.originalTitle,
      ...item.aliases,
    ],
  ].where((String name) => name.trim().isNotEmpty).toList();
  return works.values
      .where((LegacyJsSearchResult work) {
        final List<String> names = sourceTitleNames(work);
        return _bestMatch(names, <String>[query]) >= 0.6 &&
            _bestMatch(names, known) < 0.86;
      })
      .toList(growable: false);
}

MediaItem sourceTitleItem(
  LegacyJsSearchResult work, {
  required bool reading,
  required String rating,
  LegacyJsSourceDetails? details,
}) {
  final Object? seasons = details?.raw['seasons'];
  return MediaItem(
    id: sourceTitleId(work.title, reading: reading),
    title: work.title,
    originalTitle: '',
    overview: details?.description ?? '',
    type: reading ? MediaType.manga : MediaType.anime,
    year: 0,
    posterUrl: work.image,
    backdropUrl: details?.image ?? '',
    rating: 0,
    genres: const <String>[],
    sourceProvider: work.addonName,
    externalIds: <String, String>{sourceTitleRatingKey: rating},
    statusLabel: '',
    aliases: sourceTitleNames(work).skip(1).toList(growable: false),
    seasons: <MediaSeason>[
      if (seasons is List)
        for (final Map<dynamic, dynamic> season in seasons.whereType<Map>())
          if (season['number'] case final int number when number > 0)
            MediaSeason(
              seasonNumber: number,
              name: '${season['name'] ?? ''}'.trim(),
              episodeCount: 0,
              posterUrl: work.image,
              overview: '',
            ),
    ]..sort((a, b) => a.seasonNumber.compareTo(b.seasonNumber)),
  );
}
