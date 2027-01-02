import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme/app_spacing.dart';
import '../../core/widgets/adaptive_page.dart';
import '../../core/widgets/catalog_search_field.dart';
import '../../core/widgets/page_heading.dart';
import '../../core/widgets/poster_image.dart';
import 'iptv_client.dart';
import 'iptv_models.dart';
import 'iptv_playback.dart';
import 'iptv_providers.dart';
import 'iptv_title_page.dart';

String iptvError(Object error) =>
    error is IptvException ? error.message : 'Une erreur est survenue.';

String _plain(String text) {
  const String from = 'àâäáãçéèêëíìîïñóòôöõúùûüýÿ';
  const String to = 'aaaaaceeeeiiiinooooouuuuyy';
  final StringBuffer out = StringBuffer();
  for (final String c in text.toLowerCase().split('')) {
    final int i = from.indexOf(c);
    out.write(i < 0 ? c : to[i]);
  }
  return '$out';
}

/// Every word must be there; titles that start with the words come first.
List<IptvItem> searchIptv(List<IptvItem> items, String query) {
  final List<String> words = _plain(
    query,
  ).split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  if (words.isEmpty) return const <IptvItem>[];
  final List<IptvItem> first = <IptvItem>[];
  final List<IptvItem> others = <IptvItem>[];
  for (final IptvItem item in items) {
    final String title = _plain(item.title);
    if (!words.every(title.contains)) continue;
    (title.startsWith(words.first) ? first : others).add(item);
  }
  return <IptvItem>[...first, ...others].take(120).toList();
}

void openIptv(BuildContext context, IptvItem item) {
  if (item.kind == IptvKind.live) {
    playIptv(context, item).ignore();
    return;
  }
  Navigator.of(
    context,
  ).push(MaterialPageRoute<void>(builder: (_) => IptvTitlePage(item: item)));
}

class IptvPage extends ConsumerWidget {
  const IptvPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<IptvAccount?> account = ref.watch(iptvAccountProvider);
    return AdaptivePage(
      child: account.isLoading
          ? const Center(child: CircularProgressIndicator())
          : account.value == null
          ? const _SignIn()
          : const _Browser(),
    );
  }
}

class _SignIn extends ConsumerStatefulWidget {
  const _SignIn();

  @override
  ConsumerState<_SignIn> createState() => _SignInState();
}

class _SignInState extends ConsumerState<_SignIn> {
  final TextEditingController _server = TextEditingController();
  final TextEditingController _user = TextEditingController();
  final TextEditingController _password = TextEditingController();
  bool _busy = false;
  bool _hidden = true;
  String? _error;

  @override
  void dispose() {
    _server.dispose();
    _user.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    final IptvAccount? account = IptvAccount.parse(
      _server.text,
      _user.text,
      _password.text,
    );
    if (account == null) {
      setState(
        () =>
            _error = 'Il manque l\'adresse, l\'identifiant ou le mot de passe.',
      );
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final ScaffoldMessengerState? messenger = ScaffoldMessenger.maybeOf(
      context,
    );
    try {
      final DateTime? end = await ref
          .read(iptvAccountProvider.notifier)
          .signIn(account);
      if (end != null) {
        messenger?.showSnackBar(
          SnackBar(
            content: Text(
              'Connecté. Abonnement valable jusqu\'au '
              '${end.day}/${end.month}/${end.year}.',
            ),
          ),
        );
      }
    } on Object catch (error) {
      if (mounted) setState(() => _error = iptvError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const PageHeading('Films & TV'),
        const SizedBox(height: AppSpacing.md),
        const Text(
          'Connecte ton abonnement IPTV. Tes codes restent sur cet appareil, '
          'dans son coffre sécurisé, et ne servent qu\'à ton serveur.',
        ),
        const SizedBox(height: AppSpacing.lg),
        TextField(
          key: const Key('iptv-server'),
          controller: _server,
          keyboardType: TextInputType.url,
          autocorrect: false,
          enableSuggestions: false,
          textInputAction: TextInputAction.next,
          decoration: const InputDecoration(
            labelText: 'Adresse du serveur, ou lien M3U complet',
            hintText: 'http://exemple.com:8080',
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        TextField(
          key: const Key('iptv-user'),
          controller: _user,
          autocorrect: false,
          enableSuggestions: false,
          textInputAction: TextInputAction.next,
          decoration: const InputDecoration(
            labelText: 'Identifiant',
            helperText: 'Laisse vide avec un lien M3U complet.',
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        TextField(
          key: const Key('iptv-password'),
          controller: _password,
          obscureText: _hidden,
          autocorrect: false,
          enableSuggestions: false,
          onSubmitted: (_) => _submit(),
          decoration: InputDecoration(
            labelText: 'Mot de passe',
            suffixIcon: IconButton(
              tooltip: _hidden ? 'Afficher' : 'Masquer',
              icon: Icon(
                _hidden
                    ? Icons.visibility_outlined
                    : Icons.visibility_off_outlined,
              ),
              onPressed: () => setState(() => _hidden = !_hidden),
            ),
          ),
        ),
        if (_error != null) ...<Widget>[
          const SizedBox(height: AppSpacing.md),
          Text(
            _error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ],
        const SizedBox(height: AppSpacing.lg),
        FilledButton(
          key: const Key('iptv-connect'),
          onPressed: _busy ? null : _submit,
          child: Text(_busy ? 'Connexion…' : 'Se connecter'),
        ),
        const SizedBox(height: AppSpacing.xxl),
      ],
    ),
  );
}

class _Browser extends ConsumerStatefulWidget {
  const _Browser();

  @override
  ConsumerState<_Browser> createState() => _BrowserState();
}

class _BrowserState extends ConsumerState<_Browser> {
  final TextEditingController _search = TextEditingController();
  final FocusNode _focus = FocusNode();
  Timer? _typing;
  IptvKind _kind = IptvKind.movie;
  String _query = '';

  @override
  void dispose() {
    _typing?.cancel();
    _search.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _signOut() async {
    final bool? sure = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialog) => AlertDialog(
        title: const Text('Se déconnecter ?'),
        content: const Text('Tes codes IPTV seront effacés de cet appareil.'),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('Se déconnecter'),
          ),
        ],
      ),
    );
    if (sure == true && mounted) {
      await ref.read(iptvAccountProvider.notifier).signOut();
    }
  }

  void _chooseCategories() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _CategoryChoice(kind: _kind),
    ).ignore();
  }

  @override
  Widget build(BuildContext context) {
    final AsyncValue<List<IptvCategory>> categories = ref.watch(
      iptvCategoriesProvider(_kind),
    );
    final List<IptvItem> recent = ref
        .watch(iptvRecentProvider)
        .where((item) => item.kind == _kind)
        .toList();
    return CustomScrollView(
      // Each tab starts from its top.
      key: ValueKey<IptvKind>(_kind),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      slivers: <Widget>[
        SliverToBoxAdapter(
          child: PageHeading(
            'Films & TV',
            action: PopupMenuButton<VoidCallback>(
              tooltip: 'Options',
              onSelected: (VoidCallback action) => action(),
              itemBuilder: (_) => <PopupMenuEntry<VoidCallback>>[
                PopupMenuItem<VoidCallback>(
                  value: _chooseCategories,
                  child: const Text('Choisir les catégories'),
                ),
                PopupMenuItem<VoidCallback>(
                  value: () {
                    ref.invalidate(iptvAllCategoriesProvider);
                    ref.invalidate(iptvShelfProvider);
                    ref.invalidate(iptvSearchIndexProvider);
                  },
                  child: const Text('Actualiser'),
                ),
                PopupMenuItem<VoidCallback>(
                  value: () => _signOut().ignore(),
                  child: const Text('Se déconnecter'),
                ),
              ],
            ),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
          sliver: SliverToBoxAdapter(
            child: SegmentedButton<IptvKind>(
              showSelectedIcon: false,
              segments: const <ButtonSegment<IptvKind>>[
                ButtonSegment<IptvKind>(
                  value: IptvKind.movie,
                  label: Text('Films'),
                ),
                ButtonSegment<IptvKind>(
                  value: IptvKind.series,
                  label: Text('Séries'),
                ),
                ButtonSegment<IptvKind>(
                  value: IptvKind.live,
                  label: Text('TV'),
                ),
              ],
              selected: <IptvKind>{_kind},
              onSelectionChanged: (Set<IptvKind> value) =>
                  setState(() => _kind = value.first),
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: CatalogSearchField(
            controller: _search,
            focusNode: _focus,
            hintText: 'Rechercher',
            onChanged: (String value) {
              _typing?.cancel();
              _typing = Timer(const Duration(milliseconds: 350), () {
                if (mounted) setState(() => _query = value.trim());
              });
            },
          ),
        ),
        const SliverToBoxAdapter(child: SizedBox(height: AppSpacing.lg)),
        if (_query.length >= 2)
          _SearchResults(kind: _kind, query: _query)
        else ...<Widget>[
          if (recent.isNotEmpty)
            SliverToBoxAdapter(
              child: _Shelf(title: 'Vus récemment', items: recent),
            ),
          ...categories.when(
            loading: () => const <Widget>[
              SliverToBoxAdapter(child: _Waiting()),
            ],
            error: (Object error, _) => <Widget>[
              SliverToBoxAdapter(
                child: _Failure(
                  error: error,
                  onRetry: () =>
                      ref.invalidate(iptvAllCategoriesProvider(_kind)),
                ),
              ),
            ],
            data: (List<IptvCategory> list) => <Widget>[
              if (list.isEmpty)
                const SliverToBoxAdapter(child: _Empty())
              else
                SliverList.builder(
                  itemCount: list.length,
                  itemBuilder: (_, int index) => _CategoryShelf(
                    key: ValueKey<String>('${_kind.name}:${list[index].id}'),
                    kind: _kind,
                    category: list[index],
                  ),
                ),
            ],
          ),
        ],
        const SliverToBoxAdapter(child: SizedBox(height: AppSpacing.xxl)),
      ],
    );
  }
}

class _Waiting extends StatelessWidget {
  const _Waiting();
  @override
  Widget build(BuildContext context) => const Padding(
    padding: EdgeInsets.all(AppSpacing.xxl),
    child: Center(child: CircularProgressIndicator()),
  );
}

class _Empty extends StatelessWidget {
  const _Empty();
  @override
  Widget build(BuildContext context) => const Padding(
    padding: EdgeInsets.all(AppSpacing.xxl),
    child: Center(child: Text('Rien à afficher ici.')),
  );
}

class _Failure extends StatelessWidget {
  const _Failure({required this.error, required this.onRetry});
  final Object error;
  final VoidCallback onRetry;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(AppSpacing.lg),
    child: Column(
      children: <Widget>[
        Text(iptvError(error), textAlign: TextAlign.center),
        TextButton(onPressed: onRetry, child: const Text('Réessayer')),
      ],
    ),
  );
}

class _SearchResults extends ConsumerWidget {
  const _SearchResults({required this.kind, required this.query});
  final IptvKind kind;
  final String query;

  @override
  Widget build(BuildContext context, WidgetRef ref) => ref
      .watch(iptvSearchIndexProvider(kind))
      .when(
        loading: () => const SliverToBoxAdapter(child: _Waiting()),
        error: (Object error, _) => SliverToBoxAdapter(
          child: _Failure(
            error: error,
            onRetry: () => ref.invalidate(iptvSearchIndexProvider(kind)),
          ),
        ),
        data: (List<IptvItem> all) {
          final List<IptvItem> found = searchIptv(all, query);
          return found.isEmpty
              ? const SliverToBoxAdapter(child: _Empty())
              : _Grid(items: found);
        },
      );
}

class _Grid extends StatelessWidget {
  const _Grid({required this.items});
  final List<IptvItem> items;

  @override
  Widget build(BuildContext context) => SliverGrid.builder(
    gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
      maxCrossAxisExtent: 130,
      mainAxisSpacing: AppSpacing.md,
      crossAxisSpacing: AppSpacing.md,
      childAspectRatio: items.first.kind == IptvKind.live ? .8 : .52,
    ),
    itemCount: items.length,
    itemBuilder: (_, int index) => IptvCard(item: items[index]),
  );
}

class _CategoryShelf extends ConsumerWidget {
  const _CategoryShelf({required this.kind, required this.category, super.key});
  final IptvKind kind;
  final IptvCategory category;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final IptvShelf shelf = (kind: kind, category: category.id);
    final AsyncValue<List<IptvItem>> items = ref.watch(
      iptvShelfProvider(shelf),
    );
    // The height stays the same while loading, so that rows out of sight are
    // not all asked for at once.
    return _Shelf(
      title: category.name,
      items: items.value?.take(30).toList(),
      error: items.hasError ? items.error : null,
      live: kind == IptvKind.live,
      onRetry: () => ref.invalidate(iptvShelfProvider(shelf)),
      onMore: () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => IptvCategoryPage(kind: kind, category: category),
        ),
      ),
    );
  }
}

class _Shelf extends StatelessWidget {
  const _Shelf({
    required this.title,
    required this.items,
    this.error,
    this.live = false,
    this.onRetry,
    this.onMore,
  });
  final String title;
  final List<IptvItem>? items;
  final Object? error;
  final bool live;
  final VoidCallback? onRetry;
  final VoidCallback? onMore;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: AppSpacing.lg),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        InkWell(
          onTap: onMore,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                if (onMore != null) const Icon(Icons.chevron_right_rounded),
              ],
            ),
          ),
        ),
        SizedBox(
          height: live ? 150 : 226,
          child: error != null
              ? _Failure(error: error!, onRetry: onRetry ?? () {})
              : items == null
              ? const Center(child: CircularProgressIndicator())
              : items!.isEmpty
              ? const Center(child: Text('Catégorie vide.'))
              : ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: items!.length,
                  separatorBuilder: (_, _) =>
                      const SizedBox(width: AppSpacing.md),
                  itemBuilder: (_, int index) => SizedBox(
                    width: 118,
                    child: IptvCard(item: items![index]),
                  ),
                ),
        ),
      ],
    ),
  );
}

class IptvCard extends StatelessWidget {
  const IptvCard({required this.item, super.key});
  final IptvItem item;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: item.title,
    excludeSemantics: true,
    child: InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: () => openIptv(context, item),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Expanded(
            child: IptvPoster(
              url: item.poster,
              live: item.kind == IptvKind.live,
            ),
          ),
          const SizedBox(height: 6),
          SizedBox(
            height: MediaQuery.textScalerOf(context).scale(13) * 2.6,
            child: Text(
              item.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 13, height: 1.25),
            ),
          ),
        ],
      ),
    ),
  );
}

class IptvPoster extends StatelessWidget {
  const IptvPoster({required this.url, this.live = false, super.key});
  final String url;
  final bool live;

  @override
  Widget build(BuildContext context) {
    final Widget empty = Center(
      child: Icon(live ? Icons.live_tv_rounded : Icons.movie_outlined),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: ColoredBox(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        child: !url.startsWith('http')
            ? empty
            : Padding(
                padding: EdgeInsets.all(live ? 10 : 0),
                child: PosterImage(
                  imageUrl: url,
                  fit: live ? BoxFit.contain : BoxFit.cover,
                  errorWidget: (_, _, _) => empty,
                ),
              ),
      ),
    );
  }
}

class IptvCategoryPage extends ConsumerWidget {
  const IptvCategoryPage({
    required this.kind,
    required this.category,
    super.key,
  });
  final IptvKind kind;
  final IptvCategory category;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final IptvShelf shelf = (kind: kind, category: category.id);
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: AdaptivePage(
          child: CustomScrollView(
            slivers: <Widget>[
              SliverToBoxAdapter(
                child: PageHeading(
                  category.name,
                  compact: true,
                  showBackIfPushed: true,
                ),
              ),
              const SliverToBoxAdapter(child: SizedBox(height: AppSpacing.md)),
              ref
                  .watch(iptvShelfProvider(shelf))
                  .when(
                    loading: () => const SliverToBoxAdapter(child: _Waiting()),
                    error: (Object error, _) => SliverToBoxAdapter(
                      child: _Failure(
                        error: error,
                        onRetry: () => ref.invalidate(iptvShelfProvider(shelf)),
                      ),
                    ),
                    data: (List<IptvItem> items) => items.isEmpty
                        ? const SliverToBoxAdapter(child: _Empty())
                        : _Grid(items: items),
                  ),
              const SliverToBoxAdapter(child: SizedBox(height: AppSpacing.xxl)),
            ],
          ),
        ),
      ),
    );
  }
}

class _CategoryChoice extends ConsumerWidget {
  const _CategoryChoice({required this.kind});
  final IptvKind kind;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final List<IptvCategory> all =
        ref.watch(iptvAllCategoriesProvider(kind)).value ??
        const <IptvCategory>[];
    final Set<String> hidden = ref.watch(iptvHiddenProvider);
    return Column(
      children: <Widget>[
        const Padding(
          padding: EdgeInsets.all(AppSpacing.lg),
          child: Text(
            'Décoche ce que tu ne veux pas voir. Les catégories d\'animes '
            'sont déjà retirées.',
          ),
        ),
        Expanded(
          child: ListView.builder(
            itemCount: all.length,
            itemBuilder: (_, int index) {
              final IptvCategory category = all[index];
              return CheckboxListTile(
                title: Text(category.name),
                value: !hidden.contains('${kind.name}:${category.id}'),
                onChanged: (bool? shown) => ref
                    .read(iptvHiddenProvider.notifier)
                    .set(kind, category.id, hidden: shown != true)
                    .ignore(),
              );
            },
          ),
        ),
      ],
    );
  }
}
