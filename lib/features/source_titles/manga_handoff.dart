import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/app_routes.dart';
import '../../app/theme/app_spacing.dart';
import '../../core/constants/app_constants.dart';
import '../../shared/models/media_item.dart';
import '../addons/domain/legacy_js_parsers.dart';
import '../media_details/application/anilist_connections.dart';
import '../metadata/application/metadata_content_policy.dart';
import '../tracking/domain/anilist_connections.dart';
import '../watch/presentation/resume_title.dart';
import '../watch/presentation/watch_episode_tile.dart' show readTrackerProgress;
import 'anime_work.dart';
import 'manga_chapter.dart';
import 'series_seasons.dart';

final mangaUpdatesDioProvider = Provider<Dio>(
  (Ref ref) => Dio(
    BaseOptions(
      baseUrl: 'https://api.mangaupdates.com/v1',
      connectTimeout: const Duration(seconds: 10),
      receiveTimeout: const Duration(seconds: 10),
      headers: <String, String>{
        // Their rules ask every app to say what it is and where to write.
        'User-Agent':
            'MiruShinPerso/${AppConstants.appVersion.isEmpty ? '1' : AppConstants.appVersion} '
            '(+https://github.com/${AppConstants.releaseRepository})',
      },
    ),
  ),
);

typedef MangaEnd = ({String end, String url});

/// Asks MangaUpdates where each season stops. One title at a time, and every
/// answer is kept: a new season shows up within a day.
class MangaUpdates {
  MangaUpdates(this._dio, {DateTime Function()? now})
    : _now = now ?? DateTime.now;

  final Dio _dio;
  final DateTime Function() _now;
  static DateTime? _busyUntil;

  @visibleForTesting
  static void reset() => _busyUntil = null;

  Future<Map<String, dynamic>> _ask(String path, {Object? body}) async {
    final DateTime? busy = _busyUntil;
    if (busy != null && _now().isBefore(busy)) throw StateError('busy');
    try {
      final Response<dynamic> response = body == null
          ? await _dio.get<dynamic>(path)
          : await _dio.post<dynamic>(path, data: body);
      final Object? data = response.data;
      return data is Map<String, dynamic> ? data : <String, dynamic>{};
    } on DioException catch (error) {
      final int? status = error.response?.statusCode;
      if (status == 429 || status == 503) {
        final int wait =
            int.tryParse(error.response?.headers.value('retry-after') ?? '') ??
            60;
        _busyUntil = _now().add(Duration(seconds: wait.clamp(10, 3600)));
      }
      rethrow;
    }
  }

  Future<MangaEnd?> endOf(MediaItem manga) async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final String key = 'perso.mangaUpdates.${manga.id}';
    Map<String, dynamic> saved = <String, dynamic>{};
    try {
      saved = jsonDecode(prefs.getString(key) ?? '{}') as Map<String, dynamic>;
    } on Object {
      // Asked again below.
    }
    MangaEnd? result(Map<String, dynamic> value) {
      final Object? end = value['end'], url = value['url'];
      return end is String && end.isNotEmpty
          ? (end: end, url: url is String ? url : '')
          : null;
    }

    final int age = _now().millisecondsSinceEpoch - (saved['at'] as int? ?? 0);
    if (age >= 0 && age < const Duration(hours: 24).inMilliseconds) {
      return result(saved);
    }
    try {
      Map<String, dynamic>? found;
      final Object? known = saved['id'];
      if (known is int) {
        found = await _ask('/series/$known');
      } else {
        for (final int id in await _candidates(manga)) {
          final Map<String, dynamic> series = await _ask('/series/$id');
          found ??= series;
          if (_endIn(series).isNotEmpty) {
            found = series;
            break;
          }
        }
      }
      final Map<String, dynamic> value = <String, dynamic>{
        'at': _now().millisecondsSinceEpoch,
        if (found?['series_id'] is int && _endIn(found!).isNotEmpty)
          'id': found['series_id'],
        'end': found == null ? '' : _endIn(found),
        'url': found?['url'] ?? '',
      };
      await prefs.setString(key, jsonEncode(value));
      return result(value);
    } on Object catch (error) {
      debugPrint('[Scans] MangaUpdates: ${error.runtimeType}');
      return result(saved); // Better a little old than nothing.
    }
  }

  static String _endIn(Map<String, dynamic> series) {
    final Object? anime = series['anime'];
    final Object? end = anime is Map ? anime['end'] : null;
    return end is String ? end.trim() : '';
  }

  /// Entries with this exact title. The author in brackets and the year tell
  /// homonyms apart.
  Future<List<int>> _candidates(MediaItem manga) async {
    final List<String> names = <String>[
      manga.externalIds['anilist_title_romaji'] ?? '',
      manga.title,
      manga.originalTitle,
      ...manga.aliases,
    ].where((String name) => name.trim().isNotEmpty).toList();
    if (names.isEmpty) return const <int>[];
    final Map<String, dynamic> answer = await _ask(
      '/series/search',
      body: <String, Object>{'search': names.first, 'perpage': 10},
    );
    final List<int> exact = <int>[];
    for (final Object? row in answer['results'] as List? ?? const <Object?>[]) {
      if (row is! Map || row['record'] is! Map) continue;
      final Map<dynamic, dynamic> record = row['record'] as Map;
      final Object? id = record['series_id'];
      if (id is! int ||
          !const <String>{
            'Manga',
            'Manhwa',
            'Manhua',
          }.contains(record['type'])) {
        continue;
      }
      final int year = int.tryParse('${record['year'] ?? ''}') ?? 0;
      if (manga.year > 0 && year > 0 && (manga.year - year).abs() > 1) continue;
      final bool same = <Object?>[record['title'], row['hit_title']]
          .whereType<String>()
          .map(
            (String title) => title.replaceFirst(RegExp(r'\s*\([^)]*\)$'), ''),
          )
          .any(
            (String title) => names.any(
              (String name) => legacyJsTitleSimilarity(title, name) >= 0.95,
            ),
          );
      if (same) exact.add(id);
    }
    return exact.take(3).toList(growable: false);
  }
}

final mangaUpdatesProvider = Provider<MangaUpdates>(
  (Ref ref) => MangaUpdates(ref.watch(mangaUpdatesDioProvider)),
);

/// The manga to read after the last season available.
class MangaHandoff {
  const MangaHandoff({
    required this.manga,
    required this.end,
    required this.season,
    required this.url,
    this.corrected,
  });

  final MediaItem manga;
  final AnimeEnd end;
  final int season;
  final String url;

  /// Typed by the user. It holds for this season and this chapter only, so a
  /// new season starts again from what is known.
  final double? corrected;
  double get chapter => corrected ?? end.chapter;

  static String _key(MediaItem manga, int season, double chapter) =>
      'perso.scan.${manga.id}.$season.$chapter';

  Future<void> correct(double? value) async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final String key = _key(manga, season, end.chapter);
    if (value == null) {
      await prefs.remove(key);
    } else {
      await prefs.setDouble(key, value);
    }
  }
}

MediaItem? mangaOf(MediaItem anime, TitleConnections? connections) {
  final List<MediaItem> mangas = <MediaItem>[
    for (final Credit credit
        in connections?.sections[CreditSection.relations]?.items ??
            const <Credit>[])
      if (credit.media case final MediaItem media
          when media.isReading &&
              media.externalIds['anilist_format'] == 'MANGA' &&
              const <String>{'Source', 'Adaptation'}.contains(credit.role))
        media,
  ];
  double score(MediaItem manga) => legacyJsTitleSimilarity(
    manga.externalIds['anilist_title_romaji'] ?? manga.title,
    anime.externalIds['anilist_title_romaji'] ?? anime.title,
  );
  mangas.sort((a, b) => score(b).compareTo(score(a)));
  return mangas.firstOrNull;
}

/// [anime] is the first season. Null when nothing is certain.
Future<MangaHandoff?> findMangaHandoff(
  ProviderContainer container,
  MediaItem anime,
  SeriesResult work,
) async {
  final TitleKey? key = titleKeyFor(anime);
  if (!work.isMain || key == null) return null;
  try {
    final provider = titleConnectionsProvider(key);
    final MediaItem? manga = mangaOf(
      anime,
      await readOnce(
        container,
        provider,
        () => container.read(provider.future),
      ).timeout(const Duration(seconds: 15)),
    );
    if (manga == null ||
        !container.read(metadataContentPolicyProvider).allowsMedia(manga)) {
      return null;
    }
    final MangaEnd? known = await container
        .read(mangaUpdatesProvider)
        .endOf(manga);
    if (known == null) return null;
    final int season = writtenSeason(work.seasons.last);
    final AnimeEnd? end = animeEnd(
      known.end,
      season: season,
      seasons: work.seasons.length,
      title: work.title,
      year: anime.year,
    );
    if (end == null) return null;
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    return MangaHandoff(
      manga: manga,
      end: end,
      season: season,
      url: known.url,
      corrected: prefs.getDouble(MangaHandoff._key(manga, season, end.chapter)),
    );
  } on Object catch (error) {
    debugPrint('[Scans] handoff: ${error.runtimeType}');
    return null;
  }
}

/// The chapter to open on the next page of this manga, used once.
final Map<String, double> _starts = <String, double>{};

void rememberReadingStart(String mangaId, double chapter) =>
    _starts[mangaId] = chapter;
double? takeReadingStart(String mangaId) => _starts.remove(mangaId);

/// Never sends back someone who has already read further.
Future<double> _startFor(WidgetRef ref, MediaItem manga, double chapter) async {
  double read = 0;
  try {
    read = (await readTrackerProgress(ref, manga)).toDouble();
    if (!ref.context.mounted) return chapter;
    final choice = await readResumeChoice(ref, manga);
    if (choice != null && choice.number > 0) {
      final double local = choice.chapterFinished
          ? choice.number
          : choice.number - 1;
      if (local > read) read = local;
    }
  } on Object {
    // The chapter of the anime remains a good start.
  }
  return read >= chapter ? read.floorToDouble() + 1 : chapter;
}

Future<void> showMangaHandoff(
  BuildContext context,
  MangaHandoff handoff, {
  bool finished = false,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  useSafeArea: true,
  builder: (_) => _HandoffSheet(
    handoff: handoff,
    finished: finished,
    router: GoRouter.of(context),
  ),
);

class _HandoffSheet extends ConsumerStatefulWidget {
  const _HandoffSheet({
    required this.handoff,
    required this.finished,
    required this.router,
  });

  final MangaHandoff handoff;
  final bool finished;
  final GoRouter router;

  @override
  ConsumerState<_HandoffSheet> createState() => _HandoffSheetState();
}

class _HandoffSheetState extends ConsumerState<_HandoffSheet> {
  late double _chapter = widget.handoff.chapter;
  double? _further;
  bool _opening = false;

  MangaHandoff get handoff => widget.handoff;

  @override
  void initState() {
    super.initState();
    _startFor(ref, handoff.manga, _chapter).then((double start) {
      if (mounted && start > _chapter) setState(() => _further = start);
    }).ignore();
  }

  Future<void> _read(double chapter) async {
    if (_opening) return;
    setState(() => _opening = true);
    final double start = await _startFor(ref, handoff.manga, chapter);
    if (!mounted) return;
    Navigator.of(context).pop();
    rememberReadingStart(handoff.manga.id, start);
    widget.router
        .push(AppRoutes.watchPath(handoff.manga.id), extra: handoff.manga)
        .ignore();
  }

  Future<void> _correct() async {
    final TextEditingController field = TextEditingController(
      text: chapterLabel(_chapter),
    );
    final double? typed = await showDialog<double>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: const Text('Chapitre où reprendre'),
        content: TextField(
          controller: field,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(
              context,
            ).pop(double.tryParse(field.text.trim().replaceAll(',', '.'))),
            child: const Text('Enregistrer'),
          ),
        ],
      ),
    );
    if (typed == null || typed <= 0 || !mounted) return;
    await handoff.correct(typed == handoff.end.chapter ? null : typed);
    if (mounted) {
      setState(() {
        _chapter = typed;
        _further = null;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    final double? further = _further;
    final double? film = handoff.corrected == null
        ? handoff.end.afterFilm
        : null;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.xl,
        0,
        AppSpacing.xl,
        AppSpacing.xl,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            widget.finished
                ? 'La suite n\'est pas encore sortie'
                : 'La suite en scan',
            style: text.titleLarge,
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            further != null
                ? 'Tu as déjà lu plus loin que l\'anime.'
                : 'L\'histoire continue dans le manga '
                      '${handoff.manga.title}, au chapitre '
                      '${chapterLabel(_chapter)}.'
                      '${handoff.end.ongoing ? ' L\'anime est en cours : ce chapitre peut avoir un peu de retard.' : ''}',
            style: text.bodyMedium,
          ),
          const SizedBox(height: AppSpacing.lg),
          FilledButton.icon(
            key: const ValueKey<String>('scan-start'),
            onPressed: _opening ? null : () => _read(_chapter),
            icon: const Icon(Icons.menu_book_rounded),
            label: Text(
              'Lire le chapitre ${chapterLabel(further ?? _chapter)}',
            ),
          ),
          if (film != null && further == null) ...<Widget>[
            const SizedBox(height: AppSpacing.sm),
            OutlinedButton(
              onPressed: _opening ? null : () => _read(film),
              child: Text('J\'ai vu le film : chapitre ${chapterLabel(film)}'),
            ),
          ],
          TextButton(
            onPressed: _correct,
            child: const Text('Ce n\'est pas le bon chapitre'),
          ),
          TextButton(
            onPressed: () => launchUrl(
              Uri.parse(
                handoff.url.startsWith('https://')
                    ? handoff.url
                    : 'https://www.mangaupdates.com',
              ),
              mode: LaunchMode.externalApplication,
            ).ignore(),
            child: Text('Chapitres : MangaUpdates', style: text.labelSmall),
          ),
        ],
      ),
    );
  }
}
