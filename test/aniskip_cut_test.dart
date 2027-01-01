import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mirushin/features/player/data/aniskip_client.dart';
import 'package:mirushin/features/player/domain/player_models.dart';

class _Server implements HttpClientAdapter {
  _Server(this.length);
  final double length;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    Map<String, Object> mark(String type, double start, double end) => {
      'skipType': type,
      'episodeLength': length,
      'interval': {'startTime': start, 'endTime': end},
    };
    return ResponseBody.fromString(
      jsonEncode({
        'found': true,
        'results': [mark('op', 148.5, 238.5), mark('ed', 1265.5, 1355.5)],
      }),
      200,
      headers: {
        'content-type': ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

Future<SkipMarkers> _markers(double reported, int measured) =>
    AniSkipClient(
      dio: Dio(BaseOptions(baseUrl: 'https://example.invalid'))
        ..httpClientAdapter = _Server(reported),
    ).getSkipMarkers(
      malId: 34572,
      episode: 166,
      episodeLength: Duration(milliseconds: measured),
    );

double _s(Duration? d) => d!.inMilliseconds / 1000;

void main() {
  test('the same video keeps its marks untouched', () async {
    final m = await _markers(1432, 1432100);
    expect(_s(m.openingStart), 148.5);
    expect(_s(m.openingEnd), 238.5);
  });

  test('a source without its first seconds gets moved marks', () async {
    // Black Clover 166. By its sound, the song runs from 141.7 to 231.7.
    final m = await _markers(1437.1, 1432100);
    expect(_s(m.openingStart), closeTo(141.7, 2.5));
    expect(_s(m.openingEnd), closeTo(231.7, 2.5));
    expect(_s(m.openingEnd), lessThanOrEqualTo(232));
    expect(m.hasEnding, isTrue);
  });

  test('another cut is left alone', () async {
    final m = await _markers(1470, 1432100);
    expect(m.hasOpening, isFalse);
    expect(m.hasEnding, isFalse);
  });
}
