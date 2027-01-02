import 'package:flutter/foundation.dart';

/// Choices of this fork, kept behind one build flag so that the upstream tests
/// still describe the original behaviour and merges stay small.
///
/// flutter build ios --dart-define=MIRUSHIN_PERSO=true
abstract final class PersoBuild {
  static const bool _flag = bool.fromEnvironment('MIRUSHIN_PERSO');

  @visibleForTesting
  static bool? debugOverride;

  static bool get enabled => debugOverride ?? _flag;

  /// One catalog, AniList, without any switch.
  static bool get singleCatalog => enabled;

  /// The screen never locks while the app is in the foreground.
  static bool get keepAwake => enabled;

  /// One row per work in the source list, then the choice of the season.
  static bool get groupSeasons => enabled;

  /// AVPlayer first on iOS, mpv as a spare.
  static bool get nativePlayer => enabled;

  /// Films, series and channels of the user's own IPTV subscription.
  static bool get iptv => enabled;

  /// Get the streams of the episode to continue before the tap.
  static bool get prepareNextEpisode => enabled;
}
