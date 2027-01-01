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
import 'series_seasons.dart';
import 'source_title.dart';
import 'source_title_providers.dart';

/// The seasons as the addon lists them, for the page of an anime. The search
/// is kept, so that the episodes open at once afterwards.
final animeSeasonsProvider = FutureProvider.autoDispose
    .family<SeriesResult?, AnimePage>((Ref ref, AnimePage page) async {
      final SeriesResult? work = await findAnimeWork(ref.container, page.item);
      return work != null && work.isMain ? work : null;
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
    final SeriesResult? work = ref
        .watch(animeSeasonsProvider(AnimePage(item)))
        .value;
    return _SeasonBar(<Widget>[
      for (final season in work?.seasons ?? const [])
        ActionChip(
          label: _label(seasonNameOf(season)),
          tooltip: seasonNameOf(season),
          onPressed: () {
            rememberSourceSeason(item.id, seasonOf(season));
            context.push(AppRoutes.watchPath(item.id), extra: item);
          },
        ),
    ]);
  }

  static Widget _label(String text) => ConstrainedBox(
    constraints: const BoxConstraints(maxWidth: 220),
    child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis),
  );
}

class _SeasonBar extends StatelessWidget {
  const _SeasonBar(this.chips);

  final List<Widget> chips;

  @override
  Widget build(BuildContext context) {
    if (chips.length < 2) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.lg),
      child: SizedBox(
        height: 44,
        child: ListView.separated(
          key: const ValueKey<String>('season-selector'),
          scrollDirection: Axis.horizontal,
          itemCount: chips.length,
          separatorBuilder: (_, _) => const SizedBox(width: AppSpacing.sm),
          itemBuilder: (_, int index) => Center(child: chips[index]),
        ),
      ),
    );
  }
}
