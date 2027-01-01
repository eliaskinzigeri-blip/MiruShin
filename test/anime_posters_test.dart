import 'package:flutter_test/flutter_test.dart';
import 'package:mirushin/core/perso_build.dart';
import 'package:mirushin/features/source_titles/anime_posters.dart';
import 'package:mirushin/shared/models/media_item.dart';

MediaItem _item(String title, {String format = 'TV', int year = 2020}) =>
    MediaItem(
      id: title,
      title: title,
      originalTitle: '',
      overview: '',
      type: format == 'MOVIE' ? MediaType.movie : MediaType.anime,
      year: year,
      posterUrl: '',
      backdropUrl: '',
      rating: 0,
      genres: const [],
      sourceProvider: 'AniList',
      externalIds: {'anilist_format': format},
      statusLabel: '',
    );

void main() {
  setUp(() => PersoBuild.debugOverride = true);
  tearDown(() => PersoBuild.debugOverride = null);

  List<String> shown(
    List<MediaItem> items, {
    String? prefer,
    bool first = false,
  }) => [
    for (final item in onePerAnime(
      items,
      (MediaItem item) => item,
      prefer: (MediaItem item) => item.title == prefer,
      keepFirst: first,
    ))
      item.title,
  ];

  final jjk = [
    _item('Jujutsu Kaisen 2nd Season', year: 2023),
    _item('Jujutsu Kaisen 0', format: 'MOVIE'),
    _item('One Piece'),
    _item('Jujutsu Kaisen'),
    _item('Jujutsu Kaisen: Shimetsu Kaiyuu - Zenpen', year: 2026),
  ];

  test('one poster per anime, films apart', () {
    expect(shown(jjk), ['Jujutsu Kaisen', 'Jujutsu Kaisen 0', 'One Piece']);
  });

  test('the season in progress, or the last one watched, can be shown', () {
    expect(
      shown(jjk, prefer: 'Jujutsu Kaisen: Shimetsu Kaiyuu - Zenpen').first,
      'Jujutsu Kaisen: Shimetsu Kaiyuu - Zenpen',
    );
    expect(shown(jjk, first: true).first, 'Jujutsu Kaisen 2nd Season');
  });

  test('later seasons are grouped without the first one', () {
    expect(
      shown([
        _item('Shingeki no Kyojin Season 3', year: 2018),
        _item('Shingeki no Kyojin Season 2', year: 2017),
        _item('Shingeki no Kyojin: The Final Season', year: 2021),
      ]),
      ['Shingeki no Kyojin Season 2'],
    );
  });

  test('other works keep their poster', () {
    final others = [
      _item('Naruto'),
      _item('Naruto: Shippuuden'),
      _item('Boku no Hero Academia'),
      _item('Vigilante: Boku no Hero Academia ILLEGALS'),
      _item('Vigilante: Boku no Hero Academia ILLEGALS 2nd Season'),
    ];
    expect(shown(others), [
      'Naruto',
      'Naruto: Shippuuden',
      'Boku no Hero Academia',
      'Vigilante: Boku no Hero Academia ILLEGALS',
    ]);
  });

  test('the original build is unchanged', () {
    PersoBuild.debugOverride = false;
    expect(shown(jjk), hasLength(5));
  });
}
