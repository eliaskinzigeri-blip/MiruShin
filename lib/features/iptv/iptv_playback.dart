import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../shared/models/media_item.dart';
import '../player/application/player_host.dart';
import '../player/domain/player_models.dart';
import 'iptv_models.dart';
import 'iptv_providers.dart';

/// What the player opens. No tracker id: nothing goes to AniList.
MediaPlaybackItem iptvPlaybackItem(
  IptvAccount account,
  IptvItem item, {
  IptvDetails details = const IptvDetails(),
  IptvEpisode? episode,
}) {
  final bool live = item.kind == IptvKind.live;
  final String url = account.streamUrl(
    item.kind,
    episode?.id ?? item.id,
    episode?.extension ?? item.extension,
  );
  MediaServer server(String id, String link, StreamType type) => MediaServer(
    id: 'iptv:$id',
    name: 'IPTV',
    sourceName: 'IPTV',
    url: link,
    streamType: type,
  );
  return MediaPlaybackItem(
    id: item.mediaId,
    title: item.title,
    subtitle: episode?.title ?? '',
    mediaType: item.kind == IptvKind.series
        ? MediaType.series
        : MediaType.movie,
    posterUrl: item.poster,
    servers: <MediaServer>[
      if (live) ...<MediaServer>[
        server('live', url, StreamType.hls),
        // Some servers only send the raw channel.
        server(
          'live-ts',
          '${url.substring(0, url.length - 'm3u8'.length)}ts',
          StreamType.unknown,
        ),
      ] else
        server(
          'vod',
          url,
          url.endsWith('.mp4') ? StreamType.mp4 : StreamType.unknown,
        ),
    ],
    seasons: <Season>[
      for (final int season in details.seasons)
        Season(
          number: season,
          title: 'Saison $season',
          episodes: <Episode>[
            for (final IptvEpisode e in details.episodes)
              if (e.season == season)
                Episode(
                  id: e.id,
                  number: e.number,
                  title: e.title,
                  thumbnailUrl: e.image,
                ),
          ],
        ),
    ],
    currentEpisodeId: episode?.id,
    seasonNumber: episode?.season ?? 1,
    episodeNumber: (episode?.number ?? 1).toDouble(),
    // A channel has no position to come back to.
    ignoreProgress: live,
  );
}

/// The episode asked for when the player closes, or null.
IptvEpisode? iptvEpisodeAfter(
  List<IptvEpisode> episodes,
  IptvEpisode current,
  Object? wish,
) {
  if (wish is PlayerEpisodeSelectionResult) {
    return episodes.where((e) => e.id == wish.episodeHref).firstOrNull;
  }
  if (wish is! PlayerNextEpisodeResult) return null;
  final int index = episodes.indexWhere((e) => e.id == current.id);
  return index < 0 || index + 1 >= episodes.length ? null : episodes[index + 1];
}

/// Plays [item], then the following episodes. Completes once it is over.
Future<void> playIptv(
  BuildContext context,
  IptvItem item, {
  IptvDetails details = const IptvDetails(),
  IptvEpisode? episode,
}) async {
  // The page can be closed while the small player goes on.
  final ProviderContainer container = ProviderScope.containerOf(
    context,
    listen: false,
  );
  final GoRouter router = GoRouter.of(context);
  final IptvAccount? account = container.read(iptvAccountProvider).value;
  if (account == null) return;
  final PlayerHost host = container.read(playerHostProvider.notifier);
  if (item.kind != IptvKind.live) {
    container.read(iptvRecentProvider.notifier).add(item).ignore();
  }
  IptvEpisode? current = episode;
  PlayerHandoff? handoff;
  bool fullscreen = false;
  while (true) {
    if (current != null) saveLastIptvEpisode(item, current).ignore();
    final Object? wish = await host.open(
      DirectPlayerRouteArgs(
        item: iptvPlaybackItem(
          account,
          item,
          details: details,
          episode: current,
        ),
        startInFullscreen: fullscreen,
        // One connection at a time, and a channel has no end: mpv reads these
        // without the local proxy. AVPlayer keeps the secure films it can read.
        preferredPlaybackRoute:
            item.kind == IptvKind.live || account.server.scheme == 'http'
            ? const PlaybackRouteHint(backend: PlayerBackend.mpv, direct: true)
            : null,
      ),
      router: router,
      tag: (item.mediaId, current?.id),
      handoff: handoff,
    );
    handoff = playerHandoffOf(wish);
    final IptvEpisode? next = current == null
        ? null
        : iptvEpisodeAfter(details.episodes, current, wish);
    if (next == null) {
      host.abandon(handoff);
      return;
    }
    current = next;
    fullscreen = playerStartsFullscreen(wish);
  }
}

const String iptvLastEpisodePrefix = 'perso.iptv.last.';

Future<void> saveLastIptvEpisode(IptvItem item, IptvEpisode episode) async {
  final SharedPreferences prefs = await SharedPreferences.getInstance();
  await prefs.setString('$iptvLastEpisodePrefix${item.id}', episode.id);
}

Future<String?> lastIptvEpisode(IptvItem item) async =>
    (await SharedPreferences.getInstance()).getString(
      '$iptvLastEpisodePrefix${item.id}',
    );
