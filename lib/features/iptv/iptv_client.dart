import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import 'iptv_models.dart';

/// Said in plain words. Never holds an address, which would hold the codes.
class IptvException implements Exception {
  const IptvException(this.message);
  final String message;
  @override
  String toString() => message;
}

List<IptvItem> _parseItems((IptvKind, String) input) {
  final Object? data = jsonDecode(input.$2);
  return <IptvItem>[
    if (data is List)
      for (final Object? row in data) ?IptvItem.fromJson(input.$1, row),
  ];
}

/// The Xtream API, spoken by most servers.
class IptvClient {
  IptvClient(this.account, {Dio? dio})
    : _dio =
          dio ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 15),
              receiveTimeout: const Duration(seconds: 60),
            ),
          );

  final IptvAccount account;
  final Dio _dio;

  Future<String> _ask([Map<String, String> query = const {}]) async {
    try {
      final Response<String> response = await _dio.getUri<String>(
        account.server.replace(
          path: '/player_api.php',
          queryParameters: <String, String>{
            'username': account.username,
            'password': account.password,
            ...query,
          },
        ),
        options: Options(responseType: ResponseType.plain),
      );
      return response.data ?? '';
    } on DioException catch (error) {
      final int? status = error.response?.statusCode;
      throw IptvException(switch (status) {
        401 || 403 => 'Le serveur refuse ces codes.',
        404 => 'Ce serveur ne répond pas au format Xtream.',
        final int code => 'Le serveur est en panne (erreur $code).',
        null => 'Serveur injoignable. Vérifie l\'adresse et ta connexion.',
      });
    }
  }

  static Object? _decode(String text) {
    try {
      return jsonDecode(text);
    } on FormatException {
      throw const IptvException('Ce serveur ne répond pas au format Xtream.');
    }
  }

  /// Checks the codes. Returns the last day of the subscription, if known.
  Future<DateTime?> signIn() async {
    final Object? data = _decode(await _ask());
    final Object? user = data is Map ? data['user_info'] : null;
    if (user is! Map) {
      throw const IptvException('Ce serveur ne répond pas au format Xtream.');
    }
    if ('${user['auth']}' != '1') {
      throw const IptvException('Identifiant ou mot de passe incorrect.');
    }
    final String status = '${user['status'] ?? 'Active'}'.toLowerCase();
    if (status != 'active' && status != 'trial') {
      throw IptvException(
        status == 'expired'
            ? 'Cet abonnement a expiré.'
            : 'Cet abonnement n\'est pas actif.',
      );
    }
    final int? end = int.tryParse('${user['exp_date'] ?? ''}');
    return end == null || end <= 0
        ? null
        : DateTime.fromMillisecondsSinceEpoch(end * 1000);
  }

  Future<List<IptvCategory>> categories(IptvKind kind) async {
    final Object? data = _decode(
      await _ask({
        'action': switch (kind) {
          IptvKind.movie => 'get_vod_categories',
          IptvKind.series => 'get_series_categories',
          IptvKind.live => 'get_live_categories',
        },
      }),
    );
    return <IptvCategory>[
      if (data is List)
        for (final Object? row in data)
          if (row is Map && '${row['category_name'] ?? ''}'.trim().isNotEmpty)
            IptvCategory(
              '${row['category_id']}',
              '${row['category_name']}'.trim(),
            ),
    ];
  }

  /// Without a category, the whole list: it can hold tens of thousands of
  /// rows, so it is read away from the screen.
  Future<List<IptvItem>> items(IptvKind kind, {String? category}) async {
    final String text = await _ask({
      'action': switch (kind) {
        IptvKind.movie => 'get_vod_streams',
        IptvKind.series => 'get_series',
        IptvKind.live => 'get_live_streams',
      },
      'category_id': ?category,
    });
    try {
      return text.length < 200000
          ? _parseItems((kind, text))
          : await compute(_parseItems, (kind, text));
    } on FormatException {
      throw const IptvException('Le serveur a renvoyé une liste illisible.');
    }
  }

  Future<IptvDetails> details(IptvItem item) async => IptvDetails.fromJson(
    _decode(
      await _ask(
        item.kind == IptvKind.series
            ? {'action': 'get_series_info', 'series_id': item.id}
            : {'action': 'get_vod_info', 'vod_id': item.id},
      ),
    ),
  );
}
