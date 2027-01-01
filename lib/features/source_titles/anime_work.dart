import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';

import '../../shared/models/media_item.dart';
import '../addons/application/addon_capabilities.dart';
import '../addons/application/legacy_addon_access.dart';
import '../addons/application/legacy_js_addons_provider.dart';
import '../addons/application/legacy_js_source_providers.dart';
import '../addons/domain/legacy_js_models.dart';
import '../media_details/application/watch_order_provider.dart';
import '../media_details/domain/watch_order.dart';
import 'series_seasons.dart';

/// Keeps [provider] alive during the request.
Future<T> readOnce<T>(
  ProviderContainer container,
  ProviderListenable<Object?> provider,
  Future<T> Function() read,
) async {
  final ProviderSubscription<Object?> kept = container.listen(
    provider,
    (_, _) {},
  );
  try {
    return await read();
  } finally {
    kept.close();
  }
}

Future<WatchOrder?> franchiseOf(
  ProviderContainer container,
  MediaItem item,
) async {
  final int? malId = int.tryParse(item.externalIds['mal'] ?? '');
  if (malId == null || malId <= 0) return null;
  final provider = watchOrderProvider(malId);
  try {
    return await readOnce(
      container,
      provider,
      () => container.read(provider.future).timeout(const Duration(seconds: 4)),
    );
  } on Object {
    return null; // Only certain matches are used then.
  }
}

/// An anime, and its other versions: Kai, OVA, without fillers.
typedef AnimeWork = ({SeriesResult work, List<SeriesResult> versions});

/// The work of the first addon that has this anime, or null.
Future<AnimeWork?> findAnimeWork(
  ProviderContainer container,
  MediaItem item,
) async {
  final Future<WatchOrder?> order = franchiseOf(container, item);
  final LegacyAddonConsent access = await container.read(
    legacyAddonAccessProvider.future,
  );
  await container.read(legacyJsAddonsProvider.notifier).ensureLoaded();
  for (final LegacyJsInstalledAddon addon
      in container.read(legacyJsAddonsProvider).enabledOrdered) {
    if (!access.enabled ||
        !access.allows(addon.id) ||
        !legacyVideoTypes(addon.manifest).contains(MediaType.anime.name)) {
      continue;
    }
    final provider = legacyJsSourceSearchProvider(
      LegacyJsSourceSearchRequest(
        media: item,
        languageCodes: container.read(legacyJsSourceLanguagesProvider),
        addonId: addon.id,
      ),
    );
    try {
      final LegacyJsSourceSearchBundle bundle = await readOnce(
        container,
        provider,
        () => container
            .read(provider.future)
            .timeout(const Duration(seconds: 20)),
      );
      final List<LegacyJsSearchResult> works = groupSeries(bundle.results);
      final SeriesResult? work = workFor(item, works, await order);
      if (work != null) {
        return (
          work: work,
          versions: works
              .whereType<SeriesResult>()
              .where((other) => !other.isMain && !other.isFilm)
              .where((other) => other.parent == work.parent)
              .toList(growable: false),
        );
      }
    } on Object catch (error) {
      debugPrint('[Perso] ${addon.manifest.sourceName}: $error');
    }
  }
  return null;
}
