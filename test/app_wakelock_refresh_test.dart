import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mirushin/core/utils/app_wakelock.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
// ignore: depend_on_referenced_packages
import 'package:wakelock_plus_platform_interface/wakelock_plus_platform_interface.dart';

class _Lock extends WakelockPlusPlatformInterface {
  final List<bool> calls = [];
  @override
  bool get isMock => true;
  @override
  Future<void> toggle({required bool enable}) async => calls.add(enable);
  @override
  Future<bool> get enabled async => calls.lastOrNull ?? false;
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();

  test('the screen stays on without ever releasing the lock', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final native = <String>[];
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('mirushin/display'),
      (call) async {
        native.add(call.method);
        return null;
      },
    );
    final lock = _Lock();
    wakelockPlusPlatformInstance = lock;
    final owner = Object();

    // Nobody needs the screen: it may turn off.
    await AppWakelock.refresh();
    expect(lock.calls, isEmpty);

    await AppWakelock.acquire(owner);
    await AppWakelock.refresh();
    expect(lock.calls, [true, true]);
    expect(native, ['keepOn']);

    await AppWakelock.release(owner);
    expect(lock.calls.last, isFalse);
  });
}
