import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mirushin/app/localization/app_localizations.dart';
import 'package:mirushin/app/theme/app_theme.dart';
import 'package:mirushin/app/theme/editorial_theme.dart';
import 'package:mirushin/features/addons/application/legacy_js_addons_provider.dart';
import 'package:mirushin/features/addons/data/legacy_js_addon_store.dart';
import 'package:mirushin/features/addons/data/legacy_js_runtime.dart';
import 'package:mirushin/features/addons/domain/legacy_js_models.dart';
import 'package:mirushin/features/downloads/application/downloads_provider.dart';
import 'package:mirushin/features/downloads/domain/download_models.dart';
import 'package:mirushin/features/library/application/local_library_provider.dart';
import 'package:mirushin/features/media_details/presentation/media_details_page.dart';
import 'package:mirushin/features/source_titles/source_title.dart';
import 'package:mirushin/features/source_titles/source_title_providers.dart';
import 'package:mirushin/features/watch/presentation/watch_page.dart';
import 'package:mirushin/shared/models/library_item.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Addons extends LegacyJsAddonsController {
  @override
  LegacyJsAddonsState build() => LegacyJsAddonsState(
    loading: false,
    installed: [
      LegacyJsInstalledAddon(
        id: 'vf',
        manifestUrl: '',
        manifest: LegacyJsAddonManifest.fromJson({
          'sourceName': 'VF',
          'classification': 'teen',
        }),
        manifestPath: '',
        scriptPath: '',
        enabled: true,
        order: 0,
        installedAt: DateTime.utc(2026),
        updatedAt: DateTime.utc(2026),
        lastCheckedAt: null,
        lastError: null,
      ),
    ],
  );

  @override
  Future<void> ensureLoaded() async {}
}

class _Runtime extends LegacyJsRuntime {
  _Runtime() : super(store: LegacyJsAddonStore());

  @override
  Future<List<LegacyJsSearchResult>> searchResults({
    required LegacyJsInstalledAddon addon,
    required String keyword,
    required String languageCode,
    required List<LegacyJsTitleVariant> titleVariants,
    bool Function()? shouldCancel,
  }) async => [
    for (final season in [1, 2])
      LegacyJsSearchResult(
        addonId: 'vf',
        addonName: 'VF',
        title: 'Titre Rare — Saison $season',
        image: '',
        href: 'https://x.example/s$season',
        languageCode: 'fr',
        query: keyword,
        score: 0.82,
        raw: const {
          'series': {'title': 'Titre Rare', 'href': 'https://x.example/all'},
        },
      ),
  ];

  @override
  Future<LegacyJsSourceDetails> extractDetails({
    required LegacyJsInstalledAddon addon,
    required LegacyJsSearchResult result,
  }) async => const LegacyJsSourceDetails(
    title: 'Titre Rare',
    description: 'Un synopsis complet.',
    aliases: [],
    airdate: '',
    image: '',
    raw: {
      'seasons': [
        {'number': 1, 'name': 'Saison 1'},
        {'number': 101, 'name': 'Film'},
        {'number': 2, 'name': 'Saison 2'},
      ],
    },
  );

  @override
  Future<List<LegacyJsEpisode>> extractEpisodes({
    required LegacyJsInstalledAddon addon,
    required LegacyJsSearchResult result,
    bool Function()? shouldCancel,
  }) async {
    expect(result.href, 'https://x.example/all');
    return [
      for (final (season, name, count) in [
        (1, 'Saison 1', 2),
        (2, 'Saison 2', 3),
        (101, 'Film', 1),
      ])
        for (var n = 1; n <= count; n++)
          LegacyJsEpisode(
            number: n.toDouble(),
            href: 'https://x.example/$season/$n',
            title: 'Partie $season-$n',
            image: '',
            description: '',
            duration: '',
            raw: {'season': season, 'seasonName': name},
          ),
    ];
  }
}

class _Library extends LocalLibraryController {
  @override
  List<LibraryItem> build() => [];
}

class _Downloads extends DownloadController {
  @override
  List<DownloadedEpisode> build() => [];
}

Widget _app(Widget page) => ProviderScope(
  overrides: [
    legacyJsAddonsProvider.overrideWith(_Addons.new),
    legacyJsRuntimeProvider.overrideWith((ref) => _Runtime()),
    localLibraryProvider.overrideWith(_Library.new),
    downloadsProvider.overrideWith(_Downloads.new),
  ],
  child: MaterialApp(
    theme: EditorialTheme.fromLegacy(AppTheme.dark()),
    locale: const Locale('en'),
    localizationsDelegates: const [AppLocalizations.delegate],
    home: Scaffold(body: page),
  ),
);

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 60; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => AppLocalizations.load(const Locale('en')));
  setUp(() {
    SharedPreferences.setMockInitialValues({
      'catalog.mode': 'anilist',
      'legacyAddons.enabled.v1': true,
      'legacyAddons.acknowledgedIds.v1': <String>['vf'],
    });
  });
  final id = sourceTitleId('Titre Rare', reading: false);

  testWidgets('a title absent from AniList has a full page', (tester) async {
    tester.view.physicalSize = const Size(390, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app(MediaDetailsPage(id: id)));
    await _settle(tester);
    expect(tester.takeException(), isNull);
    expect(find.text('Titre Rare'), findsWidgets);
    expect(find.textContaining('Un synopsis complet.'), findsWidgets);
    expect(find.text('Saison 2'), findsOneWidget);
    expect(find.text('Watch'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('watching it opens the seasons, then the episodes', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1000, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app(WatchPage(id: id)));
    await _settle(tester);
    expect(tester.takeException(), isNull);
    expect(find.text('Saison 1 · 2'), findsOneWidget);
    expect(find.text('Film · 1'), findsOneWidget);
    await tester.tap(find.text('Saison 2 · 3'));
    await _settle(tester);
    expect(find.textContaining('Partie 2-3'), findsWidgets);
    expect(find.textContaining('Partie 1-1'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('a season tapped on the title page opens its episodes', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1000, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    rememberSourceSeason(id, 2);
    await tester.pumpWidget(_app(WatchPage(id: id)));
    await _settle(tester);
    expect(find.textContaining('Partie 2-1'), findsWidgets);
    expect(find.textContaining('Partie 1-1'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  });
}
