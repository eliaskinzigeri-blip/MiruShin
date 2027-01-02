import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme/app_spacing.dart';
import '../../core/widgets/adaptive_page.dart';
import '../../core/widgets/page_heading.dart';
import '../library/application/local_library_provider.dart';
import '../watch/domain/normalized_models.dart';
import 'iptv_models.dart';
import 'iptv_page.dart';
import 'iptv_playback.dart';
import 'iptv_providers.dart';

/// A film, or a series with its seasons.
class IptvTitlePage extends ConsumerStatefulWidget {
  const IptvTitlePage({required this.item, super.key});
  final IptvItem item;

  @override
  ConsumerState<IptvTitlePage> createState() => _IptvTitlePageState();
}

class _IptvTitlePageState extends ConsumerState<IptvTitlePage> {
  int? _season;
  String? _last;

  /// Changes after each video, to read the positions again.
  int _watched = 0;

  @override
  void initState() {
    super.initState();
    _readLast();
  }

  Future<void> _readLast() async {
    final String? last = await lastIptvEpisode(widget.item);
    if (mounted) setState(() => _last = last);
  }

  Future<void> _play(IptvDetails details, [IptvEpisode? episode]) async {
    await playIptv(context, widget.item, details: details, episode: episode);
    if (!mounted) return;
    setState(() => _watched++);
    await _readLast();
  }

  Future<EpisodeProgress?> _progress(int season, int number) => ref
      .read(localLibraryProvider.notifier)
      .loadEpisodeProgress(widget.item.mediaId, season, number.toDouble());

  @override
  Widget build(BuildContext context) {
    final IptvItem item = widget.item;
    final bool series = item.kind == IptvKind.series;
    final AsyncValue<IptvDetails> loaded = ref.watch(
      iptvDetailsProvider(item.mediaId),
    );
    final IptvDetails details = loaded.value ?? const IptvDetails();
    final IptvEpisode? last = details.episodes
        .where((e) => e.id == _last)
        .firstOrNull;
    final List<int> seasons = details.seasons;
    final int? season = seasons.contains(_season)
        ? _season
        : last?.season ??
              seasons.where((s) => s > 0).firstOrNull ??
              seasons.firstOrNull;
    final List<IptvEpisode> episodes = details.episodes
        .where((e) => e.season == season)
        .toList();
    final String plot = details.plot.isEmpty ? item.plot : details.plot;
    final TextTheme text = Theme.of(context).textTheme;
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: AdaptivePage(
          maxWidth: 900,
          child: CustomScrollView(
            slivers: <Widget>[
              SliverToBoxAdapter(
                child: PageHeading(
                  item.title,
                  compact: true,
                  showBackIfPushed: true,
                ),
              ),
              const SliverToBoxAdapter(child: SizedBox(height: AppSpacing.md)),
              SliverToBoxAdapter(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    SizedBox(
                      width: 118,
                      height: 174,
                      child: IptvPoster(url: item.poster),
                    ),
                    const SizedBox(width: AppSpacing.lg),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          Text(
                            <String>[
                              if (item.year > 0) '${item.year}',
                              if (details.duration.isNotEmpty) details.duration,
                              if (item.rating > 0)
                                '★ ${item.rating.toStringAsFixed(1)}',
                            ].join('  ·  '),
                            style: text.bodyMedium,
                          ),
                          if (details.genre.isNotEmpty)
                            Text(details.genre, style: text.bodySmall),
                          const SizedBox(height: AppSpacing.md),
                          if (!series)
                            FilledButton.icon(
                              key: const Key('iptv-play'),
                              onPressed: () => _play(details),
                              icon: const Icon(Icons.play_arrow_rounded),
                              label: const Text('Regarder'),
                            )
                          else if (details.episodes.isNotEmpty)
                            FilledButton.icon(
                              key: const Key('iptv-play'),
                              onPressed: () =>
                                  _play(details, last ?? episodes.firstOrNull),
                              icon: const Icon(Icons.play_arrow_rounded),
                              label: Text(
                                last == null
                                    ? 'Commencer'
                                    : 'Reprendre S${last.season} '
                                          'É${last.number}',
                              ),
                            ),
                          if (!series)
                            FutureBuilder<EpisodeProgress?>(
                              key: ValueKey<int>(_watched),
                              future: _progress(1, 1),
                              builder: (_, found) => _Position(found.data),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              if (plot.isNotEmpty)
                SliverPadding(
                  padding: const EdgeInsets.only(top: AppSpacing.lg),
                  sliver: SliverToBoxAdapter(child: Text(plot)),
                ),
              if (details.cast.isNotEmpty)
                SliverPadding(
                  padding: const EdgeInsets.only(top: AppSpacing.md),
                  sliver: SliverToBoxAdapter(
                    child: Text('Avec ${details.cast}', style: text.bodySmall),
                  ),
                ),
              const SliverToBoxAdapter(child: SizedBox(height: AppSpacing.lg)),
              if (loaded.isLoading)
                const SliverToBoxAdapter(
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (loaded.hasError && series)
                SliverToBoxAdapter(
                  child: Column(
                    children: <Widget>[
                      Text(iptvError(loaded.error!)),
                      TextButton(
                        onPressed: () =>
                            ref.invalidate(iptvDetailsProvider(item.mediaId)),
                        child: const Text('Réessayer'),
                      ),
                    ],
                  ),
                )
              else if (series && details.episodes.isEmpty)
                const SliverToBoxAdapter(
                  child: Center(child: Text('Aucun épisode disponible.')),
                ),
              if (seasons.length > 1)
                SliverToBoxAdapter(
                  child: Wrap(
                    spacing: AppSpacing.sm,
                    children: <Widget>[
                      for (final int s in seasons)
                        ChoiceChip(
                          label: Text(s == 0 ? 'Spéciaux' : 'Saison $s'),
                          selected: s == season,
                          onSelected: (_) => setState(() => _season = s),
                        ),
                    ],
                  ),
                ),
              SliverList.builder(
                itemCount: episodes.length,
                itemBuilder: (_, int index) {
                  final IptvEpisode episode = episodes[index];
                  return ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: SizedBox(
                      width: 96,
                      height: 54,
                      child: IptvPoster(url: episode.image),
                    ),
                    title: Text(
                      '${episode.number}. ${episode.title}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: FutureBuilder<EpisodeProgress?>(
                      key: ValueKey<String>('${episode.id}:$_watched'),
                      future: _progress(episode.season, episode.number),
                      builder: (_, found) => _Position(found.data),
                    ),
                    onTap: () => _play(details, episode),
                  );
                },
              ),
              const SliverToBoxAdapter(child: SizedBox(height: AppSpacing.xxl)),
            ],
          ),
        ),
      ),
    );
  }
}

class _Position extends StatelessWidget {
  const _Position(this.progress);
  final EpisodeProgress? progress;

  @override
  Widget build(BuildContext context) {
    final EpisodeProgress? p = progress;
    if (p == null) return const SizedBox.shrink();
    if (p.completed) return const Text('Vu');
    return p.fraction <= 0
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.only(top: 8),
            child: LinearProgressIndicator(value: p.fraction),
          );
  }
}
