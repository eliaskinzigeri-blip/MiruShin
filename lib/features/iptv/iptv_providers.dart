import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/security/app_secure_storage.dart';
import 'iptv_client.dart';
import 'iptv_models.dart';

final iptvStorageProvider = Provider<AppSecureStorage>(
  (Ref ref) => const AppSecureStorage(),
);

/// Replaced by the tests.
final iptvClientBuilderProvider =
    Provider<IptvClient Function(IptvAccount account)>(
      (Ref ref) => IptvClient.new,
    );

final iptvAccountProvider = AsyncNotifierProvider<IptvAccounts, IptvAccount?>(
  IptvAccounts.new,
);

class IptvAccounts extends AsyncNotifier<IptvAccount?> {
  @override
  Future<IptvAccount?> build() async =>
      IptvAccount.decode(await ref.read(iptvStorageProvider).readIptvAccount());

  /// Saved only once the server has accepted the codes.
  Future<DateTime?> signIn(IptvAccount account) async {
    final DateTime? end = await ref
        .read(iptvClientBuilderProvider)(account)
        .signIn();
    await ref.read(iptvStorageProvider).writeIptvAccount(account.encode());
    state = AsyncData<IptvAccount?>(account);
    return end;
  }

  Future<void> signOut() async {
    await ref.read(iptvStorageProvider).writeIptvAccount(null);
    await ref.read(iptvRecentProvider.notifier).clear();
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    for (final String key in prefs.getKeys().toList()) {
      if (key.startsWith('perso.iptv.')) await prefs.remove(key);
    }
    ref.invalidate(iptvHiddenProvider);
    state = const AsyncData<IptvAccount?>(null);
  }
}

final iptvClientProvider = Provider<IptvClient?>((Ref ref) {
  final IptvAccount? account = ref.watch(iptvAccountProvider).value;
  return account == null ? null : ref.watch(iptvClientBuilderProvider)(account);
});

/// Categories without animes and adult content, those hidden by hand included.
final iptvAllCategoriesProvider =
    FutureProvider.family<List<IptvCategory>, IptvKind>((
      Ref ref,
      IptvKind kind,
    ) async {
      final IptvClient? client = ref.watch(iptvClientProvider);
      return client == null
          ? const <IptvCategory>[]
          : usefulCategories(await client.categories(kind));
    }, retry: (_, _) => null);

final iptvCategoriesProvider =
    FutureProvider.family<List<IptvCategory>, IptvKind>((
      Ref ref,
      IptvKind kind,
    ) async {
      final Set<String> hidden = ref.watch(iptvHiddenProvider);
      final List<IptvCategory> all = await ref.watch(
        iptvAllCategoriesProvider(kind).future,
      );
      return all
          .where((c) => !hidden.contains('${kind.name}:${c.id}'))
          .toList(growable: false);
    }, retry: (_, _) => null);

typedef IptvShelf = ({IptvKind kind, String category});

final iptvShelfProvider = FutureProvider.autoDispose
    .family<List<IptvItem>, IptvShelf>((Ref ref, IptvShelf shelf) async {
      final IptvClient? client = ref.watch(iptvClientProvider);
      if (client == null) return const <IptvItem>[];
      final List<IptvItem> items = await client.items(
        shelf.kind,
        category: shelf.category,
      );
      ref.keepAlive();
      return items;
    }, retry: (_, _) => null);

/// Everything that can be searched: nothing from a category left out.
final iptvSearchIndexProvider = FutureProvider.family<List<IptvItem>, IptvKind>(
  (Ref ref, IptvKind kind) async {
    final IptvClient? client = ref.watch(iptvClientProvider);
    if (client == null) return const <IptvItem>[];
    final Set<String> allowed = (await ref.watch(
      iptvCategoriesProvider(kind).future,
    )).map((c) => c.id).toSet();
    return (await client.items(
      kind,
    )).where((item) => allowed.contains(item.categoryId)).toList();
  },
  retry: (_, _) => null,
);

final iptvDetailsProvider = FutureProvider.autoDispose
    .family<IptvDetails, String>((Ref ref, String key) async {
      final IptvClient? client = ref.watch(iptvClientProvider);
      final List<String> parts = key.split(':');
      if (client == null) return const IptvDetails();
      return client.details(
        IptvItem(
          kind: IptvKind.values.byName(parts[1]),
          id: parts[2],
          name: '',
          poster: '',
          categoryId: '',
        ),
      );
    }, retry: (_, _) => null);

final iptvHiddenProvider = NotifierProvider<IptvHidden, Set<String>>(
  IptvHidden.new,
);

class IptvHidden extends Notifier<Set<String>> {
  static const String _key = 'perso.iptv.hidden';

  @override
  Set<String> build() {
    SharedPreferences.getInstance().then((SharedPreferences prefs) {
      final List<String>? saved = prefs.getStringList(_key);
      if (ref.mounted && saved != null && saved.isNotEmpty) {
        state = <String>{...state, ...saved};
      }
    }).ignore();
    return const <String>{};
  }

  Future<void> set(IptvKind kind, String category, {required bool hidden}) {
    final Set<String> next = <String>{...state};
    final String key = '${kind.name}:$category';
    hidden ? next.add(key) : next.remove(key);
    state = next;
    return SharedPreferences.getInstance().then(
      (SharedPreferences prefs) => prefs.setStringList(_key, next.toList()),
    );
  }
}

/// The last films and series opened, to go on with them.
final iptvRecentProvider = NotifierProvider<IptvRecent, List<IptvItem>>(
  IptvRecent.new,
);

class IptvRecent extends Notifier<List<IptvItem>> {
  static const String _key = 'perso.iptv.recent';

  @override
  List<IptvItem> build() {
    SharedPreferences.getInstance().then((SharedPreferences prefs) {
      if (!ref.mounted || state.isNotEmpty) return;
      state = <IptvItem>[
        for (final String row in prefs.getStringList(_key) ?? const <String>[])
          ?_read(row),
      ];
    }).ignore();
    return const <IptvItem>[];
  }

  static IptvItem? _read(String row) {
    try {
      final Map<String, dynamic> data = jsonDecode(row) as Map<String, dynamic>;
      return IptvItem.fromJson(
        IptvKind.values.byName(data['kind'] as String),
        data,
      );
    } on Object {
      return null;
    }
  }

  Future<void> add(IptvItem item) => _save(
    <IptvItem>[
      item,
      ...state.where((other) => other.mediaId != item.mediaId),
    ].take(20).toList(),
  );

  Future<void> remove(IptvItem item) =>
      _save(state.where((other) => other.mediaId != item.mediaId).toList());

  Future<void> clear() => _save(const <IptvItem>[]);

  Future<void> _save(List<IptvItem> items) async {
    state = items;
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_key, <String>[
      for (final IptvItem item in items) jsonEncode(item.toJson()),
    ]);
  }
}
