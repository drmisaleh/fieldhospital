import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/models/app_permissions.dart';
import '../../../../data/models/dictionary_word.dart';
import '../../../../data/services/database_service.dart';
import '../../auth/controllers/auth_controller.dart';
import '../../common/widgets/app_toast.dart';
import 'package:icrc_fieldhospital/data/services/live_feeds.dart';

/// The hospital's spellcheck dictionary: words every clinician's notes
/// accept, beyond the bundled English and clinical lists and what the
/// formulary and catalogs already teach it.
///
/// Anyone may read it; configuring the facility adds and removes words, and
/// shows which words several clinicians have each added to their own lists —
/// by count only, never by who — so the common ones can be shared.
class SharedDictionaryPanel extends StatefulWidget {
  const SharedDictionaryPanel({super.key, this.database});

  /// The database to use; the registered one when null.
  final DatabaseService? database;

  @override
  State<SharedDictionaryPanel> createState() => _SharedDictionaryPanelState();
}

class _SharedDictionaryPanelState extends State<SharedDictionaryPanel> {
  static const Color _accent = Color(0xFFDC2626);

  final _input = TextEditingController();
  late final DatabaseService _db =
      widget.database ?? Get.find<DatabaseService>();
  late final Stream<List<DictionaryWord>> _words =
      LiveFeeds.stream('Dictionary words', () => _db.getDictionaryWordsStream());
  Future<List<PopularWord>>? _popular;

  bool get _canEdit =>
      Get.isRegistered<AuthController>() &&
      Get.find<AuthController>().canAny([AppPermissions.configureFacility]);

  @override
  void initState() {
    super.initState();
    if (_canEdit) _popular = _db.getPopularPersonalWords();
  }

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  Future<void> _share(String raw) async {
    final word = DictionaryWord.normalize(raw);
    if (word == null) {
      AppToast.error(
        'Not one word',
        'A dictionary word is letters only, with at most an apostrophe inside: '
            'no spaces, digits or hyphens.',
      );
      return;
    }
    try {
      await _db.addDictionaryWord(word, scope: DictionaryScope.shared);
      _input.clear();
      if (mounted) {
        setState(() {
          _popular = _db.getPopularPersonalWords();
        });
      }
    } catch (e) {
      AppToast.error('Not added', '$e');
    }
  }

  Future<void> _remove(DictionaryWord word) async {
    try {
      await _db.removeDictionaryWord(word.id);
    } catch (e) {
      AppToast.error('Not removed', '$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final canEdit = _canEdit;
    return Container(
      key: const Key('shared-dictionary-panel'),
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(LucideIcons.spellCheck, size: 22, color: _accent),
              const SizedBox(width: 8),
              Text(
                'Spellcheck Dictionary',
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          const Text(
            'Words every clinician\'s notes accept. Drug names in the '
            'formulary, allergens and lab tests are known already; add what '
            'they miss — local brands, places, eponyms. Each clinician can '
            'also add words to their own list from a note.',
            style: TextStyle(fontSize: 13, color: Colors.grey),
          ),
          if (canEdit) ...[
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const Key('shared-dictionary-input'),
                    controller: _input,
                    decoration: const InputDecoration(
                      hintText: 'Add a word for everyone',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                    onSubmitted: _share,
                  ),
                ),
                const SizedBox(width: 8),
                ElevatedButton.icon(
                  key: const Key('shared-dictionary-add'),
                  icon: const Icon(LucideIcons.plus, size: 16),
                  label: const Text('Add', style: TextStyle(fontSize: 12)),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _accent,
                    foregroundColor: Colors.white,
                  ),
                  onPressed: () => _share(_input.text),
                ),
              ],
            ),
          ],
          const Divider(height: 32),
          StreamBuilder<List<DictionaryWord>>(
            stream: _words,
            builder: (context, snapshot) {
              final shared = [
                for (final w in snapshot.data ?? const <DictionaryWord>[])
                  if (w.scope == DictionaryScope.shared) w,
              ]..sort((a, b) => a.word.toLowerCase().compareTo(b.word.toLowerCase()));
              if (shared.isEmpty) {
                return const Text(
                  'No hospital words yet.',
                  style: TextStyle(
                    fontSize: 13,
                    color: Colors.grey,
                    fontStyle: FontStyle.italic,
                  ),
                );
              }
              return Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final w in shared)
                    InputChip(
                      key: Key('shared-dictionary-word-${w.word}'),
                      label: Text(w.word),
                      onDeleted: canEdit ? () => _remove(w) : null,
                      deleteButtonTooltipMessage: 'Remove "${w.word}"',
                    ),
                ],
              );
            },
          ),
          if (canEdit && _popular != null) ...[
            const SizedBox(height: 20),
            Text(
              'Added by several clinicians',
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 4),
            const Text(
              'Words at least two clinicians have each added to their own '
              'dictionary. Share one to stop it being flagged for everyone.',
              style: TextStyle(fontSize: 12, color: Colors.grey),
            ),
            const SizedBox(height: 8),
            FutureBuilder<List<PopularWord>>(
              future: _popular,
              builder: (context, snapshot) {
                final popular = snapshot.data ?? const <PopularWord>[];
                if (snapshot.connectionState != ConnectionState.done) {
                  return const LinearProgressIndicator();
                }
                if (popular.isEmpty) {
                  return const Text(
                    'None yet.',
                    style: TextStyle(
                      fontSize: 13,
                      color: Colors.grey,
                      fontStyle: FontStyle.italic,
                    ),
                  );
                }
                return Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final p in popular)
                      ActionChip(
                        key: Key('shared-dictionary-promote-${p.word}'),
                        avatar: const Icon(LucideIcons.plus, size: 14),
                        label: Text('${p.word} · ${p.users}'),
                        tooltip: 'Share "${p.word}" with everyone',
                        onPressed: () => _share(p.word),
                      ),
                  ],
                );
              },
            ),
          ],
        ],
      ),
    );
  }
}
