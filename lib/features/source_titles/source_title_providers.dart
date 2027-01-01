import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/models/media_item.dart';
import '../addons/application/addon_capabilities.dart';
import '../addons/application/legacy_addon_access.dart';
import '../addons/application/legacy_js_addons_provider.dart';
import '../addons/domain/legacy_js_models.dart';
import '../library/application/local_library_provider.dart';
import '../metadata/application/metadata_content_policy.dart';
import 'source_title.dart';

typedef SourceTitleQuery = ({String query, bool reading});

/// An addon that hangs must not hold the page.
const Duration _addonBudget = Duration(seconds: 12);

/// Whole works found by every approved addon. Errors of one addon are ignored.
final sourceTitleSearchProvider = FutureProvider.autoDispose
    .family<List<LegacyJsSearchResult>, SourceTitleQuery>((
      Ref ref,
      SourceTitleQuery request,
    ) async {
      final LegacyAddonConsent consent = await ref.watch(
        legacyAddonAccessProvider.future,
      );
      if (!consent.enabled) return const <LegacyJsSearchResult>[];
      await ref.read(legacyJsAddonsProvider.notifier).ensureLoaded();
      if (!ref.mounted) return const <LegacyJsSearchResult>[];
      final runtime = ref.read(legacyJsRuntimeProvider);
      final List<LegacyJsSearchResult> found = <LegacyJsSearchResult>[];
      for (final LegacyJsInstalledAddon addon
          in ref.read(legacyJsAddonsProvider).enabledOrdered) {
        final bool compatible = request.reading
            ? legacyReadingTypes(addon.manifest).isNotEmpty
            : legacyVideoTypes(addon.manifest).contains(MediaType.anime.name);
        if (!compatible || !consent.allows(addon.id)) continue;
        try {
          final List<LegacyJsSearchResult> results = await runtime
              .searchResults(
                addon: addon,
                keyword: request.query,
                languageCode: addon.manifest.language,
                titleVariants: <LegacyJsTitleVariant>[
                  LegacyJsTitleVariant(
                    languageCode: addon.manifest.language,
                    title: request.query,
                  ),
                ],
                shouldCancel: () => !ref.mounted,
              )
              .timeout(_addonBudget);
          found.addAll(results);
        } on Object catch (error) {
          debugPrint('[SourceTitles] ${addon.manifest.sourceName}: $error');
        }
        if (!ref.mounted) return const <LegacyJsSearchResult>[];
      }
      return found;
    });

/// The rating the addon declares for this work, or for everything it serves.
/// Without one the content policy keeps the title hidden.
String sourceTitleRating(LegacyJsSearchResult work, LegacyJsAddonManifest? m) =>
    '${work.raw['classification'] ?? m?.raw['classification'] ?? ''}'
        .trim()
        .toLowerCase();

/// Titles to show after the catalog results of a search.
Future<List<MediaItem>> findSourceTitles(
  WidgetRef ref, {
  required String query,
  required bool reading,
  required List<MediaItem> catalog,
}) async {
  final List<LegacyJsSearchResult> results = await ref.read(
    sourceTitleSearchProvider((query: query, reading: reading)).future,
  );
  if (!ref.context.mounted) return const <MediaItem>[];
  final LegacyJsAddonsState addons = ref.read(legacyJsAddonsProvider);
  final policy = ref.read(metadataContentPolicyProvider);
  return <MediaItem>[
    for (final LegacyJsSearchResult work in missingFromCatalog(
      query: query,
      results: results,
      catalog: catalog,
    ))
      sourceTitleItem(
        work,
        reading: reading,
        rating: sourceTitleRating(work, addons.byId(work.addonId)?.manifest),
      ),
  ].where(policy.allowsMedia).toList(growable: false);
}

/// The addon entry behind a saved source title.
final sourceTitleWorkProvider = FutureProvider.autoDispose
    .family<LegacyJsSearchResult?, String>((Ref ref, String id) async {
      final parsed = parseSourceTitleId(id);
      if (parsed == null) return null;
      final List<LegacyJsSearchResult> results = await ref.watch(
        sourceTitleSearchProvider((
          query: parsed.title,
          reading: parsed.reading,
        )).future,
      );
      final String wanted = parsed.title.trim().toLowerCase();
      return results
          .map(wholeSeries)
          .where((work) => work.title.trim().toLowerCase() == wanted)
          .firstOrNull;
    });

final sourceTitleDetailsProvider = FutureProvider.autoDispose
    .family<MediaItem?, String>((Ref ref, String id) async {
      final parsed = parseSourceTitleId(id);
      if (parsed == null) return null;
      final MediaItem? saved = ref
          .read(localLibraryProvider)
          .map((entry) => entry.mediaItem)
          .where((MediaItem item) => item.id == id)
          .firstOrNull;
      final LegacyJsSearchResult? work = await ref.watch(
        sourceTitleWorkProvider(id).future,
      );
      if (work == null || !ref.mounted) return saved;
      final LegacyJsInstalledAddon? addon = ref
          .read(legacyJsAddonsProvider)
          .byId(work.addonId);
      LegacyJsSourceDetails? details;
      if (addon != null) {
        try {
          details = await ref
              .read(legacyJsRuntimeProvider)
              .extractDetails(addon: addon, result: work)
              .timeout(_addonBudget);
        } on Object catch (error) {
          debugPrint('[SourceTitles] details: $error');
        }
      }
      return sourceTitleItem(
        work,
        reading: parsed.reading,
        rating: sourceTitleRating(work, addon?.manifest),
        details: details,
      );
    });

/// The season tapped on a title page, consumed once by the watch page.
final Map<String, int> _pickedSeasons = <String, int>{};

void rememberSourceSeason(String mediaId, int season) =>
    _pickedSeasons[mediaId] = season;

int? takeSourceSeason(String mediaId) => _pickedSeasons.remove(mediaId);
