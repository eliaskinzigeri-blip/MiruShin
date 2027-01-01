import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mirushin/core/content/content_safety_policy.dart';
import 'package:mirushin/features/addons/domain/legacy_js_models.dart';
import 'package:mirushin/features/media_details/domain/watch_order.dart';
import 'package:mirushin/features/source_titles/season_selector.dart';
import 'package:mirushin/features/source_titles/source_title.dart';
import 'package:mirushin/features/source_titles/source_title_providers.dart';
import 'package:mirushin/features/watch/application/watch_session.dart';
import 'package:mirushin/shared/models/media_item.dart';

LegacyJsSearchResult _result(
  String title, {
  String? series,
  List<String> aliases = const [],
}) => LegacyJsSearchResult(
  addonId: 'vf',
  addonName: 'VF',
  title: title,
  image: 'https://img.example/p.jpg',
  href: 'https://x.example/$title',
  languageCode: 'fr',
  query: title,
  score: 1,
  raw: {
    if (series != null)
      'series': {
        'title': series,
        'href': 'https://x.example/$series?series=1',
        'aliases': aliases,
      },
  },
);

MediaItem _media(String id, String title, {List<String> aliases = const []}) =>
    MediaItem(
      id: id,
      title: title,
      originalTitle: '',
      overview: '',
      type: MediaType.anime,
      year: 0,
      posterUrl: '',
      backdropUrl: '',
      rating: 0,
      genres: const [],
      sourceProvider: 'AniList',
      externalIds: const {},
      statusLabel: '',
      aliases: aliases,
    );

void main() {
  test('an ID keeps its title and kind', () {
    for (final title in ['Pokémon : 100 % œuf?', '進撃', 'a/b:c']) {
      final parsed = parseSourceTitleId(sourceTitleId(title, reading: true));
      expect(parsed?.title, title);
      expect(parsed?.reading, isTrue);
    }
    expect(parseSourceTitleId('anilist:1'), isNull);
    expect(parseSourceTitleId('source:anime:***'), isNull);
  });

  test('only titles absent from the catalog are added, once each', () {
    final found = missingFromCatalog(
      query: 'Demon Slayer',
      results: [
        _result('Demon Slayer — Saison 1', series: 'Demon Slayer'),
        _result('Demon Slayer — Saison 2', series: 'Demon Slayer'),
        _result('Autre chose'),
      ],
      catalog: const [],
    );
    expect(found.map((r) => r.title), ['Demon Slayer']);
    expect(found.single.href, endsWith('?series=1'));

    expect(
      missingFromCatalog(
        query: 'Demon Slayer',
        results: [
          _result(
            'Demon Slayer — Saison 1',
            series: 'Demon Slayer',
            aliases: ['Kimetsu no Yaiba'],
          ),
        ],
        catalog: [_media('anilist:101922', 'Kimetsu no Yaiba')],
      ),
      isEmpty,
    );
  });

  test('a title without a declared rating stays hidden', () {
    const policy = ContentSafetyPolicy.current;
    MediaItem item(String rating) =>
        sourceTitleItem(_result('X'), reading: false, rating: rating);
    expect(policy.allowsMedia(item('teen')), isTrue);
    expect(policy.allowsSources(item('teen')), isTrue);
    expect(policy.allowsMedia(item('')), isFalse);
    expect(policy.allowsMedia(item('explicit')), isFalse);
  });

  test('source titles choose the source first, then the season', () {
    final item = sourceTitleItem(_result('X'), reading: false, rating: 'teen');
    expect(WatchSession.initial(item).step, WatchStep.pickSource);
  });

  test('seasons are numbered in order, films have their own page', () {
    WatchOrderEntry entry(int id, String title, String format, bool main) =>
        WatchOrderEntry(
          media: WatchOrderMedia(
            item: _media('anilist:$id', title),
            id: id,
            malId: id,
            format: format,
            startDate: const WatchOrderDate(),
          ),
          isMainline: main,
        );
    final choices = animeSeasons(
      _media('anilist:3', 'JJK 2'),
      WatchOrder(
        entries: [
          entry(1, 'JJK', 'TV', true),
          entry(2, 'JJK 0', 'MOVIE', true),
          entry(3, 'JJK 2', 'TV', true),
        ],
      ),
      'Saison',
    );
    expect(choices.map((c) => c.label), ['Saison 1', 'Saison 2']);
    expect(choices[1].item.id, 'anilist:3');
  });

  testWidgets('the title page lists the seasons of the addon', (tester) async {
    final item = sourceTitleItem(
      _result('X'),
      reading: false,
      rating: 'teen',
      details: const LegacyJsSourceDetails(
        title: 'X',
        description: 'Synopsis',
        aliases: [],
        airdate: '',
        image: '',
        raw: {
          'seasons': [
            {'number': 1, 'name': 'Saison 1'},
            {'number': 101, 'name': 'Film'},
          ],
        },
      ),
    );
    expect(item.overview, 'Synopsis');
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(body: SeasonSelector(item: item)),
        ),
      ),
    );
    expect(find.text('Saison 1'), findsOneWidget);
    expect(find.text('Film'), findsOneWidget);
  });

  test('a tapped season is used once', () {
    rememberSourceSeason('source:a', 3);
    expect(takeSourceSeason('source:a'), 3);
    expect(takeSourceSeason('source:a'), isNull);
  });
}
