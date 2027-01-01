import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mirushin/app/localization/app_localizations.dart';
import 'package:mirushin/app/theme/app_theme.dart';
import 'package:mirushin/app/theme/editorial_theme.dart';
import 'package:mirushin/core/perso_build.dart';
import 'package:mirushin/features/addons/application/legacy_js_addons_provider.dart';
import 'package:mirushin/features/addons/data/legacy_js_addon_store.dart';
import 'package:mirushin/features/addons/data/legacy_js_runtime.dart';
import 'package:mirushin/features/addons/domain/legacy_js_models.dart';
import 'package:mirushin/features/downloads/application/downloads_provider.dart';
import 'package:mirushin/features/downloads/domain/download_models.dart';
import 'package:mirushin/features/library/application/local_library_provider.dart';
import 'package:mirushin/features/media_details/application/watch_order_provider.dart';
import 'package:mirushin/features/media_details/domain/watch_order.dart';
import 'package:mirushin/features/metadata/application/metadata_providers.dart';
import 'package:mirushin/features/source_titles/series_seasons.dart';
import 'package:mirushin/features/watch/presentation/watch_page.dart';
import 'package:mirushin/shared/models/library_item.dart';
import 'package:mirushin/shared/models/media_item.dart';
import 'package:shared_preferences/shared_preferences.dart';

LegacyJsSearchResult _season(
  String work,
  int season,
  String name, {
  double score = 0.82,
  List<String> aliases = const [],
}) => LegacyJsSearchResult(
  addonId: 'vf',
  addonName: 'VF',
  title: '$work — $name',
  image: '',
  href: 'https://x.example/$work/$season',
  languageCode: 'en',
  query: work,
  score: score,
  raw: {
    'season': season,
    'seasonName': name,
    'aliases': aliases,
    'series': {'title': work, 'href': 'https://x.example/$work?series=1'},
  },
);

MediaItem _entry(int id, String title, {String format = 'TV'}) => MediaItem(
  id: 'anilist:$id',
  title: title,
  originalTitle: title,
  overview: '',
  type: MediaType.anime,
  year: 2020,
  posterUrl: '',
  backdropUrl: '',
  rating: 8,
  genres: const [],
  sourceProvider: 'AniList',
  externalIds: {
    'anilist': '$id',
    'mal': '$id',
    'anilist_type': 'ANIME',
    'anilist_is_adult': 'false',
    'anilist_format': format,
  },
  statusLabel: 'FINISHED',
);

WatchOrder _order(List<MediaItem> items) => WatchOrder(
  entries: [
    for (final item in items)
      WatchOrderEntry(
        media: WatchOrderMedia(
          item: item,
          id: int.parse(item.externalIds['anilist']!),
          malId: int.parse(item.externalIds['mal']!),
          format: item.externalIds['anilist_format']!,
          startDate: const WatchOrderDate(),
        ),
        isMainline: true,
      ),
  ],
);

final _jjk = [
  _season('JJK', 1, 'Saison 1', score: 1, aliases: ['Jujutsu Kaisen']),
  _season('JJK', 101, 'Film'),
  _season('JJK', 2, 'Saison 2', aliases: ['Jujutsu Kaisen 2nd Season']),
];
final _onePiece = [
  _season('One Piece', 102, 'Kai'),
  _season('One Piece', 10, 'Saga 10'),
  _season('One Piece', 1, 'Saga 1'),
  _season('One Piece', 2, 'Saga 2'),
];

SeriesResult _series(List<LegacyJsSearchResult> seasons) =>
    groupSeries(seasons).single as SeriesResult;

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
  _Runtime(this.answers) : super(store: LegacyJsAddonStore());

  final Map<String, List<LegacyJsSearchResult>> answers;
  final List<String> queries = [];

  @override
  Future<List<LegacyJsSearchResult>> searchResults({
    required LegacyJsInstalledAddon addon,
    required String keyword,
    required String languageCode,
    required List<LegacyJsTitleVariant> titleVariants,
    bool Function()? shouldCancel,
  }) async {
    queries.add(keyword);
    return answers[keyword] ?? const [];
  }

  @override
  Future<List<LegacyJsEpisode>> extractEpisodes({
    required LegacyJsInstalledAddon addon,
    required LegacyJsSearchResult result,
    bool Function()? shouldCancel,
  }) async {
    final season = seasonOf(result);
    final first = result.query == 'One Piece' ? (season - 1) * 50 + 1 : 1;
    return [
      for (var n = first; n < first + 3; n++)
        LegacyJsEpisode(
          number: n.toDouble(),
          href: '${result.href}/$n',
          title: 'Partie $season-$n',
          image: '',
          description: '',
          duration: '',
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

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 50; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<(_Runtime, GoRouter)> _open(
  WidgetTester tester,
  MediaItem item,
  List<MediaItem> franchise,
  Map<String, List<LegacyJsSearchResult>> answers,
) async {
  tester.view.physicalSize = const Size(1000, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final runtime = _Runtime(answers);
  final router = GoRouter(
    initialLocation: '/watch/${Uri.encodeComponent(item.id)}',
    routes: [
      GoRoute(
        path: '/watch/:id',
        builder: (_, state) => Scaffold(
          body: WatchPage(
            key: ValueKey(state.pathParameters['id']),
            id: state.pathParameters['id']!,
          ),
        ),
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        legacyJsAddonsProvider.overrideWith(_Addons.new),
        legacyJsRuntimeProvider.overrideWith((ref) => runtime),
        localLibraryProvider.overrideWith(_Library.new),
        downloadsProvider.overrideWith(_Downloads.new),
        mediaDetailsProvider.overrideWith(
          (ref, id) async => franchise.where((i) => i.id == id).firstOrNull,
        ),
        watchOrderProvider.overrideWith((ref, id) async => _order(franchise)),
      ],
      child: MaterialApp.router(
        theme: EditorialTheme.fromLegacy(AppTheme.dark()),
        locale: const Locale('en'),
        localizationsDelegates: const [AppLocalizations.delegate],
        routerConfig: router,
      ),
    ),
  );
  await _settle(tester);
  return (runtime, router);
}

Future<void> _close(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 30));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => AppLocalizations.load(const Locale('en')));
  setUp(() {
    PersoBuild.debugOverride = true;
    SharedPreferences.setMockInitialValues({
      'legacyAddons.enabled.v1': true,
      'legacyAddons.acknowledgedIds.v1': <String>['vf'],
    });
  });
  tearDown(() => PersoBuild.debugOverride = null);

  test('one row per work, seasons in order, extras last', () {
    final works = groupSeries([
      ..._onePiece,
      _season('All Out', 1, 'Saison 1', score: 0.33),
    ]);
    expect(works.map((w) => w.title), ['One Piece']);
    expect((works.single as SeriesResult).seasons.map(seasonNameOf), [
      'Saga 1',
      'Saga 2',
      'Saga 10',
      'Kai',
    ]);
  });

  group('progress goes to the right entry', () {
    final s1 = _entry(1, 'Jujutsu Kaisen');
    final movie = _entry(2, 'Jujutsu Kaisen 0', format: 'MOVIE');
    final s2 = _entry(3, 'Jujutsu Kaisen 2nd Season');
    final order = _order([s1, movie, s2]);
    SeasonTarget target(
      MediaItem item,
      int season, {
      List<LegacyJsSearchResult>? of,
      WatchOrder? franchise,
      bool absolute = false,
    }) {
      final series = _series(of ?? _jjk);
      return seasonTarget(
        item: item,
        series: series,
        picked: series.seasons.firstWhere((s) => seasonOf(s) == season),
        order: franchise ?? order,
        absolute: absolute,
      );
    }

    test('each season opens its own AniList entry', () {
      expect(target(s1, 1), isA<StayHere>());
      expect((target(s1, 2) as OtherEntry).item.id, s2.id);
      expect(target(s2, 2), isA<StayHere>());
      expect((target(s2, 1) as OtherEntry).item.id, s1.id);
    });

    test('a film never counts as an episode of the series', () {
      expect(target(s1, 101), isA<LocalTitle>());
      expect(target(movie, 101), isA<StayHere>());
    });

    test('sagas with absolute numbers stay on the single entry', () {
      final op = _entry(21, 'One Piece');
      final single = _order([op]);
      expect(
        target(op, 10, of: _onePiece, franchise: single, absolute: true),
        isA<StayHere>(),
      );
      expect(
        target(op, 10, of: _onePiece, franchise: single),
        isA<LocalTitle>(),
      );
    });
  });

  testWidgets('One Piece: real title first, one row, then the saga', (
    tester,
  ) async {
    final op = _entry(
      21,
      'One Piece',
    ).copyWith(aliases: ["All'arrembaggio!", 'OP']);
    final (runtime, _) = await _open(
      tester,
      op,
      [op],
      {
        'One Piece': _onePiece,
        "All'arrembaggio!": [_season('All Out', 1, 'Saison 1', score: 0.33)],
      },
    );
    expect(runtime.queries, ['One Piece']);
    expect(find.text('One Piece'), findsNWidgets(2)); // header and source
    expect(find.textContaining('Saga'), findsNothing);
    expect(find.text('Search language priority'), findsNothing);

    await tester.tap(find.text('One Piece').last);
    await _settle(tester);
    expect(find.text('Saga 1'), findsOneWidget);
    expect(find.text('Kai'), findsOneWidget);
    await tester.tap(find.text('Saga 2'));
    await _settle(tester);
    expect(find.textContaining('Partie 2-51'), findsWidgets);
    expect(find.byKey(const ValueKey('watch-season-button')), findsOneWidget);
    expect(find.text('Saga 2'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('watch-season-button')));
    await _settle(tester);
    await tester.tap(find.text('Saga 10'));
    await _settle(tester);
    expect(find.textContaining('Partie 10-451'), findsWidgets);
    expect(find.textContaining('Partie 2-51'), findsNothing);
    expect(tester.takeException(), isNull);
    await _close(tester);
  });

  testWidgets('season 2 moves to its own AniList page', (tester) async {
    final s1 = _entry(1, 'Jujutsu Kaisen');
    final s2 = _entry(3, 'Jujutsu Kaisen 2nd Season');
    final (_, router) = await _open(
      tester,
      s1,
      [s1, s2],
      {'Jujutsu Kaisen': _jjk},
    );
    await tester.tap(find.text('JJK'));
    await _settle(tester);
    await tester.tap(find.text('Saison 2'));
    await _settle(tester);
    expect(
      Uri.decodeComponent(
        router.routerDelegate.currentConfiguration.last.matchedLocation,
      ),
      '/watch/anilist:3',
    );
    expect(find.textContaining('Partie 2-1'), findsWidgets);
    expect(tester.takeException(), isNull);
    await _close(tester);
  });
}
