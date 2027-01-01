import 'dart:math' as math;

import '../../shared/models/media_item.dart';
import '../addons/domain/legacy_js_models.dart';
import '../addons/domain/legacy_js_parsers.dart';
import '../media_details/domain/watch_order.dart';
import 'source_title.dart';

/// Number given by the addon to films, specials and other extras.
const int firstExtraSeason = 101;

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

  /// Real seasons first, then extras, in the order of the addon.
  final List<LegacyJsSearchResult> seasons;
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

/// The one season whose name or alias is a title of [item], if it is certain.
LegacyJsSearchResult? seasonMatching(MediaItem item, SeriesResult series) {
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

/// Where a season chosen on the page of a title has to be played, so that
/// progress never lands on another season of the trackers.
sealed class SeasonTarget {
  const SeasonTarget();
}

/// The season belongs to this page.
class StayHere extends SeasonTarget {
  const StayHere();
}

/// AniList keeps this season under its own entry.
class OtherEntry extends SeasonTarget {
  const OtherEntry(this.item);
  final MediaItem item;
}

/// No entry is certain: keep the progress on this device.
class LocalTitle extends SeasonTarget {
  const LocalTitle();
}

/// [absolute] tells whether the episodes of [picked] continue the numbering of
/// the whole show, as the sagas of One Piece do.
SeasonTarget seasonTarget({
  required MediaItem item,
  required SeriesResult series,
  required LegacyJsSearchResult picked,
  required WatchOrder? order,
  required bool absolute,
}) {
  final List<MediaItem> mainline = <MediaItem>[
    for (final WatchOrderEntry entry in order?.entries ?? const [])
      if (entry.isMainline &&
          const <String>{
            'TV',
            'TV_SHORT',
            'ONA',
          }.contains(entry.media.format.toUpperCase().replaceAll(' ', '_')))
        entry.media.item,
  ];
  final int season = seasonOf(picked);
  final bool extra = season >= firstExtraSeason;
  final String format = (item.externalIds['anilist_format'] ?? '')
      .toUpperCase();
  final bool pageIsExtra =
      item.type == MediaType.movie ||
      const <String>{'MOVIE', 'OVA', 'SPECIAL'}.contains(format);
  if (extra) {
    return pageIsExtra ? const StayHere() : const LocalTitle();
  }

  final int realSeasons = series.seasons
      .where((s) => seasonOf(s) < firstExtraSeason)
      .length;
  final bool aligned = mainline.length == realSeasons;
  final int position = mainline.indexWhere((entry) => entry.id == item.id);
  final LegacyJsSearchResult? own = seasonMatching(item, series);
  final int? ownSeason = own != null
      ? seasonOf(own)
      : pageIsExtra
      ? null
      : aligned && position >= 0
      ? position + 1
      : mainline.length <= 1 || position == 0
      ? 1
      : null;
  if (season == ownSeason) return const StayHere();

  final List<MediaItem> named = mainline
      .where(
        (entry) =>
            entry.id != item.id &&
            identical(seasonMatching(entry, series), picked),
      )
      .toList(growable: false);
  if (named.length == 1) return OtherEntry(named.single);
  if (named.isEmpty && aligned && season <= mainline.length) {
    final MediaItem entry = mainline[season - 1];
    if (entry.id != item.id) return OtherEntry(entry);
  }
  return absolute && !pageIsExtra && mainline.length <= 1
      ? const StayHere()
      : const LocalTitle();
}

typedef SeasonPick = ({SeriesResult series, LegacyJsSearchResult season});

/// A season chosen on another page, consumed once by the watch page it opens.
final Map<String, SeasonPick> _pendingPicks = <String, SeasonPick>{};

void rememberSeasonPick(String mediaId, SeasonPick pick) =>
    _pendingPicks[mediaId] = pick;

SeasonPick? takeSeasonPick(String mediaId) => _pendingPicks.remove(mediaId);
