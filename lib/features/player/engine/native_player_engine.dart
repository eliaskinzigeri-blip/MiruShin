import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:video_player_avfoundation/video_player_avfoundation.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

import '../domain/player_models.dart';
import 'player_engine.dart';

const Duration _tick = Duration(milliseconds: 250);

/// AVPlayer waits by itself when the network is slow. Past this it will not
/// come back with the same link.
const Duration _stallLimit = Duration(seconds: 20);

/// AVPlayer, the player of iOS. It draws in its own layer, at the pace of the
/// screen, decodes in hardware and picks the best quality of an HLS stream.
///
/// It opens the original address: it has no use for the local proxy, and iOS
/// refuses plain HTTP.
class NativePlayerEngine extends PlayerEngine {
  NativePlayerEngine({
    double? initialAspectRatio,
    @visibleForTesting VideoPlayerPlatform? platform,
  }) : _platform = platform ?? _shared,
       _state = ValueNotifier<PlayerEngineState>(
         PlayerEngineState(aspectRatio: initialAspectRatio ?? 16 / 9),
       );

  // FVP replaces the default instance, so this one is created here.
  static final VideoPlayerPlatform _shared = AVFoundationVideoPlayer();
  static final Expando<Future<void>> _ready = Expando<Future<void>>();

  /// Whether AVPlayer can try this source at all.
  static bool canPlay(String url, StreamType type) {
    final Uri? uri = Uri.tryParse(url);
    if (uri == null || uri.scheme != 'https' || type == StreamType.dash) {
      return false;
    }
    final String path = uri.path.toLowerCase();
    return !path.endsWith('.mkv') &&
        !path.endsWith('.webm') &&
        !path.endsWith('.avi') &&
        !path.endsWith('.mpd');
  }

  final VideoPlayerPlatform _platform;
  final ValueNotifier<PlayerEngineState> _state;
  StreamSubscription<VideoEvent>? _events;
  Timer? _timer;
  int? _id;
  int _generation = 0;
  bool _disposed = false;
  bool _wanted = false;
  bool _seeking = false;
  bool _settled = true;
  double _speed = 1;
  double _volume = 1;
  DateTime _progressAt = DateTime.now();
  DateTime _tickAt = DateTime.now();
  PlayerSource? _source;

  @override
  String get name => 'AVPlayer';
  @override
  ValueListenable<PlayerEngineState> get state => _state;
  @override
  void addListener(VoidCallback listener) => _state.addListener(listener);
  @override
  void removeListener(VoidCallback listener) => _state.removeListener(listener);
  @override
  bool get managesInitialPosition => true;
  @override
  bool get managesStartupPlaybackSpeed => true;
  @override
  bool get initialPositionSettled => _settled;
  @override
  String? get nativePlaybackUrl => _source?.url;
  @override
  Map<String, String> get nativePlaybackHeaders =>
      _source?.headers ?? const <String, String>{};

  @override
  Widget buildVideoSurface(BuildContext context) {
    final int? id = _id;
    return id == null || !value.isInitialized
        ? const SizedBox.shrink()
        : KeyedSubtree(
            key: ValueKey<int>(id),
            child: _platform.buildViewWithOptions(
              VideoViewOptions(playerId: id),
            ),
          );
  }

  void _set(PlayerEngineState next) {
    if (!_disposed) _state.value = next;
  }

  void _fail(String message) {
    _timer?.cancel();
    _set(
      value.copyWith(
        isPlaying: false,
        isBuffering: false,
        hasError: true,
        errorDescription: message,
      ),
    );
  }

  @override
  Future<void> open(
    PlayerSource source, {
    Duration? startAt,
    bool autoplay = true,
  }) async {
    if (_disposed) return;
    final int generation = ++_generation;
    await _close();
    bool current() => !_disposed && generation == _generation;
    if (!current()) return;
    _source = source;
    _wanted = false;
    final Duration start = startAt ?? Duration.zero;
    _settled = start == Duration.zero;
    _set(
      value.copyWith(
        position: start,
        isBuffering: true,
        isInitialized: false,
        isCompleted: false,
        hasVideoSurface: false,
        clearError: true,
      ),
    );
    await (_ready[_platform] ??= _platform.init());
    if (!current()) return;
    final int? id = await _platform.createWithOptions(
      VideoCreationOptions(
        dataSource: DataSource(
          sourceType: DataSourceType.network,
          uri: source.url,
          httpHeaders: source.headers,
        ),
        viewType: VideoViewType.platformView,
      ),
    );
    if (id == null) throw StateError('AVPlayer could not be created.');
    if (!current()) {
      await _platform.dispose(id);
      return;
    }
    _id = id;
    final Completer<void> opened = Completer<void>();
    opened.future.ignore();
    _events = _platform
        .videoEventsFor(id)
        .listen(
          (VideoEvent event) {
            if (current()) _onEvent(event, opened);
          },
          onError: (Object error) {
            if (!current()) return;
            final String message = _describe(error);
            if (!opened.isCompleted) {
              opened.completeError(StateError(message));
            } else {
              _fail(message);
            }
          },
        );
    await opened.future;
    if (!current()) return;
    await _platform.setVolume(id, _volume);
    if (start > Duration.zero) {
      await _platform.seekTo(id, start);
      if (!current()) return;
      _settled = true;
    }
    _set(
      value.copyWith(
        position: start,
        isInitialized: true,
        hasVideoSurface: true,
        isBuffering: false,
        playbackSpeed: _speed,
        volume: _volume,
      ),
    );
    _progressAt = _tickAt = DateTime.now();
    _timer = Timer.periodic(_tick, (_) => unawaited(_poll(generation)));
    if (autoplay) await play();
  }

  static String _describe(Object error) {
    final String text = error is FlutterError
        ? error.message
        : '${(error as dynamic)}';
    // Addresses are signed: they never leave this class.
    return text.replaceAll(RegExp(r'https?://\S+'), '');
  }

  void _onEvent(VideoEvent event, Completer<void> opened) {
    switch (event.eventType) {
      case VideoEventType.initialized:
        final Size size = event.size ?? Size.zero;
        _set(
          value.copyWith(
            duration: event.duration,
            videoSize: size,
            aspectRatio: size.width > 0 && size.height > 0
                ? size.width / size.height
                : null,
          ),
        );
        if (!opened.isCompleted) opened.complete();
      case VideoEventType.completed:
        _wanted = false;
        _set(
          value.copyWith(
            position: value.duration > Duration.zero ? value.duration : null,
            isPlaying: false,
            isBuffering: false,
            isCompleted: true,
          ),
        );
      case VideoEventType.bufferingStart:
        if (value.isInitialized) _set(value.copyWith(isBuffering: true));
      case VideoEventType.bufferingEnd:
        if (value.isInitialized && !_seeking) {
          _set(value.copyWith(isBuffering: false));
        }
      case VideoEventType.bufferingUpdate:
        _set(
          value.copyWith(
            buffered: <PlayerBufferedRange>[
              for (final DurationRange range
                  in event.buffered ?? const <DurationRange>[])
                PlayerBufferedRange(start: range.start, end: range.end),
            ],
          ),
        );
      case VideoEventType.isPlayingStateUpdate:
        final bool playing = event.isPlaying ?? false;
        // A call, headphones taken off or the lock screen can pause it.
        if (!playing && !_seeking) _wanted = false;
        if (playing) _progressAt = DateTime.now();
        if (value.isInitialized) _set(value.copyWith(isPlaying: playing));
      case VideoEventType.unknown:
        break;
    }
  }

  Future<void> _poll(int generation) async {
    final int? id = _id;
    if (id == null || _disposed || generation != _generation) return;
    final DateTime now = DateTime.now();
    // The app was suspended: the time spent away is not a stall.
    if (now.difference(_tickAt) > const Duration(seconds: 2)) _progressAt = now;
    _tickAt = now;
    if (_seeking || value.isCompleted) return;
    final Duration position;
    try {
      position = await _platform.getPosition(id);
    } on Object {
      return;
    }
    if (_disposed || generation != _generation || _seeking) return;
    if (position != value.position && !value.isCompleted) {
      _progressAt = now;
      _set(value.copyWith(position: position, isBuffering: false));
    } else if (_wanted && now.difference(_progressAt) > _stallLimit) {
      _fail('The connection timed out.');
    }
  }

  @override
  Future<void> play() async {
    final int? id = _id;
    if (id == null) return;
    _wanted = true;
    _progressAt = DateTime.now();
    await _platform.play(id);
    // A rate set before playing would start the video.
    await _platform.setPlaybackSpeed(id, _speed);
    _set(value.copyWith(isPlaying: true, isCompleted: false));
  }

  @override
  Future<void> pause() async {
    final int? id = _id;
    _wanted = false;
    if (id == null) return;
    await _platform.pause(id);
    _set(value.copyWith(isPlaying: false));
  }

  @override
  Future<void> seekTo(Duration position) async {
    final int? id = _id;
    if (id == null) return;
    final int generation = _generation;
    _seeking = true;
    _progressAt = DateTime.now();
    _set(
      value.copyWith(position: position, isBuffering: true, isCompleted: false),
    );
    try {
      await _platform.seekTo(id, position);
    } finally {
      if (generation == _generation) {
        _seeking = false;
        _progressAt = DateTime.now();
        _set(value.copyWith(isBuffering: false));
      }
    }
    // Reaching the end stops the player.
    if (generation == _generation && _wanted) await _platform.play(id);
  }

  @override
  Future<void> setPlaybackSpeed(double speed) async {
    _speed = speed;
    _set(value.copyWith(playbackSpeed: speed));
    final int? id = _id;
    if (id != null && _wanted) await _platform.setPlaybackSpeed(id, speed);
  }

  @override
  Future<void> setVolume(double volume) async {
    _volume = volume.clamp(0, 1).toDouble();
    _set(value.copyWith(volume: _volume));
    final int? id = _id;
    if (id != null) await _platform.setVolume(id, _volume);
  }

  Future<void> _close() async {
    _timer?.cancel();
    _timer = null;
    final StreamSubscription<VideoEvent>? events = _events;
    _events = null;
    final int? id = _id;
    _id = null;
    if (events != null) unawaited(events.cancel());
    if (id != null) {
      try {
        await _platform.dispose(id);
      } on Object {
        // Already released by the system.
      }
    }
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _generation++;
    await _close();
  }
}
