import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mirushin/core/perso_build.dart';
import 'package:mirushin/features/addons/domain/legacy_js_models.dart';
import 'package:mirushin/features/catalog/application/catalog_mode.dart';
import 'package:mirushin/features/library/application/canonical_library_repository.dart';
import 'package:mirushin/features/library/data/canonical_library_database.dart';
import 'package:mirushin/features/player/application/playback_controller.dart';
import 'package:mirushin/features/player/domain/player_models.dart';
import 'package:mirushin/features/player/engine/player_engine.dart';
import 'package:mirushin/features/watch/domain/normalized_models.dart';
import 'package:mirushin/shared/models/media_item.dart';
import 'package:shared_preferences/shared_preferences.dart';

MediaServer _server(String name) => MediaServer(
  id: name,
  name: name,
  sourceName: 'VF',
  url: 'https://example.invalid/${Uri.encodeComponent(name)}.mp4',
  streamType: StreamType.mp4,
);

class _Engine extends PlayerEngine {
  _Engine(this.opened, this.dead);

  final List<(String, Duration?)> opened;
  final Set<String> dead;
  final _state = ValueNotifier(const PlayerEngineState());

  @override
  bool get managesStartupPlaybackSpeed => true;
  @override
  ValueListenable<PlayerEngineState> get state => _state;
  @override
  void addListener(VoidCallback listener) => _state.addListener(listener);
  @override
  void removeListener(VoidCallback listener) => _state.removeListener(listener);
  @override
  Widget buildVideoSurface(BuildContext context) => const SizedBox.shrink();
  @override
  Future<void> open(
    PlayerSource source, {
    Duration? startAt,
    bool autoplay = false,
  }) async {
    opened.add((Uri.decodeComponent(source.url.split('/').last), startAt));
    if (dead.any(source.url.contains)) throw StateError('HTTP 404');
    _state.value = _state.value.copyWith(
      isInitialized: true,
      position: startAt,
    );
  }

  @override
  Future<void> play() async =>
      _state.value = _state.value.copyWith(isPlaying: true);
  @override
  Future<void> pause() async =>
      _state.value = _state.value.copyWith(isPlaying: false);
  @override
  Future<void> seekTo(Duration position) async {}
  @override
  Future<void> setPlaybackSpeed(double speed) async {}
  @override
  Future<void> setVolume(double volume) async {}
  @override
  Future<void> dispose() async {}
}

Future<(List<(String, Duration?)>, PlaybackState)> _play(
  Set<String> dead,
) async {
  final opened = <(String, Duration?)>[];
  final database = CanonicalLibraryDatabase(NativeDatabase.memory());
  final container = ProviderContainer(
    overrides: [
      canonicalLibraryDatabaseProvider.overrideWithValue(database),
      playerEngineBuilderProvider.overrideWithValue(
        ({
          double? initialAspectRatio,
          required PlayerBackend backend,
          required bool youtubeEmbed,
        }) => _Engine(opened, dead),
      ),
    ],
  );
  final controller = container.read(playbackControllerProvider.notifier);
  await controller.load(
    MediaPlaybackItem(
      id: 'anilist:10',
      title: 'Test',
      mediaType: MediaType.anime,
      ignoreProgress: true,
      startPosition: const Duration(seconds: 82),
      servers: [
        _server('[VF] VOE'),
        _server('[VOSTFR] VOE'),
        _server('[VF] Uqload'),
      ],
    ),
  );
  await Future<void>.delayed(const Duration(milliseconds: 300));
  final state = container.read(playbackControllerProvider);
  await controller.stop();
  container.dispose();
  await database.close();
  return (opened, state);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(
    () => SharedPreferences.setMockInitialValues({
      'catalog.mode': 'tmdb',
      'mirushin.player.settings': '{"seekPreviewsEnabled":false}',
    }),
  );
  tearDown(() => PersoBuild.debugOverride = null);

  test('this build keeps AniList whatever was chosen before', () async {
    PersoBuild.debugOverride = true;
    final container = ProviderContainer();
    addTearDown(container.dispose);
    expect(container.read(catalogModeProvider), CatalogMode.anilist);
    await container
        .read(catalogModeProvider.notifier)
        .setMode(CatalogMode.tmdb);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(container.read(catalogModeProvider), CatalogMode.anilist);
  });

  test('a dead server gives way to the next one of the same dub', () async {
    final (opened, state) = await _play({'VF%5D%20VOE'});
    expect(opened.map((o) => o.$1), ['[VF] VOE.mp4', '[VF] Uqload.mp4']);
    expect(opened.last.$2, const Duration(seconds: 82));
    expect(state.server?.name, '[VF] Uqload');
    expect(state.error, isNull);
  });

  test('a stream lost while playing goes on where it was', () async {
    for (final (refreshed, cut) in [
      (true, false),
      (false, false),
      (true, true),
    ]) {
      final opened = <(String, Duration?)>[];
      final engines = <_Engine>[];
      final dead = <String>{};
      var refreshes = 0;
      final database = CanonicalLibraryDatabase(NativeDatabase.memory());
      final container = ProviderContainer(
        overrides: [
          canonicalLibraryDatabaseProvider.overrideWithValue(database),
          playerEngineBuilderProvider.overrideWithValue(({
            double? initialAspectRatio,
            required PlayerBackend backend,
            required bool youtubeEmbed,
          }) {
            final engine = _Engine(opened, dead);
            engines.add(engine);
            return engine;
          }),
        ],
      );
      final servers = [_server('[VF] VOE'), _server('[VF] Uqload')];
      await container
          .read(playbackControllerProvider.notifier)
          .load(
            MediaPlaybackItem(
              id: 'anilist:10',
              title: 'Test',
              mediaType: MediaType.anime,
              servers: servers,
              refreshStreams: (_) async {
                refreshes++;
                if (!refreshed || (cut && dead.isNotEmpty)) {
                  throw StateError('offline');
                }
                final fresh = [
                  for (final server in servers)
                    NormalizedServer(
                      id: server.id,
                      title: server.name,
                      streamUrl: '${server.url}?neuf=1',
                    ),
                ];
                return NormalizedStreamBundle(
                  addonId: 'vf',
                  episode: const LegacyJsEpisode(
                    number: 1,
                    href: '1',
                    title: '1',
                    image: '',
                    description: '',
                    duration: '',
                  ),
                  selectedServer: fresh.first,
                  availableServers: fresh,
                );
              },
            ),
          );
      PlayerEngineState at(Duration position, {String? error}) =>
          engines.last._state.value.copyWith(
            isInitialized: true,
            hasVideoSurface: true,
            duration: const Duration(minutes: 24),
            position: position,
            hasError: error != null,
            errorDescription: error,
          );
      engines.last._state.value = at(const Duration(minutes: 12));
      await Future<void>.delayed(const Duration(milliseconds: 1200));
      if (!refreshed) dead.add('VOE');
      if (cut) dead.add('VF');
      // mpv reports the error with a position that is already back to zero.
      engines.last._state.value = at(Duration.zero, error: 'HTTP 403');
      await Future<void>.delayed(const Duration(milliseconds: 800));

      if (cut) {
        // No connection at all: it waits instead of stopping on an error.
        final waiting = container.read(playbackControllerProvider);
        expect(waiting.error, isNull);
        expect(waiting.loading, isTrue);
        dead.clear();
        await Future<void>.delayed(const Duration(seconds: 3));
        expect(container.read(playbackControllerProvider).error, isNull);
      }
      expect(refreshes, cut ? 2 : 1);
      expect(
        opened.last.$1,
        cut
            ? '[VF] Uqload.mp4?neuf=1' // The last one tried, with a new link.
            : refreshed
            ? '[VF] VOE.mp4?neuf=1'
            : '[VF] Uqload.mp4',
        reason: 'refreshed: $refreshed',
      );
      expect(opened.last.$2, const Duration(minutes: 12));
      await container.read(playbackControllerProvider.notifier).stop();
      container.dispose();
      await database.close();
    }
  });

  test('it never moves from VF to VOSTFR, and reports the error', () async {
    final (opened, state) = await _play({'%5BVF%5D'});
    expect(opened.any((o) => o.$1.contains('VOSTFR')), isFalse);
    expect(opened.any((o) => o.$1.contains('Uqload')), isTrue);
    expect(state.error, isNotNull);
  });

  test('spare servers keep the order of the addon', () {
    final servers = [
      _server('[VF • AS] VOE'),
      _server('[VF • AS] Ansembed'),
      _server('[VF2 • AS] VOE'),
      _server('[VOSTFR • AS] VOE'),
    ];
    expect(nextSpareServer(servers, servers[0], {})?.id, servers[1].id);
    expect(
      nextSpareServer(servers, servers[1], {servers[0].id})?.id,
      servers[2].id,
    );
    expect(nextSpareServer(servers, servers[3], {}), isNull);
  });
}
