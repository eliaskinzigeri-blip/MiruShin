import 'package:flutter/material.dart';

import '../../app/localization/app_localizations.dart';
import '../../app/theme/app_spacing.dart';
import '../addons/domain/legacy_js_models.dart';
import 'series_seasons.dart';

/// The seasons of one work: real seasons first, then films and extras.
Future<LegacyJsSearchResult?> showSeasonSheet(
  BuildContext context, {
  required SeriesResult series,
  String? current,
}) => showModalBottomSheet<LegacyJsSearchResult>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  useSafeArea: true,
  builder: (BuildContext context) => ConstrainedBox(
    constraints: BoxConstraints(
      maxHeight: MediaQuery.sizeOf(context).height * 0.8,
    ),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.xl,
            0,
            AppSpacing.xl,
            AppSpacing.sm,
          ),
          child: Text(
            '${series.title} · ${context.t('Choose Season')}',
            style: Theme.of(context).textTheme.titleMedium,
          ),
        ),
        Flexible(
          child: ListView.builder(
            shrinkWrap: true,
            itemCount: series.seasons.length,
            itemBuilder: (BuildContext context, int index) {
              final LegacyJsSearchResult season = series.seasons[index];
              final bool selected = season.href == current;
              return ListTile(
                title: Text(seasonNameOf(season)),
                selected: selected,
                trailing: Icon(
                  selected ? Icons.check_rounded : Icons.chevron_right_rounded,
                ),
                onTap: () => Navigator.of(context).pop(season),
              );
            },
          ),
        ),
      ],
    ),
  ),
);
