import 'package:flutter_test/flutter_test.dart';
import 'package:mirushin/features/source_titles/manga_chapter.dart';

/// Texts copied from MangaUpdates.
const _jjk =
    'Vol 8, Chap 63 (S1) / Vol 16, Chap 137 (S2) / Vol 21, Chap 181 Page 14 (S3)';
const _demonSlayer =
    'Vol 7, Chap 54 Page 4 (S1) / Vol 11, Chap 97 (S2) / Vol 15, Chap 127 (S3) '
    '/ Vol 16, Chap 139 (S4) / Vol 18, Chap 156 (Infinity Castle Movie 1)';
const _naruto =
    'Vol 27, Chap 238 (Naruto) / Vol 72, Chap 699 (Shippuden) '
    'Chap 700 adapted in Boruto EP 24';

void main() {
  AnimeEnd? at(
    String end, {
    int season = 1,
    int seasons = 1,
    String title = 'X',
    int year = 0,
  }) =>
      animeEnd(end, season: season, seasons: seasons, title: title, year: year);

  test('a new season moves the chapter, without doing anything', () {
    expect(at(_jjk, season: 2, seasons: 2)?.chapter, 138);
    expect(at(_jjk, season: 3, seasons: 3)?.chapter, 181); // in the middle
    // Season 4 is out but not written yet: nothing rather than season 3.
    expect(at(_jjk, season: 4, seasons: 4), isNull);
  });

  test('the parts of a season count together', () {
    expect(
      at(
        'Vol 8, Chap 34 (S1 + OVA 1) / Vol 12, Chap 50 (S2) / '
        'Vol 22, Chap 90 (S3P2) / Vol 34, Chap 139 (S4P3)',
        season: 3,
        seasons: 3,
      )?.chapter,
      91,
    );
    expect(at('Vol 1, Chap 10 (S1P1) / Vol 2, Chap 20 (S1P2)')?.chapter, 21);
  });

  test('a series on air', () {
    final end = at(
      'Vol 113, Chap 1150 (As of EP 1180)',
      season: 12,
      seasons: 12,
    )!;
    expect(end.chapter, 1151);
    expect(end.ongoing, isTrue);
  });

  test('the film that follows is told apart', () {
    final end = at(_demonSlayer, season: 4, seasons: 4)!;
    expect(end.chapter, 140);
    expect(end.afterFilm, 157);
    expect(at(_demonSlayer, season: 3, seasons: 3)?.chapter, 128);
  });

  test('works told apart by name or by year', () {
    expect(at(_naruto, title: 'Naruto')?.chapter, 239);
    expect(at(_naruto, title: 'Naruto Shippuden')?.chapter, 700);
    const dragonBall =
        'Vol 16, Chap 194 (Dragon Ball) / Vol 42, Chap 519 (DBZ/Kai)';
    expect(at(dragonBall, title: 'Dragon Ball')?.chapter, 195);
    expect(at(dragonBall, title: 'Dragon Ball Z'), isNull);
    const hunter =
        'Vol 1, Chap 2 (1998) / Vol 18, Chap 185 Page 11 (1999 Greed Island '
        'Final) / Vol 32, Chap 339 (2011) Phantom Rouge Movie includes Vol 0';
    expect(at(hunter, title: 'Hunter x Hunter', year: 2011)?.chapter, 340);
  });

  test('notes and unclear texts are not taken for an end', () {
    expect(
      at(
        'Vol 5, Chap 38 (S1) / Vol 9, Chap 74 (S2) Also adapted Chap 81',
        season: 2,
        seasons: 2,
      )?.chapter,
      75,
    );
    expect(at(''), isNull);
    expect(at('Vol 1 (Land of Waves Arc)'), isNull);
    expect(at('Vol 3, Chap 20')?.chapter, 21);
  });
}
