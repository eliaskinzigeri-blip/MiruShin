import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

class AppWakelock {
  AppWakelock._();

  static final Set<Object> _owners = Set<Object>.identity();
  static Future<void> _pendingOperation = Future<void>.value();

  static Future<void> acquire(Object owner) {
    _owners.add(owner);
    return _sync();
  }

  static Future<void> release(Object owner) {
    _owners.remove(owner);
    return _sync();
  }

  static Future<void> reassert() {
    if (_owners.isEmpty) return Future<void>.value();
    return _sync();
  }

  static const MethodChannel _display = MethodChannel('mirushin/display');

  /// Asks iOS again to keep the screen on, during a video that AVPlayer does
  /// not play. The lock is never released for it: after a long time without a
  /// touch, even an instant is enough for the system to dim the screen.
  static Future<void> refresh() {
    if (defaultTargetPlatform != TargetPlatform.iOS) return reassert();
    _pendingOperation = _pendingOperation.then((_) async {
      if (_owners.isEmpty) return;
      try {
        await WakelockPlus.enable();
        await _display.invokeMethod<void>('keepOn');
      } on Object {
        // The platform channel may be unavailable during app shutdown.
      }
    });
    return _pendingOperation;
  }

  static Future<void> _sync() {
    _pendingOperation = _pendingOperation.then((_) async {
      try {
        if (_owners.isEmpty) {
          await WakelockPlus.disable();
        } else {
          await WakelockPlus.enable();
        }
      } on Object {
        // The platform channel may be unavailable during app shutdown.
      }
    });
    return _pendingOperation;
  }
}
