import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mirushin/core/perso_build.dart';
import 'package:mirushin/features/player/application/player_settings.dart';
import 'package:mirushin/features/player/domain/playback_attempt_plan.dart';
import 'package:mirushin/features/player/domain/playback_failure.dart';
import 'package:mirushin/features/player/domain/player_models.dart';
import 'package:mirushin/features/player/engine/native_player_engine.dart';
import 'package:mirushin/features/player/engine/player_engine.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

class _AvPlayer extends VideoPlayerPlatform {
  final events = StreamController<VideoEvent>.broadcast();
  final calls = <String>[];
  VideoCreationOptions? options;
  Duration position = Duration.zero;
  Object? failure;

  @override
  Future<void> init() async => calls.add('init');
  @override
  Future<int?> createWithOptions(VideoCreationOptions value) async {
    options = value;
    Timer.run(() {
      final error = failure;
      if (error != null) return events.addError(error);
      events.add(
        VideoEvent(
          eventType: VideoEventType.initialized,
          duration: const Duration(minutes: 24),
          size: const Size(1920, 1080),
        ),
      );
    });
    return 7;
  }

  @override
  Stream<VideoEvent> videoEventsFor(int playerId) => events.stream;
  @override
  Future<Duration> getPosition(int playerId) async => position;
  @override
  Future<void> seekTo(int playerId, Duration to) async {
    calls.add('seek ${to.inSeconds}');
    position = to;
  }

  @override
  Future<void> play(int playerId) async => calls.add('play');
  @override
  Future<void> pause(int playerId) async => calls.add('pause');
  @override
  Future<void> setPlaybackSpeed(int playerId, double speed) async =>
      calls.add('speed $speed');
  @override
  Future<void> setVolume(int playerId, double volume) async {}
  @override
  Future<void> dispose(int playerId) async => calls.add('dispose');
  @override
  Widget buildViewWithOptions(VideoViewOptions options) => const SizedBox();
}

const _source = PlayerSource(
  url: 'https://example.invalid/master.m3u8?t=secret',
  headers: {'Referer': 'https://example.invalid/'},
  streamType: StreamType.hls,
);

void main() {
  tearDown(() => PersoBuild.debugOverride = null);

  testWidgets('opens at the saved place, then plays', (tester) async {
    final av = _AvPlayer();
    final engine = NativePlayerEngine(platform: av);
    await engine.setPlaybackSpeed(1.5);
    unawaited(
      engine.open(
        _source,
        startAt: const Duration(minutes: 12),
        autoplay: false,
      ),
    );
    await tester.pump(const Duration(milliseconds: 10));
    expect(av.options!.dataSource.httpHeaders, _source.headers);
    expect(av.options!.viewType, VideoViewType.platformView);
    expect(av.calls, ['init', 'seek 720']);
    expect(engine.initialPositionSettled, isTrue);
    expect(engine.value.isInitialized, isTrue);
    expect(engine.value.isPlaying, isFalse);
    expect(engine.value.videoSize, const Size(1920, 1080));

    await engine.play();
    expect(av.calls.sublist(2), ['play', 'speed 1.5']);
    av.position = const Duration(minutes: 12, seconds: 3);
    await tester.pump(const Duration(milliseconds: 300));
    expect(engine.value.position, const Duration(minutes: 12, seconds: 3));

    // Changing the speed of a paused video must not start it.
    await engine.pause();
    av.calls.clear();
    await engine.setPlaybackSpeed(2);
    expect(av.calls, isEmpty);
    await engine.dispose();
    expect(av.calls, ['dispose']);
  });

  testWidgets('a refused link and a cut are reported without the address', (
    tester,
  ) async {
    final av = _AvPlayer()
      ..failure = PlatformException(
        code: 'VideoError',
        message:
            'Failed to load video: HTTP 403: Forbidden '
            'https://example.invalid/a?t=secret',
      );
    final engine = NativePlayerEngine(platform: av);
    Object? caught;
    unawaited(engine.open(_source).catchError((Object e) => caught = e));
    await tester.pump(const Duration(milliseconds: 10));
    expect('$caught', isNot(contains('secret')));
    expect(PlaybackFailure.classify(caught!), PlaybackFailure.expired);

    av.failure = null;
    unawaited(engine.open(_source));
    await tester.pump(const Duration(milliseconds: 10));
    av.events.addError(
      PlatformException(
        code: 'VideoError',
        message: 'Failed to load video: The network connection was lost.',
      ),
    );
    await tester.pump();
    expect(engine.value.hasError, isTrue);
    expect(
      PlaybackFailure.classify(engine.value.errorDescription!),
      PlaybackFailure.offline,
    );
    await engine.dispose();
  });

  testWidgets('the end, a pause by the system, and a new play', (tester) async {
    final av = _AvPlayer();
    final engine = NativePlayerEngine(platform: av);
    unawaited(engine.open(_source));
    await tester.pump(const Duration(milliseconds: 10));
    av.events.add(
      VideoEvent(
        eventType: VideoEventType.isPlayingStateUpdate,
        isPlaying: false,
      ),
    );
    await tester.pump();
    expect(engine.value.isPlaying, isFalse);
    expect(engine.value.hasError, isFalse);
    av.events.add(VideoEvent(eventType: VideoEventType.completed));
    await tester.pump();
    expect(engine.value.isCompleted, isTrue);
    expect(engine.value.position, const Duration(minutes: 24));
    await engine.seekTo(Duration.zero);
    expect(engine.value.isCompleted, isFalse);
    await engine.dispose();
  });

  test('AVPlayer comes first on iOS, MPV stays as a spare', () {
    List<String> plan(PlayerBackend preference, {bool native = true}) => [
      for (final a in buildPlaybackAttemptPlan(
        preference: preference,
        mpvAvailable: true,
        fvpAvailable: true,
        proxyEligible: true,
        directEligible: true,
        nativeAvailable: native,
        nativeFirst: true,
      ))
        '${a.backend.name} ${a.route.name}',
    ];
    expect(plan(PlayerBackend.auto).take(3), [
      'native direct',
      'mpv localProxy',
      'mpv direct',
    ]);
    expect(plan(PlayerBackend.auto, native: false).first, 'mpv localProxy');
    expect(plan(PlayerBackend.mpv).first, 'mpv localProxy');
  });

  test('sources that iOS cannot open go straight to MPV', () {
    bool can(String url, [StreamType type = StreamType.unknown]) =>
        NativePlayerEngine.canPlay(url, type);
    expect(can('https://a.invalid/v.mp4?t=1'), isTrue);
    expect(can('https://a.invalid/master.m3u8', StreamType.hls), isTrue);
    expect(can('http://127.0.0.1:80/v.mp4'), isFalse);
    expect(can('file:///v.mp4'), isFalse);
    expect(can('https://a.invalid/v.mkv'), isFalse);
    expect(can('https://a.invalid/v', StreamType.dash), isFalse);
  });

  test('an old choice of MPV gives way once, a new one stays', () async {
    PersoBuild.debugOverride = true;
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    SharedPreferences.setMockInitialValues({
      'mirushin.player.settings': '{"playerBackend":"mpv","playbackSpeed":1.5}',
    });
    Future<PlayerSettings> read([PlayerBackend? choose]) async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final settings = await container.read(playerSettingsProvider.future);
      if (choose != null) {
        await container
            .read(playerSettingsProvider.notifier)
            .setPlayerBackend(choose);
      }
      return settings;
    }

    final first = await read(PlayerBackend.mpv);
    expect(first.playerBackend, PlayerBackend.auto);
    expect(first.playbackSpeed, 1.5);
    expect((await read()).playerBackend, PlayerBackend.mpv);
  });
}
