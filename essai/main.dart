import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:mirushin/features/player/domain/player_models.dart';
import 'package:mirushin/features/player/engine/native_player_engine.dart';
import 'package:mirushin/features/player/engine/player_engine.dart';

void main() => runApp(const MaterialApp(home: Essai()));

class Essai extends StatefulWidget {
  const Essai({super.key});
  @override
  State<Essai> createState() => _EssaiState();
}

class _EssaiState extends State<Essai> {
  NativePlayerEngine? engine;
  String label = '';
  @override
  void initState() {
    super.initState();
    unawaited(run());
  }

  Future<void> run() async {
    final list = jsonDecode(utf8.decode(base64Decode(const String.fromEnvironment('LIENS')))) as List;
    for (final Map<dynamic, dynamic> l in list.cast<Map<dynamic, dynamic>>()) {
      final e = NativePlayerEngine();
      final t = Stopwatch()..start();
      void log(String s) => debugPrint('ESSAI ${l['name']} | ${t.elapsed.inMilliseconds / 1000}s | $s | pos ${e.value.position.inMilliseconds / 1000} dur ${e.value.duration.inSeconds} ${e.value.videoSize} joue=${e.value.isPlaying} charge=${e.value.isBuffering} err=${e.value.errorDescription}');
      setState(() => engine = e);
      try {
        await e.open(PlayerSource(url: l['url'] as String, headers: Map<String, String>.from(l['headers'] as Map)), startAt: const Duration(minutes: 10), autoplay: false).timeout(const Duration(seconds: 40));
        log('ouvert');
        setState(() {});
        await e.play();
        await Future<void>.delayed(const Duration(seconds: 12));
        log('lecture 12s');
        await e.seekTo(const Duration(minutes: 15));
        log('saut');
        await Future<void>.delayed(const Duration(seconds: 8));
        log('après saut');
        await e.setPlaybackSpeed(1.5);
        await e.pause();
        final p = e.value.position;
        await Future<void>.delayed(const Duration(seconds: 2));
        log('pause tenue=${e.value.position == p}');
        await e.play();
        await Future<void>.delayed(const Duration(seconds: 4));
        log('x1.5');
      } on Object catch (error) {
        log('ECHEC $error');
      }
      setState(() => engine = null);
      await e.dispose();
    }
    debugPrint('ESSAI FIN');
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.black,
    body: Center(
      child: AspectRatio(
        aspectRatio: 16 / 9,
        child: engine == null
            ? const SizedBox()
            : ValueListenableBuilder<PlayerEngineState>(
                valueListenable: engine!.state,
                builder: (context, v, _) => Stack(
                  children: [
                    Positioned.fill(child: engine!.buildVideoSurface(context)),
                    Text('${v.position}', style: const TextStyle(color: Colors.yellow)),
                  ],
                ),
              ),
      ),
    ),
  );
}
