import 'dart:convert';

enum IptvKind { movie, series, live }

/// What the user typed. It never leaves the secure storage of the device,
/// except in requests to this very server.
class IptvAccount {
  const IptvAccount({
    required this.server,
    required this.username,
    required this.password,
  });

  final Uri server;
  final String username;
  final String password;

  /// Accepts a server address, or the whole M3U link, which holds the codes.
  static IptvAccount? parse(String address, String username, String password) {
    String text = address.trim();
    if (text.isEmpty) return null;
    if (!text.contains('://')) text = 'http://$text';
    final Uri? uri = Uri.tryParse(text);
    if (uri == null ||
        uri.host.isEmpty ||
        (uri.scheme != 'http' && uri.scheme != 'https')) {
      return null;
    }
    final Map<String, String> query = uri.queryParameters;
    final String user = username.trim().isNotEmpty
        ? username.trim()
        : query['username'] ?? '';
    final String secret = password.trim().isNotEmpty
        ? password.trim()
        : query['password'] ?? '';
    if (user.isEmpty || secret.isEmpty) return null;
    return IptvAccount(
      server: Uri(
        scheme: uri.scheme,
        host: uri.host,
        port: uri.hasPort ? uri.port : null,
      ),
      username: user,
      password: secret,
    );
  }

  static IptvAccount? decode(String? saved) {
    if (saved == null || saved.isEmpty) return null;
    try {
      final Object? data = jsonDecode(saved);
      if (data is! Map) return null;
      return parse('${data['s']}', '${data['u']}', '${data['p']}');
    } on Object {
      return null;
    }
  }

  String encode() => jsonEncode(<String, String>{
    's': '$server',
    'u': username,
    'p': password,
  });

  String _path(String folder, String file) => server
      .replace(pathSegments: <String>[folder, username, password, file])
      .toString();

  String streamUrl(IptvKind kind, String id, String extension) =>
      switch (kind) {
        IptvKind.movie => _path('movie', '$id.$extension'),
        IptvKind.series => _path('series', '$id.$extension'),
        IptvKind.live => _path('live', '$id.m3u8'),
      };

  // Never shown by a log or an error.
  @override
  String toString() => 'IptvAccount';
}

class IptvCategory {
  const IptvCategory(this.id, this.name);
  final String id;
  final String name;
}

String _text(Object? value) => value == null ? '' : '$value'.trim();
double _number(Object? value) => value is num
    ? value.toDouble()
    : double.tryParse(_text(value).replaceAll(',', '.')) ?? 0;

/// "|FR| Dune (2021)" and "FR - Dune 4K" both become "Dune".
String cleanIptvTitle(String raw) {
  String title = raw
      .replaceFirst(
        RegExp(r'^\s*(?:[|\[(]\s*[A-Z]{2,5}\s*[|\])]|[A-Z]{2,3}\s*[-:|])\s*'),
        '',
      )
      .replaceAll(
        RegExp(
          r'\s*[\[(|]?\b(?:4K|UHD|FHD|HD|HEVC|H265|MULTI|VOSTFR|VFF?|VFQ)\b[\])|]?\s*$',
          caseSensitive: false,
        ),
        '',
      )
      .replaceFirst(RegExp(r'\s*[\[(](?:19|20)\d{2}[\])]\s*$'), '')
      .trim();
  if (title.isEmpty) title = raw.trim();
  return title;
}

class IptvItem {
  const IptvItem({
    required this.kind,
    required this.id,
    required this.name,
    required this.poster,
    required this.categoryId,
    this.extension = 'mp4',
    this.year = 0,
    this.rating = 0,
    this.plot = '',
  });

  final IptvKind kind;
  final String id;
  final String name;
  final String poster;
  final String categoryId;
  final String extension;
  final int year;
  final double rating;
  final String plot;

  String get title => kind == IptvKind.live ? name : cleanIptvTitle(name);
  String get mediaId => 'iptv:${kind.name}:$id';

  static IptvItem? fromJson(IptvKind kind, Object? data) {
    if (data is! Map) return null;
    final String id = _text(
      kind == IptvKind.series ? data['series_id'] : data['stream_id'],
    );
    final String name = _text(data['name'] ?? data['title']);
    if (id.isEmpty || name.isEmpty) return null;
    final String extension = _text(data['container_extension']);
    return IptvItem(
      kind: kind,
      id: id,
      name: name,
      poster: _text(data['stream_icon'] ?? data['cover']),
      categoryId: _text(data['category_id']),
      extension: extension.isEmpty ? 'mp4' : extension,
      year:
          int.tryParse(
            RegExp(r'(?:19|20)\d{2}')
                    .firstMatch(
                      '${_text(data['year'])} ${_text(data['releaseDate'])} '
                      '${_text(data['release_date'])} $name',
                    )
                    ?.group(0) ??
                '',
          ) ??
          0,
      rating: _number(data['rating']).clamp(0, 10).toDouble(),
      plot: _text(data['plot']),
    );
  }

  Map<String, Object> toJson() => <String, Object>{
    'kind': kind.name,
    if (kind == IptvKind.series) 'series_id': id else 'stream_id': id,
    'name': name,
    'stream_icon': poster,
    'category_id': categoryId,
    'container_extension': extension,
    'year': year,
    'rating': rating,
  };
}

class IptvEpisode {
  const IptvEpisode({
    required this.id,
    required this.season,
    required this.number,
    required this.title,
    required this.extension,
    required this.image,
  });

  final String id;
  final int season;
  final int number;
  final String title;
  final String extension;
  final String image;
}

class IptvDetails {
  const IptvDetails({
    this.plot = '',
    this.genre = '',
    this.cast = '',
    this.duration = '',
    this.episodes = const <IptvEpisode>[],
  });

  final String plot;
  final String genre;
  final String cast;
  final String duration;

  /// In order of broadcast.
  final List<IptvEpisode> episodes;

  List<int> get seasons =>
      <int>{for (final IptvEpisode e in episodes) e.season}.toList()..sort();

  static IptvDetails fromJson(Object? data) {
    if (data is! Map) return const IptvDetails();
    final Object? found = data['info'];
    final Map<dynamic, dynamic> info = found is Map
        ? found
        : const <String, Object>{};
    final List<IptvEpisode> episodes = <IptvEpisode>[];
    // A map of seasons, or a list of lists when they start at zero.
    final Object? seasons = data['episodes'];
    final Iterable<Object?> lists = seasons is Map
        ? seasons.values
        : seasons is List
        ? seasons
        : const <Object?>[];
    for (final Object? list in lists) {
      if (list is! List) continue;
      for (final Object? row in list) {
        if (row is! Map || _text(row['id']).isEmpty) continue;
        final Object? extra = row['info'];
        final int number = _number(row['episode_num']).round();
        final String raw = _text(row['title']);
        final String name = raw
            .replaceFirst(
              RegExp(
                r'^.*?\bS\d{1,2}\s*E\d{1,4}\b\s*[-:.]?\s*',
                caseSensitive: false,
              ),
              '',
            )
            .trim();
        episodes.add(
          IptvEpisode(
            id: _text(row['id']),
            season: _number(row['season']).round(),
            number: number,
            title: name.isEmpty ? 'Épisode $number' : name,
            extension: _text(row['container_extension']).isEmpty
                ? 'mp4'
                : _text(row['container_extension']),
            image: extra is Map ? _text(extra['movie_image']) : '',
          ),
        );
      }
    }
    episodes.sort(
      (IptvEpisode a, IptvEpisode b) => a.season != b.season
          ? a.season.compareTo(b.season)
          : a.number.compareTo(b.number),
    );
    return IptvDetails(
      plot: _text(info['plot'] ?? info['description']),
      genre: _text(info['genre']),
      cast: _text(info['cast'] ?? info['actors']),
      duration: _text(info['duration']),
      episodes: episodes,
    );
  }
}

/// Animes come from their own source, which is complete. Cartoons and animated
/// films stay: « Dessins animés » and « Animation » are not animes.
bool isAnimeCategory(String name) {
  final String plain = name
      .toLowerCase()
      .replaceAll(RegExp('[éèêë]'), 'e')
      .replaceAll(RegExp(r'dessins?\s+anim\w*|films?\s+d.?anim\w*'), ' ')
      .replaceAll(RegExp(r'anime\s*(?:&|et|/|-)?\s*(?:kids|enfants?)'), ' ');
  return RegExp(
    r'\banimes?\b|\bmangas?\b|\bjapanim\w*|\bcrunchyroll\b|\bwakanim\b',
  ).hasMatch(plain);
}

/// Always left out, whatever the settings.
bool isAdultCategory(String name) => RegExp(
  r'\bxxx\b|\badults?\b|\badultes?\b|\bporn\w*|\+\s*18|18\s*\+',
  caseSensitive: false,
).hasMatch(name);

/// Providers mix every country: what is in French comes first.
List<IptvCategory> usefulCategories(List<IptvCategory> all) {
  bool french(IptvCategory c) => RegExp(
    r'(?:^|[^a-z])(?:fr|vf|vff|france|french|fran[cç]ais\w*)(?:[^a-z]|$)',
    caseSensitive: false,
  ).hasMatch(c.name);
  final List<IptvCategory> kept = all
      .where((c) => !isAnimeCategory(c.name) && !isAdultCategory(c.name))
      .toList();
  return <IptvCategory>[
    ...kept.where(french),
    ...kept.where((c) => !french(c)),
  ];
}
