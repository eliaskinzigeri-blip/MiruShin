import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mirushin/app/theme/app_theme.dart';
import 'package:mirushin/features/downloads/application/downloads_provider.dart';
import 'package:mirushin/features/downloads/domain/download_models.dart';
import 'package:mirushin/features/library/application/local_library_provider.dart';
import 'package:mirushin/features/library/presentation/library_page.dart';
import 'package:mirushin/features/source_titles/source_title.dart';
import 'package:mirushin/features/tracking/application/tracker_library_provider.dart';
import 'package:mirushin/shared/models/library_item.dart';
import 'package:mirushin/shared/models/media_item.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/library_test_labels.dart';

class _Library extends LocalLibraryController {
  @override
  List<LibraryItem> build() => [
    LibraryItem(
      id: 'x',
      mediaItem: MediaItem(
        id: sourceTitleId('Titre Rare', reading: false),
        title: 'Titre Rare',
        originalTitle: '',
        overview: '',
        type: MediaType.anime,
        year: 0,
        posterUrl: '',
        backdropUrl: '',
        rating: 0,
        genres: const [],
        sourceProvider: 'VF',
        externalIds: const {sourceTitleRatingKey: 'teen'},
        statusLabel: '',
      ),
      status: LibraryStatus.watching,
      progress: 0,
      addedAt: DateTime.utc(2027),
      updatedAt: DateTime.utc(2027),
      trackingSyncState: '',
    ),
  ];
}

class _Downloads extends DownloadController {
  @override
  List<DownloadedEpisode> build() => [];
}

void main() {
  testWidgets('a saved title absent from AniList is in the library', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({'catalog.mode': 'anilist'});
    const empty = TrackerLocalAnimeLibrary(folders: [], pendingMutations: []);
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => const Scaffold(body: LibraryPage()),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          localLibraryProvider.overrideWith(_Library.new),
          downloadsProvider.overrideWith(_Downloads.new),
          trackerLocalAnimeLibraryProvider.overrideWith((_) async => empty),
          trackerLocalMangaLibraryProvider.overrideWith((_) async => empty),
        ],
        child: MaterialApp.router(
          theme: AppTheme.dark(),
          routerConfig: router,
          localizationsDelegates: const [LibraryTestLabels()],
        ),
      ),
    );
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Titre Rare'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('library-other-titles')));
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Titre Rare'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('library-other-titles')));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Titre Rare'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 30));
  });
}
