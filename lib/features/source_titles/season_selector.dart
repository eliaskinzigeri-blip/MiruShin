import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/app_routes.dart';
import '../../app/localization/app_localizations.dart';
import '../../app/theme/app_spacing.dart';
import '../../shared/models/media_item.dart';
import '../media_details/application/watch_order_provider.dart';
import '../media_details/domain/watch_order.dart';
import 'source_title.dart';
import 'source_title_providers.dart';

typedef SeasonChoice = ({String label, String tooltip, MediaItem item});

/// Seasons first, in order of release, then films and the rest.
/// AniList keeps one entry per season, so each choice opens its own page and
/// progress stays where the trackers expect it.
List<SeasonChoice> franchiseSeasons(WatchOrder order, String seasonWord) {
  const Set<String> serial = <String>{'TV', 'TV_SHORT', 'ONA'};
  int number = 0;
  final List<SeasonChoice> seasons = <SeasonChoice>[];
  final List<SeasonChoice> others = <SeasonChoice>[];
  for (final WatchOrderEntry entry in order.entries) {
    final MediaItem item = entry.media.item;
    final String format = entry.media.format.toUpperCase().replaceAll(' ', '_');
    if (entry.isMainline && serial.contains(format)) {
      number += 1;
      seasons.add((
        label: '$seasonWord $number',
        tooltip: item.title,
        item: item,
      ));
    } else if (format != 'MUSIC') {
      others.add((label: item.title, tooltip: item.title, item: item));
    }
  }
  return <SeasonChoice>[...seasons, ...others];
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
    // The watch order section of this page loads the same data.
    final int? malId = int.tryParse(item.externalIds['mal'] ?? '');
    if (malId == null || malId <= 0) return const SizedBox.shrink();
    final WatchOrder? order = ref.watch(watchOrderProvider(malId)).value;
    if (order == null) return const SizedBox.shrink();
    return _SeasonBar(<Widget>[
      for (final SeasonChoice choice in franchiseSeasons(
        order,
        context.t('Season'),
      ))
        ChoiceChip(
          label: _label(choice.label),
          tooltip: choice.tooltip,
          selected: choice.item.id == item.id,
          onSelected: (_) {
            if (choice.item.id == item.id) return;
            context.pushReplacement(
              AppRoutes.mediaDetailsPath(choice.item.id),
              extra: choice.item,
            );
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
