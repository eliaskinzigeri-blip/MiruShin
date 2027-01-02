import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mirushin/app/app_routes.dart';
import 'package:mirushin/app/localization/app_localizations.dart';
import 'package:mirushin/app/theme/app_theme.dart';
import 'package:mirushin/core/perso_build.dart';
import 'package:mirushin/core/security/app_secure_storage.dart';
import 'package:mirushin/core/widgets/page_back_button.dart';
import 'package:mirushin/features/catalog/application/catalog_mode.dart';
import 'package:mirushin/features/iptv/iptv_client.dart';
import 'package:mirushin/features/iptv/iptv_models.dart';
import 'package:mirushin/features/iptv/iptv_page.dart';
import 'package:mirushin/features/iptv/iptv_playback.dart';
import 'package:mirushin/features/iptv/iptv_providers.dart';
import 'package:mirushin/features/player/domain/player_models.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Storage extends AppSecureStorage {
  String? saved;
  @override
  Future<String?> readIptvAccount() async => saved;
  @override
  Future<void> writeIptvAccount(String? account) async => saved = account;
}

class _Client extends IptvClient {
  _Client(super.account);
  @override
  Future<DateTime?> signIn() async => account.password == 'bon'
      ? null
      : throw const IptvException('Identifiant ou mot de passe incorrect.');
  @override
  Future<List<IptvCategory>> categories(IptvKind kind) async =>
      const <IptvCategory>[
        IptvCategory('1', 'EN ACTION'),
        IptvCategory('2', 'FR ANIMES VF'),
        IptvCategory('3', 'FR COMEDIE'),
      ];
  @override
  Future<IptvDetails> details(IptvItem item) async => const IptvDetails(
    plot: 'Résumé',
    episodes: <IptvEpisode>[
      IptvEpisode(
        id: 'a',
        season: 1,
        number: 1,
        title: 'Pilote',
        extension: 'mp4',
        image: '',
      ),
      IptvEpisode(
        id: 'b',
        season: 2,
        number: 1,
        title: 'Retour',
        extension: 'mp4',
        image: '',
      ),
    ],
  );
  @override
  Future<List<IptvItem>> items(
    IptvKind kind, {
    String? category,
  }) async => <IptvItem>[
    for (final (String id, String cat, String name) in const [
      ('10', '1', 'EN - Heat (1995)'),
      ('20', '2', 'Naruto'),
      ('30', '3', '|FR| Le Dîner de cons (1998)'),
    ])
      if (category == null || category == cat)
        IptvItem(kind: kind, id: id, name: name, poster: '', categoryId: cat),
  ];
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));
  tearDown(() => PersoBuild.debugOverride = null);

  test('codes are read from the fields or from an M3U link', () {
    final IptvAccount a = IptvAccount.parse('ex.com:8080/', ' u ', 'p')!;
    expect('${a.server}', 'http://ex.com:8080');
    final IptvAccount b = IptvAccount.parse(
      'https://ex.com/get.php?username=u&password=p%26&type=m3u_plus',
      '',
      '',
    )!;
    expect(
      (b.username, b.password, '${b.server}'),
      ('u', 'p&', 'https://ex.com'),
    );
    expect(
      b.streamUrl(IptvKind.movie, '5', 'mkv'),
      'https://ex.com/movie/u/p&/5.mkv',
    );
    expect(IptvAccount.decode(b.encode())!.password, 'p&');
    expect(IptvAccount.parse('ex.com', '', ''), isNull);
    expect(IptvAccount.parse('ftp://ex.com', 'u', 'p'), isNull);
    expect('$b', isNot(contains('p&')));
  });

  test('animes are left out, cartoons and animation stay', () {
    for (final String name in [
      'FR | ANIMES VOSTFR',
      'Anime',
      'MANGAS',
      'Séries Manga VF',
      'JAPANIMATION',
      'FR - ANIMÉ',
      'Crunchyroll',
    ]) {
      expect(isAnimeCategory(name), isTrue, reason: name);
    }
    for (final String name in [
      'FR | ANIMATION',
      'Dessins animés',
      'DESSIN ANIME',
      'Films d\'animation',
      'Disney',
      'Animaux',
    ]) {
      expect(isAnimeCategory(name), isFalse, reason: name);
    }
    expect(isAdultCategory('XXX'), isTrue);
    expect(isAdultCategory('FR ADULTES'), isTrue);
    expect(isAdultCategory('Adulting comedy'), isFalse);
  });

  test('titles lose the tags of the provider', () {
    expect(cleanIptvTitle('|FR| Dune (2021)'), 'Dune');
    expect(cleanIptvTitle('FR - Dune 4K'), 'Dune');
    expect(cleanIptvTitle('It'), 'It');
    expect(cleanIptvTitle('2012'), '2012');
    expect(cleanIptvTitle('Spider-Man'), 'Spider-Man');
    expect(cleanIptvTitle('X-Men'), 'X-Men');
  });

  group('server', () {
    late HttpServer server;
    late IptvAccount account;
    Object? Function(Map<String, String>) answer = (_) => null;
    int status = 200;
    setUp(() async {
      HttpOverrides.global = null;
      status = 200;
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((HttpRequest request) async {
        request.response.statusCode = status;
        final Object? data = answer(request.uri.queryParameters);
        request.response.write(data is String ? data : jsonEncode(data));
        await request.response.close();
      });
      account = IptvAccount.parse('127.0.0.1:${server.port}', 'moi', 'code')!;
    });
    tearDown(() => server.close(force: true));

    test('says why it refuses, without the codes', () async {
      Future<String> message() async {
        try {
          await IptvClient(account).signIn();
          return 'ok';
        } on Object catch (error) {
          return '$error';
        }
      }

      answer = (_) => {
        'user_info': {'auth': 0},
      };
      expect(await message(), 'Identifiant ou mot de passe incorrect.');
      answer = (_) => {
        'user_info': {'auth': 1, 'status': 'Expired'},
      };
      expect(await message(), 'Cet abonnement a expiré.');
      answer = (_) => '<html>';
      expect(await message(), contains('Xtream'));
      answer = (_) => {
        'user_info': {'auth': '1', 'status': 'Active', 'exp_date': null},
      };
      expect(await message(), 'ok');
      status = 403;
      expect(await message(), 'Le serveur refuse ces codes.');
      await server.close(force: true);
      final String down = await message();
      expect(down, contains('injoignable'));
      expect(down, isNot(contains('code=')));
    });

    test('reads films and seasons, whatever the types', () async {
      answer = (Map<String, String> q) => switch (q['action']) {
        'get_vod_streams' => [
          {
            'stream_id': 7,
            'name': 'FR - Heat (1995)',
            'category_id': '3',
            'container_extension': 'mkv',
            'rating': '8.3',
          },
          {'name': 'sans id'},
          null,
        ],
        _ => {
          'info': {'plot': 'Résumé'},
          'episodes': {
            '2': [
              {'id': '21', 'episode_num': '1', 'season': 2, 'title': ''},
            ],
            '1': [
              {
                'id': 12,
                'episode_num': 2,
                'season': 1,
                'title': 'Show - S01E02 - Deux',
                'container_extension': 'mkv',
                'info': [],
              },
              {'id': '11', 'episode_num': 1, 'season': 1, 'title': 'Un'},
            ],
          },
        },
      };
      final IptvClient client = IptvClient(account);
      final IptvItem film = (await client.items(IptvKind.movie)).single;
      expect((film.title, film.year, film.rating), ('Heat', 1995, 8.3));
      final MediaPlaybackItem play = iptvPlaybackItem(account, film);
      expect(play.servers.single.url, endsWith('/movie/moi/code/7.mkv'));
      expect(play.externalIds, isEmpty);
      const IptvItem show = IptvItem(
        kind: IptvKind.series,
        id: '9',
        name: 'Show',
        poster: '',
        categoryId: '1',
      );
      final IptvDetails details = await client.details(show);
      expect(details.episodes.map((e) => e.id), ['11', '12', '21']);
      expect(details.episodes.map((e) => e.title), ['Un', 'Deux', 'Épisode 1']);
      final List<IptvEpisode> eps = details.episodes;
      const PlayerNextEpisodeResult next = PlayerNextEpisodeResult();
      expect(iptvEpisodeAfter(eps, eps[1], next)?.id, '21');
      expect(iptvEpisodeAfter(eps, eps[2], next), isNull);
      expect(iptvEpisodeAfter(eps, eps[0], null), isNull);
      expect(
        iptvEpisodeAfter(
          eps,
          eps[2],
          const PlayerEpisodeSelectionResult(episodeHref: '12'),
        )?.id,
        '12',
      );
      final MediaPlaybackItem live = iptvPlaybackItem(
        account,
        IptvItem.fromJson(IptvKind.live, {'stream_id': 4, 'name': 'TF1'})!,
      );
      expect(live.ignoreProgress, isTrue);
      expect(live.servers.map((s) => s.url.split('/').last), [
        '4.m3u8',
        '4.ts',
      ]);
    });
  });

  test('the tab only exists in this build', () {
    bool tab() => appNavigationItemsForMode(
      CatalogMode.anilist,
    ).any((item) => item.path == AppRoutes.iptv);
    expect(tab(), isFalse);
    PersoBuild.debugOverride = true;
    expect(tab(), isTrue);
  });

  testWidgets('sign in, browse without animes, search, sign out', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final _Storage storage = _Storage();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          iptvStorageProvider.overrideWithValue(storage),
          iptvClientBuilderProvider.overrideWithValue(_Client.new),
        ],
        child: MaterialApp(
          theme: AppTheme.dark(),
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
          ],
          home: const Scaffold(body: IptvPage()),
        ),
      ),
    );
    // The texts of the app are read from its files.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('iptv-server')), 'ex.com');
    await tester.enterText(find.byKey(const Key('iptv-user')), 'u');
    await tester.enterText(find.byKey(const Key('iptv-password')), 'faux');
    await tester.tap(find.byKey(const Key('iptv-connect')));
    await tester.pumpAndSettle();
    expect(find.text('Identifiant ou mot de passe incorrect.'), findsOneWidget);
    expect(storage.saved, isNull);

    await tester.enterText(find.byKey(const Key('iptv-password')), 'bon');
    await tester.tap(find.byKey(const Key('iptv-connect')));
    await tester.pumpAndSettle();
    expect(storage.saved, isNotNull);
    expect(find.text('Le Dîner de cons'), findsOneWidget);
    expect(find.text('FR ANIMES VF'), findsNothing);
    expect(
      tester.getTopLeft(find.text('FR COMEDIE')).dy,
      lessThan(tester.getTopLeft(find.text('EN ACTION')).dy),
    );

    await tester.enterText(find.byType(EditableText), 'diner');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(find.text('Le Dîner de cons'), findsOneWidget);
    expect(find.text('Heat'), findsNothing);
    await tester.enterText(find.byType(EditableText), 'naruto');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(find.text('Rien à afficher ici.'), findsOneWidget);

    // The page of a series: seasons, then the episodes of the one chosen.
    await tester.enterText(find.byType(EditableText), '');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('Séries'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Le Dîner de cons'));
    await tester.pumpAndSettle();
    expect(find.text('Commencer'), findsOneWidget);
    expect(find.text('1. Pilote'), findsOneWidget);
    await tester.tap(find.text('Saison 2'));
    await tester.pumpAndSettle();
    expect(find.text('1. Retour'), findsOneWidget);
    expect(find.text('1. Pilote'), findsNothing);
    await tester.tap(find.byType(PageBackButton).first);
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Options'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Se déconnecter'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Se déconnecter'));
    await tester.pumpAndSettle();
    expect(storage.saved, isNull);
    expect(find.byKey(const Key('iptv-connect')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
