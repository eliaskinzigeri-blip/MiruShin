import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mirushin/app/app_routes.dart';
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
import 'package:mirushin/features/media_details/application/anilist_connections.dart';
import 'package:mirushin/features/media_details/application/watch_order_provider.dart';
import 'package:mirushin/features/media_details/domain/watch_order.dart';
import 'package:mirushin/features/metadata/application/metadata_providers.dart';
import 'package:mirushin/features/player/application/player_host.dart';
import 'package:mirushin/features/player/domain/player_models.dart';
import 'package:mirushin/features/source_titles/manga_handoff.dart';
import 'package:mirushin/features/source_titles/season_selector.dart';
import 'package:mirushin/features/source_titles/series_seasons.dart';
import 'package:mirushin/features/source_titles/source_title.dart';
import 'package:mirushin/features/source_titles/source_title_providers.dart';
import 'package:mirushin/features/source_titles/stream_language.dart';
import 'package:mirushin/features/tracking/domain/anilist_connections.dart';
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
  String kind = 'main',
  String own = '',
  String parent = '',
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
    'classification': 'teen',
    'series': {
      'title': work,
      'kind': kind,
      'name': own,
      'parent': parent.isEmpty ? work : parent,
      'href': 'https://x.example/$work?series=1',
    },
  },
);

LegacyJsSearchResult _film(String parent, String name) => _season(
  '$parent — $name',
  1,
  name,
  kind: 'film',
  own: name,
  parent: parent,
);

List<LegacyJsEpisode> _numbers(int first, int count) => [
  for (var n = first; n < first + count; n++)
    LegacyJsEpisode(
      number: n.toDouble(),
      href: '$n',
      title: '',
      image: '',
      description: '',
      duration: '',
    ),
];

MediaItem _entry(int id, String title, {String format = 'TV', int? episodes}) =>
    MediaItem(
      episodeCount: episodes,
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
  _season('JJK', 2, 'Saison 2', aliases: ['Jujutsu Kaisen 2nd Season']),
  _film('JJK', 'Jujutsu Kaisen 0'),
  _season('JJK — Kai', 1, 'Kai', kind: 'extra', own: 'Kai', parent: 'JJK'),
];
final _onePiece = [
  _season('One Piece', 10, 'Saga 10'),
  _season('One Piece', 1, 'Saga 1', aliases: ['One Piece']),
  _season('One Piece', 2, 'Saga 2'),
  _season('One Piece — Kai', 1, 'Saga 1', kind: 'extra', own: 'Kai'),
  _film('One Piece', 'RED'),
  _film('One Piece', 'Strong World'),
  _film('One Piece', 'Z'),
];

SeriesResult _main(List<LegacyJsSearchResult> results) =>
    groupSeries(results).whereType<SeriesResult>().firstWhere((w) => w.isMain);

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

List<String> _streams = const ['VF'];

/// Adds a special without video after the last episode of each season.
bool _deadSpecial = false;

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
  Future<LegacyJsResolvedStreams> extractStreams({
    required LegacyJsInstalledAddon addon,
    required LegacyJsEpisode episode,
    String? voiceover,
    bool Function()? shouldCancel,
  }) async => LegacyJsResolvedStreams(
    addonId: addon.id,
    episode: episode,
    candidates: [
      for (final title in episode.title == 'SP' ? const <String>[] : _streams)
        LegacyJsStreamCandidate(
          title: title,
          url:
              'https://cdn.example/${Uri.encodeComponent(title)}/'
              '${Uri.encodeComponent(episode.title)}.mp4',
        ),
    ],
    raw: null,
  );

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
      if (_deadSpecial)
        LegacyJsEpisode(
          number: first + 2.01,
          href: '${result.href}/sp',
          title: 'SP',
          image: '',
          description: '',
          duration: '',
        ),
    ];
  }
}

class _Host extends PlayerHost {
  final List<PlayerRouteArgs> opened = [];
  final List<Object?> results = [];

  @override
  Future<Object?> open(
    Object args, {
    GoRouter? router,
    Object? tag,
    PlayerHandoff? handoff,
  }) async {
    opened.add(args as PlayerRouteArgs);
    return results.isEmpty ? null : results.removeAt(0);
  }
}

final _jjkManga = _entry(99, 'Jujutsu Kaisen', format: 'MANGA').copyWith(
  externalIds: {
    'anilist': '99',
    'anilist_type': 'MANGA',
    'anilist_format': 'MANGA',
    'anilist_is_adult': 'false',
  },
);

class _Ends implements MangaUpdates {
  @override
  Future<MangaEnd?> endOf(MediaItem manga) async => (
    end: 'Vol 8, Chap 63 (S1) / Vol 16, Chap 137 (S2)',
    url: 'https://www.mangaupdates.com/series/x',
  );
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

Future<(_Runtime, _Host, GoRouter)> _open(
  WidgetTester tester,
  MediaItem item,
  List<MediaItem> franchise,
  Map<String, List<LegacyJsSearchResult>> answers,
) async {
  tester.view.physicalSize = const Size(1000, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final runtime = _Runtime(answers);
  final host = _Host();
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
        playerHostProvider.overrideWith(() => host),
        titleConnectionsProvider.overrideWith(
          (ref, key) async => TitleConnections(1, {
            CreditSection.relations: CreditPage([
              if (key.anilist == 1) Credit(media: _jjkManga, role: 'Source'),
            ]),
          }),
        ),
        mangaUpdatesProvider.overrideWithValue(_Ends()),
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
  return (runtime, host, router);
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
  tearDown(() {
    PersoBuild.debugOverride = null;
    _streams = const ['VF'];
    _deadSpecial = false;
    StreamChoice.exact = false;
  });

  test('one row per work: seasons together, Kai and films apart', () {
    final works = groupSeries([
      ..._onePiece,
      _season('All Out', 1, 'Saison 1', score: 0.33),
    ]).cast<SeriesResult>();
    expect(works.map((w) => w.title), [
      'One Piece',
      'One Piece — Kai',
      'One Piece — RED',
      'One Piece — Strong World',
      'One Piece — Z',
    ]);
    expect(works.first.seasons.map(seasonNameOf), [
      'Saga 1',
      'Saga 2',
      'Saga 10',
    ]);
  });

  test('a film page finds its own film', () {
    final works = groupSeries(_onePiece);
    String? found(String title) =>
        workFor(_entry(9, title, format: 'MOVIE'), works, null)?.title;
    expect(found('ONE PIECE FILM: RED'), 'One Piece — RED');
    expect(found('One Piece Film: Strong World'), 'One Piece — Strong World');
    expect(found('ONE PIECE FILM Z'), 'One Piece — Z');
    expect(found('One Piece: Omatsuri Danshaku'), isNull);
    expect(workFor(_entry(21, 'One Piece'), works, null)?.title, 'One Piece');
  });

  test('films with a Japanese title follow the order of release', () {
    final movies = [
      _entry(11, 'One Piece: Omatsuri Danshaku', format: 'MOVIE'),
      _entry(12, 'ONE PIECE FILM: STRONG WORLD', format: 'MOVIE'),
      _entry(13, 'ONE PIECE FILM: RED', format: 'MOVIE'),
      _entry(14, 'ONE PIECE FILM: BAAD', format: 'MOVIE'),
    ];
    final works = groupSeries([
      _season('One Piece', 1, 'Saga 1'),
      _film('One Piece', 'Le Baron'),
      _film('One Piece', 'Strong World'),
      _film('One Piece', 'RED'),
    ]);
    expect(
      [for (final m in movies) workFor(m, works, _order(movies))?.title],
      [
        'One Piece — Le Baron',
        'One Piece — Strong World',
        'One Piece — RED',
        null,
      ],
    );
  });

  group('progress goes to the right entry', () {
    final s1 = _entry(1, 'Jujutsu Kaisen');
    final s2 = _entry(3, 'Jujutsu Kaisen 2nd Season');
    List<String?> ids(
      MediaItem item,
      List<LegacyJsSearchResult> results,
      List<MediaItem> franchise, {
      Map<int, (int, int)> lists = const {},
    }) {
      final series = _main(results);
      final entries = seasonEntries(
        item: item,
        series: series,
        order: _order(franchise),
        episodes: {
          for (final s in series.seasons)
            if (lists[seasonOf(s)] case (final int first, final int count))
              s.href: _numbers(first, count),
        },
      );
      return [for (final s in series.seasons) entries[s.href]?.id];
    }

    test('each season keeps its entry, from any page', () {
      expect(ids(s1, _jjk, [s1, s2]), ['anilist:1', 'anilist:3']);
      expect(ids(s2, _jjk, [s1, s2]), ['anilist:1', 'anilist:3']);
    });

    test('sagas with absolute numbers stay on the single entry', () {
      final op = _entry(21, 'One Piece');
      expect(
        ids(op, _onePiece, [op], lists: {2: (62, 82), 10: (878, 211)}),
        List.filled(3, 'anilist:21'),
      );
      expect(ids(op, _onePiece, [op]), ['anilist:21', null, null]);
    });

    test('seasons named after their arc are told by their length', () {
      final list = [
        _entry(1, 'Kimetsu no Yaiba', episodes: 26),
        _entry(2, 'Kimetsu no Yaiba: Mugen Ressha-hen (TV)', episodes: 7),
        _entry(3, 'Kimetsu no Yaiba: Yuukaku-hen', episodes: 11),
        _entry(4, 'Kimetsu no Yaiba: Katanakaji no Sato-hen', episodes: 11),
        _entry(5, 'Kimetsu no Yaiba: Hashira Geiko-hen', episodes: 8),
      ];
      final results = [
        for (var i = 1; i <= 4; i++) _season('Demon Slayer', i, 'Saison $i'),
      ];
      const lengths = {1: (1, 26), 2: (1, 11), 3: (1, 11), 4: (1, 8)};
      expect(ids(list.first, results, list, lists: lengths), [
        'anilist:1',
        'anilist:3',
        'anilist:4',
        'anilist:5',
      ]);
      // Two readings are possible: nothing is guessed.
      expect(ids(list.first, results.take(2).toList(), list, lists: lengths), [
        'anilist:1',
        null,
      ]);
    });

    test('a spin-off released in between does not split the anime', () {
      final list = [
        _entry(1, 'Boku no Hero Academia'),
        _entry(2, 'Vigilante: Boku no Hero Academia ILLEGALS'),
        _entry(3, 'Boku no Hero Academia FINAL SEASON'),
      ];
      expect(animeEntries(list[2], _order(list)).map((e) => e.id), [
        'anilist:1',
        'anilist:3',
      ]);
    });

    test('a sequel with its own name is another anime', () {
      final naruto = _entry(20, 'Naruto');
      final shippuden = _entry(1735, 'Naruto: Shippuuden');
      final order = _order([naruto, shippuden]);
      expect(animeEntries(shippuden, order).map((e) => e.id), ['anilist:1735']);
      expect(animeEntries(naruto, order).map((e) => e.id), ['anilist:20']);
      expect(
        ids(
          shippuden,
          [
            _season('NS', 1, 'Avec Fillers', aliases: ['Naruto Shippuden']),
          ],
          [naruto, shippuden],
        ),
        ['anilist:1735'],
      );
      expect(animeEntries(s2, _order([s1, s2])).first.id, 'anilist:1');
    });
  });

  // First: the tests share one queue of AniList requests.
  testWidgets('an anime that is not found shows the search', (tester) async {
    final item = _entry(5, 'Inconnu');
    await _open(tester, item, [item], {});
    expect(find.text('Find Sources'), findsOneWidget);
    await _close(tester);
  });

  testWidgets('One Piece opens on its episodes, without the search', (
    tester,
  ) async {
    final op = _entry(
      21,
      'One Piece',
    ).copyWith(aliases: ["All'arrembaggio!", 'OP']);
    final (runtime, _, _) = await _open(
      tester,
      op,
      [op],
      {
        'One Piece': _onePiece,
        "All'arrembaggio!": [_season('All Out', 1, 'Saison 1', score: 0.33)],
      },
    );
    expect(runtime.queries, ['One Piece']);
    expect(find.text('Find Sources'), findsNothing);
    expect(find.textContaining('Partie 1-1'), findsWidgets);
    expect(find.text('Saga 1'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('watch-season-button')));
    await _settle(tester);
    expect(find.text('Kai'), findsNothing);
    await tester.tap(find.text('Saga 10'));
    await _settle(tester);
    expect(find.textContaining('Partie 10-451'), findsWidgets);
    expect(find.textContaining('Partie 1-1'), findsNothing);
    expect(tester.takeException(), isNull);
    await _close(tester);
  });

  testWidgets('the last episode of season 1 goes on with season 2', (
    tester,
  ) async {
    final s1 = _entry(1, 'Jujutsu Kaisen');
    final s2 = _entry(3, 'Jujutsu Kaisen 2nd Season');
    final (_, host, router) = await _open(
      tester,
      s1,
      [s1, s2],
      {'Jujutsu Kaisen': _jjk},
    );
    host.results.add(const PlayerNextEpisodeResult());
    await tester.ensureVisible(find.textContaining('Partie 1-3').first);
    await tester.tap(find.textContaining('Partie 1-3').first);
    await _settle(tester);

    expect(host.opened.map((a) => a.bundle.episode.title), [
      'Partie 1-3',
      'Partie 2-1',
    ]);
    // Each season reports to its own entry, always as its first season.
    expect(host.opened.map((a) => a.item.id), ['anilist:1', 'anilist:3']);
    expect(host.opened.map((a) => a.seasonNumber), [1, 1]);
    // Same page, now on season 2.
    expect(
      Uri.decodeComponent(
        router.routerDelegate.currentConfiguration.last.matchedLocation,
      ),
      '/watch/anilist:1',
    );
    expect(find.text('Saison 2'), findsOneWidget);
    expect((await LastSeason.of('anilist:1'))?.id, 'anilist:3');
    expect(tester.takeException(), isNull);
    await _close(tester);
  });

  testWidgets('an episode asks VF or VOSTFR, then keeps the language', (
    tester,
  ) async {
    _streams = const [
      '[VF • AS] Ansembed',
      '[VF • AS] VOE',
      '[VOSTFR • AS] Ansembed',
      '[VOSTFR • AS] VOE',
    ];
    final s1 = _entry(1, 'Jujutsu Kaisen');
    final (_, host, _) = await _open(
      tester,
      s1,
      [s1],
      {'Jujutsu Kaisen': _jjk},
    );
    String server(int i) => host.opened[i].bundle.selectedServer.title;
    host.results.add(const PlayerNextEpisodeResult());
    await tester.ensureVisible(find.textContaining('Partie 1-1').first);
    await tester.tap(find.textContaining('Partie 1-1').first);
    await _settle(tester);
    expect(host.opened, isEmpty);
    expect(find.text('Dans quelle langue ?'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('language-VOSTFR')));
    await _settle(tester);
    // The best one of the language, and the next episode does not ask again.
    expect(host.opened, hasLength(2));
    expect(server(0), '[VOSTFR • AS] Ansembed');
    expect(server(1), '[VOSTFR • AS] Ansembed');

    // The full list stays one tap away.
    await tester.ensureVisible(find.textContaining('Partie 1-3').first);
    await tester.tap(find.textContaining('Partie 1-3').first);
    await _settle(tester);
    await tester.tap(find.byKey(const ValueKey('language-exact')));
    await _settle(tester);
    expect(find.text('Dans quelle langue ?'), findsNothing);
    expect(find.textContaining('VOE'), findsWidgets);
    expect(tester.takeException(), isNull);
    await _close(tester);
  });

  testWidgets('a language that is not out yet is said to be missing', (
    tester,
  ) async {
    _streams = const ['[VOSTFR • AS] Ansembed', '[VOSTFR • AS] VOE'];
    final s1 = _entry(1, 'Jujutsu Kaisen');
    final (_, host, _) = await _open(
      tester,
      s1,
      [s1],
      {'Jujutsu Kaisen': _jjk},
    );
    await tester.ensureVisible(find.textContaining('Partie 1-1').first);
    await tester.tap(find.textContaining('Partie 1-1').first);
    await _settle(tester);
    expect(find.text('VF · pas disponible'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('language-VF')));
    await _settle(tester);
    expect(host.opened, isEmpty);
    await tester.tap(find.byKey(const ValueKey('language-VOSTFR')));
    await _settle(tester);
    expect(host.opened, hasLength(1));
    await _close(tester);
  });

  testWidgets('a special without video does not hide season 2', (tester) async {
    _deadSpecial = true;
    final s1 = _entry(1, 'Jujutsu Kaisen');
    final s2 = _entry(3, 'Jujutsu Kaisen 2nd Season');
    final (_, host, _) = await _open(
      tester,
      s1,
      [s1, s2],
      {'Jujutsu Kaisen': _jjk},
    );
    host.results.addAll([
      for (var i = 0; i < 4; i++) const PlayerNextEpisodeResult(),
    ]);
    await tester.ensureVisible(find.textContaining('Partie 1-3').first);
    await tester.tap(find.textContaining('Partie 1-3').first);
    for (var i = 0; i < 4; i++) {
      await _settle(tester);
    }
    expect(host.opened.map((a) => a.bundle.episode.title), [
      'Partie 1-3',
      'Partie 2-1',
      'Partie 2-2',
      'Partie 2-3',
    ]);
    // The last special is dead as well: the scans are offered all the same.
    expect(find.text('Lire le chapitre 138'), findsOneWidget);
    await _close(tester);
  });

  testWidgets('after the last season, the scans take over', (tester) async {
    final s1 = _entry(1, 'Jujutsu Kaisen');
    final s2 = _entry(3, 'Jujutsu Kaisen 2nd Season');
    final (_, host, router) = await _open(
      tester,
      s1,
      [s1, s2],
      {'Jujutsu Kaisen': _jjk},
    );
    // Season 1 is not the end: season 2 comes first.
    host.results.addAll([
      const PlayerNextEpisodeResult(),
      const PlayerNextEpisodeResult(),
      const PlayerNextEpisodeResult(),
      const PlayerNextEpisodeResult(),
    ]);
    await tester.ensureVisible(find.textContaining('Partie 1-3').first);
    await tester.tap(find.textContaining('Partie 1-3').first);
    await _settle(tester);
    expect(host.opened.last.bundle.episode.title, 'Partie 2-3');
    expect(find.text('La suite n\'est pas encore sortie'), findsOneWidget);
    expect(find.text('Lire le chapitre 138'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('scan-start')));
    await _settle(tester);
    expect(
      Uri.decodeComponent(
        router.routerDelegate.currentConfiguration.last.matchedLocation,
      ),
      '/watch/${_jjkManga.id}',
    );
    expect(tester.takeException(), isNull);
    await _close(tester);
  });

  testWidgets('the page of the anime goes on with the last season', (
    tester,
  ) async {
    final s1 = _entry(1, 'Jujutsu Kaisen');
    final s2 = _entry(3, 'Jujutsu Kaisen 2nd Season');
    final answers = {'Jujutsu Kaisen': _jjk, 'Jujutsu Kaisen 2nd Season': _jjk};
    await LastSeason.save(s1.id, s2);
    await _open(tester, s1, [s1, s2], answers);
    expect(find.text('Saison 2'), findsOneWidget);
    expect(find.textContaining('Partie 2-1'), findsWidgets);
    await _close(tester);

    // A season tapped on the page of the anime comes first.
    rememberSourceSeason(s1.id, 1);
    await _open(tester, s1, [s1, s2], answers);
    expect(find.text('Saison 1'), findsOneWidget);
    expect(find.textContaining('Partie 1-1'), findsWidgets);
    expect(tester.takeException(), isNull);
    await _close(tester);
  });

  testWidgets('season 2 opens the page of the anime, with its seasons', (
    tester,
  ) async {
    final s1 = _entry(1, 'Jujutsu Kaisen');
    final s2 = _entry(3, 'Jujutsu Kaisen 2nd Season');
    final router = GoRouter(
      initialLocation: '/details/anilist:3',
      routes: [
        GoRoute(
          path: '/:any/:id',
          builder: (_, state) => Scaffold(
            body: SeasonSelector(
              item: state.pathParameters['id'] == s2.id ? s2 : s1,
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
          legacyJsRuntimeProvider.overrideWith(
            (ref) => _Runtime({'Jujutsu Kaisen': _jjk}),
          ),
          watchOrderProvider.overrideWith((ref, id) async => _order([s1, s2])),
        ],
        child: MaterialApp.router(
          localizationsDelegates: const [AppLocalizations.delegate],
          routerConfig: router,
        ),
      ),
    );
    await _settle(tester);
    expect(
      Uri.decodeComponent(
        router.routerDelegate.currentConfiguration.last.matchedLocation,
      ),
      AppRoutes.mediaDetailsPath(s1.id).contains('%')
          ? Uri.decodeComponent(AppRoutes.mediaDetailsPath(s1.id))
          : AppRoutes.mediaDetailsPath(s1.id),
    );
    expect(find.text('Saison 1'), findsOneWidget);
    expect(find.text('Saison 2'), findsOneWidget);
    expect(find.textContaining('Kaisen 0'), findsNothing);

    // The Kai version is one tap away, on its own page.
    await tester.tap(find.text('Kai'));
    await _settle(tester);
    expect(
      router.routerDelegate.currentConfiguration.last.matchedLocation,
      AppRoutes.mediaDetailsPath(sourceTitleId('JJK — Kai', reading: false)),
    );
    await _close(tester);
  });

  testWidgets('a film opens on the film', (tester) async {
    final movie = _entry(2, 'Jujutsu Kaisen 0', format: 'MOVIE');
    await _open(tester, movie, [movie], {'Jujutsu Kaisen 0': _jjk});
    expect(find.text('Find Sources'), findsNothing);
    expect(find.textContaining('Partie 1-1'), findsWidgets);
    expect(find.byKey(const ValueKey('watch-season-button')), findsNothing);
    await _close(tester);
  });
}
