import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mirushin/features/source_titles/manga_handoff.dart';
import 'package:mirushin/features/tracking/domain/anilist_connections.dart';
import 'package:mirushin/shared/models/media_item.dart';
import 'package:shared_preferences/shared_preferences.dart';

MediaItem _manga(String title, {int year = 2018, String format = 'MANGA'}) =>
    MediaItem(
      id: 'anilist:manga:1',
      title: title,
      originalTitle: '',
      overview: '',
      type: MediaType.manga,
      year: year,
      posterUrl: '',
      backdropUrl: '',
      rating: 0,
      genres: const [],
      sourceProvider: 'AniList Manga',
      externalIds: {
        'anilist': '1',
        'anilist_type': 'MANGA',
        'anilist_format': format,
      },
      statusLabel: '',
    );

class _Server implements HttpClientAdapter {
  final List<String> asked = [];
  final Map<int, String> ends = {};
  List<Map<String, Object?>> results = [];
  int status = 200;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    asked.add(options.path);
    final id = int.tryParse(options.path.split('/').last);
    return ResponseBody.fromString(
      jsonEncode(
        id == null
            ? {'results': results}
            : {
                'series_id': id,
                'url': 'https://www.mangaupdates.com/series/$id',
                'anime': {'start': null, 'end': ends[id]},
              },
      ),
      status,
      headers: {
        'content-type': ['application/json'],
        if (status == 429) 'retry-after': ['120'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

Map<String, Object?> _row(int id, String title, String type, String year) => {
  'record': {'series_id': id, 'title': title, 'type': type, 'year': year},
  'hit_title': title,
};

void main() {
  late _Server server;
  late DateTime now;
  late MangaUpdates client;
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    MangaUpdates.reset();
    server = _Server();
    now = DateTime(2026);
    client = MangaUpdates(
      Dio(BaseOptions(baseUrl: 'https://example.invalid'))
        ..httpClientAdapter = server,
      now: () => now,
    );
  });

  test('homonyms are told apart by year, type and author', () async {
    server
      ..results = [
        _row(1, 'Jigokuraku', 'Manga', '2005'),
        _row(2, 'Jigokuraku dj - Autre', 'Doujinshi', '2018'),
        _row(3, 'Jigokuraku (KAKU Yuuji)', 'Manga', '2018'),
      ]
      ..ends[3] = 'Vol 5, Chap 45 (S1) / Vol 10, Chap 89 (S2)';
    final found = await client.endOf(_manga('Jigokuraku'));
    expect(found?.end, contains('Chap 89 (S2)'));
    expect(found?.url, endsWith('/3'));
    expect(server.asked, ['/series/search', '/series/3']);
  });

  test('a new season is seen within a day, with few requests', () async {
    final manga = _manga('Jujutsu Kaisen');
    server
      ..results = [_row(7, 'Jujutsu Kaisen', 'Manga', '2018')]
      ..ends[7] = 'Vol 16, Chap 137 (S2)';
    expect((await client.endOf(manga))?.end, contains('(S2)'));
    server.ends[7] = 'Vol 16, Chap 137 (S2) / Vol 21, Chap 181 (S3)';
    now = now.add(const Duration(hours: 2));
    await client.endOf(manga);
    expect(server.asked, hasLength(2)); // kept

    now = now.add(const Duration(hours: 23));
    expect((await client.endOf(manga))?.end, contains('(S3)'));
    expect(server.asked.last, '/series/7'); // the title is not searched again
    expect(server.asked, hasLength(3));
  });

  test('a busy service is left alone, the last answer stays', () async {
    final manga = _manga('Jujutsu Kaisen');
    server
      ..results = [_row(7, 'Jujutsu Kaisen', 'Manga', '2018')]
      ..ends[7] = 'Vol 16, Chap 137 (S2)';
    await client.endOf(manga);
    now = now.add(const Duration(days: 2));
    server.status = 429;
    expect((await client.endOf(manga))?.end, contains('(S2)'));
    final asked = server.asked.length;
    await client.endOf(manga);
    expect(server.asked, hasLength(asked));
  });

  test('the manga comes from AniList, never the novel', () {
    final anime = _manga('Slime').copyWith(title: 'Slime');
    final connections = TitleConnections(1, {
      CreditSection.relations: CreditPage([
        Credit(
          media: _manga('Slime', format: 'NOVEL'),
          role: 'Source',
        ),
        Credit(media: _manga('Slime Gaiden'), role: 'Spin off'),
        Credit(media: _manga('Slime!'), role: 'Adaptation'),
      ]),
    });
    expect(mangaOf(anime, connections)?.title, 'Slime!');
    expect(mangaOf(anime, null), isNull);
  });

  test('a correction holds until the anime goes further', () async {
    final manga = _manga('X');
    MangaHandoff at(int season, double chapter) => MangaHandoff(
      manga: manga,
      end: (chapter: chapter, ongoing: false, afterFilm: null),
      season: season,
      url: '',
    );
    await at(2, 138).correct(140);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getKeys().single, contains('.2.138'));
    await at(2, 138).correct(null);
    expect(prefs.getKeys(), isEmpty);
  });
}
