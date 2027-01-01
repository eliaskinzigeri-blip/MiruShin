import 'package:flutter/material.dart';

import '../../app/theme/app_spacing.dart';
import '../watch/domain/normalized_models.dart';

/// Whether the source on screen was picked by hand. Otherwise only the
/// language counts, and every episode gets the best source for it.
abstract final class StreamChoice {
  static bool exact = false;
}

/// « VF » for "[VF • AS] Ansembed" and "[VF2 • AS] VOE". Empty without a label.
String streamLanguage(String title) =>
    RegExp(
      r'^\[\s*(\p{L}+)',
      unicode: true,
    ).firstMatch(title.trim())?.group(1)?.toUpperCase() ??
    '';

/// The languages of an episode, in the order of the addon. Empty when one of
/// the sources does not say its language: they are then listed one by one.
List<String> streamLanguages(NormalizedStreamBundle bundle) {
  final Set<String> found = <String>{
    for (final NormalizedServer server in bundle.availableServers)
      streamLanguage(server.title),
  };
  return found.contains('') ? const <String>[] : found.toList(growable: false);
}

/// The best source in [language]: the addon lists the best image first.
NormalizedStreamBundle? bestInLanguage(
  NormalizedStreamBundle bundle,
  String language,
) {
  for (final NormalizedServer server in bundle.availableServers) {
    if (language.isNotEmpty && streamLanguage(server.title) == language) {
      return bundle.withServer(server);
    }
  }
  return null;
}

typedef LanguageChoice = ({String? language, bool exact});

/// VF or VOSTFR. Null when closed without an answer.
Future<LanguageChoice?> showStreamLanguageSheet(
  BuildContext context, {
  required List<String> available,
  required String last,
}) => showModalBottomSheet<LanguageChoice>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  useSafeArea: true,
  builder: (BuildContext context) {
    final List<String> languages = <String>[
      'VF',
      'VOSTFR',
      ...available.where((l) => l != 'VF' && l != 'VOSTFR'),
    ];
    final TextTheme text = Theme.of(context).textTheme;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.xl,
        0,
        AppSpacing.xl,
        AppSpacing.xl,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text('Dans quelle langue ?', style: text.titleLarge),
          const SizedBox(height: AppSpacing.lg),
          for (final String language in languages) ...<Widget>[
            Builder(
              builder: (BuildContext context) {
                final bool there = available.contains(language);
                final VoidCallback? pick = there
                    ? () => Navigator.of(
                        context,
                      ).pop((language: language, exact: false))
                    : null;
                final Widget label = Padding(
                  padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
                  child: Text(
                    there ? language : '$language · pas disponible',
                    style: text.titleMedium?.copyWith(color: null),
                  ),
                );
                final Key key = ValueKey<String>('language-$language');
                // The one used last stands out.
                return language == last || (last.isEmpty && language == 'VF')
                    ? FilledButton(key: key, onPressed: pick, child: label)
                    : FilledButton.tonal(
                        key: key,
                        onPressed: pick,
                        child: label,
                      );
              },
            ),
            const SizedBox(height: AppSpacing.sm),
          ],
          TextButton.icon(
            key: const ValueKey<String>('language-exact'),
            onPressed: () =>
                Navigator.of(context).pop((language: null, exact: true)),
            icon: const Icon(Icons.dns_rounded, size: 18),
            label: const Text('Choisir la source précise'),
          ),
        ],
      ),
    );
  },
);
