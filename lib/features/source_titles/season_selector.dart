import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/app_routes.dart';
import '../../app/localization/app_localizations.dart';
import '../../app/theme/app_spacing.dart';
import '../../core/perso_build.dart';
import '../../shared/models/media_item.dart';
import '../media_details/application/watch_order_provider.dart';
import '../media_details/domain/watch_order.dart';
import 'series_seasons.dart';
import 'source_title.dart';
import 'source_title_providers.dart';

typedef SeasonChoice = ({String label, String tooltip, MediaItem item});

/// The seasons of one anime, in order of release. Films and specials have
/// their own page, linked from the watch order.
List<SeasonChoice> animeSeasons(
  MediaItem item,
  WatchOrder order,
  String seasonWord,
) => <SeasonChoice>[
  for (final (int index, MediaItem entry) in animeEntries(item, order).indexed)
    (label: '$seasonWord ${index + 1}', tooltip: entry.title, item: entry),
];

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
    final List<SeasonChoice> seasons = animeSeasons(
      item,
      order,
      context.t('Season'),
    );
    final MediaItem root = seasons.first.item;
    if (PersoBuild.groupSeasons && root.id != item.id) {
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
    return _SeasonBar(<Widget>[
      for (final SeasonChoice choice in seasons)
        ActionChip(
          label: _label(choice.label),
          tooltip: choice.tooltip,
          onPressed: () {
            openExactSeason(choice.item.id);
            context.push(
              AppRoutes.watchPath(choice.item.id),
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
