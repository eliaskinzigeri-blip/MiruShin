import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/app_routes.dart';
import '../../app/theme/app_spacing.dart';
import '../../core/perso_build.dart';
import '../../shared/models/media_item.dart';
import '../media_details/application/watch_order_provider.dart';
import '../media_details/domain/watch_order.dart';
import 'anime_work.dart';
import 'manga_chapter.dart';
import 'manga_handoff.dart';
import 'series_seasons.dart';
import 'source_title.dart';
import 'source_title_providers.dart';

/// The seasons as the addon lists them, for the page of an anime. The search
/// is kept, so that the episodes open at once afterwards.
final animeSeasonsProvider = FutureProvider.autoDispose
    .family<AnimeWork?, AnimePage>((Ref ref, AnimePage page) async {
      final AnimeWork? found = await findAnimeWork(ref.container, page.item);
      return found != null && found.work.isMain ? found : null;
    });

/// Where the scans go on after the last season available.
final animeScanProvider = FutureProvider.autoDispose
    .family<MangaHandoff?, AnimePage>((Ref ref, AnimePage page) async {
      final AnimeWork? found = await ref.watch(
        animeSeasonsProvider(page).future,
      );
      return found == null
          ? null
          : findMangaHandoff(ref.container, page.item, found.work);
    });

@immutable
class AnimePage {
  const AnimePage(this.item);
  final MediaItem item;

  @override
  bool operator ==(Object other) =>
      other is AnimePage && other.item.id == item.id;

  @override
  int get hashCode => item.id.hashCode;
}

class SeasonSelector extends ConsumerWidget {
  const SeasonSelector({required this.item, super.key});

  final MediaItem item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (item.type != MediaType.anime || item.isReading) {
      return const SizedBox.shrink();
    }
    if (isSourceTitleId(item.id)) {
      return _SeasonBar(<Widget>[
        for (final MediaSeason season in item.seasons)
          ActionChip(
            label: _label(season.name),
            tooltip: season.name,
            onPressed: () {
              rememberSourceSeason(item.id, season.seasonNumber);
              context.push(AppRoutes.watchPath(item.id), extra: item);
            },
          ),
      ]);
    }
    if (!PersoBuild.groupSeasons || isExtraEntry(item)) {
      return const SizedBox.shrink();
    }
    // The watch order section of this page loads the same data.
    final int? malId = int.tryParse(item.externalIds['mal'] ?? '');
    if (malId == null || malId <= 0) return const SizedBox.shrink();
    final WatchOrder? order = ref.watch(watchOrderProvider(malId)).value;
    if (order == null) return const SizedBox.shrink();
    final MediaItem root = animeEntries(item, order).first;
    if (root.id != item.id) {
      // One page per anime: a later season opens the page of the first one.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!context.mounted || ModalRoute.of(context)?.isCurrent != true) {
          return;
        }
        context.pushReplacement(
          AppRoutes.mediaDetailsPath(root.id),
          extra: root,
        );
      });
      return const SizedBox.shrink();
    }
    final AnimeWork? found = ref
        .watch(animeSeasonsProvider(AnimePage(item)))
        .value;
    final MangaHandoff? scan = ref
        .watch(animeScanProvider(AnimePage(item)))
        .value;
    final Widget seasons = _SeasonBar(<Widget>[
      for (final season in found?.work.seasons ?? const [])
        ActionChip(
          label: _label(seasonNameOf(season)),
          tooltip: seasonNameOf(season),
          onPressed: () {
            rememberSourceSeason(item.id, seasonOf(season));
            context.push(AppRoutes.watchPath(item.id), extra: item);
          },
        ),
    ]);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        seasons,
        // Kai and other versions have their own page.
        _SeasonBar(
          <Widget>[
            for (final SeriesResult version in found?.versions ?? const [])
              ActionChip(
                avatar: const Icon(Icons.video_library_outlined, size: 18),
                label: _label(version.ownName),
                tooltip: version.title,
                onPressed: () => context.push(
                  AppRoutes.mediaDetailsPath(
                    sourceTitleId(version.title, reading: false),
                  ),
                ),
              ),
          ],
          name: 'version-selector',
          least: 1,
        ),
        if (scan != null)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.sm),
            child: ActionChip(
              key: const ValueKey<String>('scan-button'),
              avatar: const Icon(Icons.menu_book_rounded, size: 18),
              label: _label(
                'Suite en scan · ch. ${chapterLabel(scan.chapter)}',
              ),
              onPressed: () async {
                await showMangaHandoff(context, scan);
                // The chapter may have been corrected.
                if (context.mounted) ref.invalidate(animeScanProvider);
              },
            ),
          ),
      ],
    );
  }

  static Widget _label(String text) => ConstrainedBox(
    constraints: const BoxConstraints(maxWidth: 220),
    child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis),
  );
}

class _SeasonBar extends StatelessWidget {
  const _SeasonBar(this.chips, {this.name = 'season-selector', this.least = 2});

  final List<Widget> chips;
  final String name;
  final int least;

  @override
  Widget build(BuildContext context) {
    if (chips.length < least) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.lg),
      child: SizedBox(
        height: 44,
        child: ListView.separated(
          key: ValueKey<String>(name),
          scrollDirection: Axis.horizontal,
          itemCount: chips.length,
          separatorBuilder: (_, _) => const SizedBox(width: AppSpacing.sm),
          itemBuilder: (_, int index) => Center(child: chips[index]),
        ),
      ),
    );
  }
}
