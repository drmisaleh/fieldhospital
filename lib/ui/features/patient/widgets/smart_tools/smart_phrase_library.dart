import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../../data/models/app_permissions.dart';
import '../../../../../data/models/smart_tools/smart_link_token.dart';
import '../../../../../data/models/smart_tools/smart_phrase.dart';
import '../../../../../data/services/auth_service.dart';
import '../../../../../data/services/database_service.dart';
import '../../../auth/controllers/auth_controller.dart';

/// Which phrases the library lists.
enum SmartPhraseFilter { all, mine, shared, hospital }

/// The SmartPhrase library: every phrase a clinician can see, to search,
/// write, edit, share, copy and — for whoever configures the facility —
/// add to the hospital's own.
///
/// One widget for the three places phrases are managed: the composer's
/// "Manage Phrases..." dialog, "My SmartPhrases" on the profile page, and
/// the hospital library in Settings.
///
/// Who may do what follows 20261003100000_smart_phrases_can_be_shared:
/// a clinician edits, shares and deletes their own phrases; anyone copies a
/// hospital or shared phrase into their own list; configuring the facility
/// edits the hospital's phrases and adds any phrase to them.
class SmartPhraseLibrary extends StatefulWidget {
  const SmartPhraseLibrary({
    super.key,
    this.database,
    this.currentUserId,
    this.canManageHospital,
    this.onInsert,
    this.initialFilter = SmartPhraseFilter.all,
    this.newIsHospital = false,
  });

  /// The database to use; the registered one when null, and the built-in
  /// catalog when there is none.
  final DatabaseService? database;

  /// The clinician reading; the signed-in one when null.
  final String? currentUserId;

  /// Whether the reader edits the hospital's phrases; from their
  /// permissions when null.
  final bool? canManageHospital;

  /// Offers an Insert button on each phrase when set.
  final ValueChanged<SmartPhrase>? onInsert;

  final SmartPhraseFilter initialFilter;

  /// Whether "New Phrase" writes a hospital phrase rather than the
  /// reader's own. Only honoured when they may manage the hospital's.
  final bool newIsHospital;

  @override
  State<SmartPhraseLibrary> createState() => _SmartPhraseLibraryState();
}

class _SmartPhraseLibraryState extends State<SmartPhraseLibrary> {
  late final DatabaseService? _db =
      widget.database ??
      (Get.isRegistered<DatabaseService>()
          ? Get.find<DatabaseService>()
          : null);
  late final Stream<List<SmartPhrase>> _phrases =
      _db?.getSmartPhrasesStream() ?? Stream.value(SmartPhraseCatalog.defaults);
  final TextEditingController _search = TextEditingController();
  late SmartPhraseFilter _filter = widget.initialFilter;

  /// The last list the stream gave, for the editor's duplicate-code check.
  List<SmartPhrase> _latest = const [];

  String? get _uid =>
      widget.currentUserId ??
      (Get.isRegistered<AuthService>()
          ? Get.find<AuthService>().currentUser?.uid
          : null);

  bool get _canManageHospital =>
      widget.canManageHospital ??
      (Get.isRegistered<AuthController>() &&
          Get.find<AuthController>().canAny([
            AppPermissions.configureFacility,
          ]));

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(
      context,
    )?.showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _openEditor({
    SmartPhrase? editing,
    SmartPhrase? template,
    required bool hospital,
    String? heading,
  }) async {
    final saved = await showDialog<SmartPhrase>(
      context: context,
      barrierDismissible: false,
      builder: (_) => SmartPhraseEditorDialog(
        phrase: editing,
        template: template,
        hospital: hospital,
        heading: heading,
        existing: _latest,
        currentUserId: _uid,
        database: _db,
      ),
    );
    if (saved != null) {
      _toast(
        editing != null ? 'Saved ${saved.trigger}' : 'Added ${saved.trigger}',
      );
    }
  }

  void _newPhrase() =>
      _openEditor(hospital: widget.newIsHospital && _canManageHospital);

  void _copyToMine(SmartPhrase phrase) => _openEditor(
    template: _templateFrom(phrase, hospital: false),
    hospital: false,
    heading: 'Copy to My Phrases',
  );

  void _addToHospital(SmartPhrase phrase) => _openEditor(
    template: _templateFrom(phrase, hospital: true),
    hospital: true,
    heading: 'Add to Hospital Library',
  );

  SmartPhrase _templateFrom(SmartPhrase phrase, {required bool hospital}) =>
      SmartPhrase(
        id: '',
        code: phrase.code,
        title: phrase.title,
        content: phrase.content,
        category: phrase.category,
        description: phrase.description,
        isSystem: hospital,
      );

  Future<void> _setShared(SmartPhrase phrase, bool shared) async {
    final db = _db;
    if (db == null) return;
    try {
      await db.updateSmartPhrase(phrase.copyWith(shared: shared));
      _toast(
        shared
            ? '${phrase.trigger} is shared with everyone'
            : '${phrase.trigger} is yours only again',
      );
    } catch (e) {
      _toast(_errorText(e));
    }
  }

  Future<void> _delete(SmartPhrase phrase) async {
    final hospital = phrase.isSystem;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(hospital ? 'Delete hospital phrase' : 'Delete SmartPhrase'),
        content: Text(
          hospital
              ? 'Delete ${phrase.trigger} (${phrase.title}) for every clinician? '
                    'Notes already written keep their text.'
              : phrase.shared
              ? 'Delete ${phrase.trigger} (${phrase.title})? Colleagues who '
                    'use it lose it too, unless they copied it.'
              : 'Delete ${phrase.trigger} (${phrase.title})? This cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const Key('smart-phrase-confirm-delete'),
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    final db = _db;
    if (confirm != true || db == null) return;
    try {
      await db.deleteSmartPhrase(phrase.id);
      _toast('Deleted ${phrase.trigger}');
    } catch (e) {
      _toast(_errorText(e));
    }
  }

  bool _matches(SmartPhrase p, String query) {
    if (query.isEmpty) return true;
    return p.code.toLowerCase().contains(query) ||
        p.title.toLowerCase().contains(query) ||
        p.category.toLowerCase().contains(query) ||
        (p.description?.toLowerCase().contains(query) ?? false) ||
        (p.authorName?.toLowerCase().contains(query) ?? false);
  }

  bool _passesFilter(SmartPhrase p, String? uid) {
    switch (_filter) {
      case SmartPhraseFilter.all:
        return true;
      case SmartPhraseFilter.mine:
        return p.ownerFor(uid) == SmartPhraseOwner.mine;
      case SmartPhraseFilter.shared:
        return !p.isSystem && p.shared;
      case SmartPhraseFilter.hospital:
        return p.isSystem;
    }
  }

  /// Mine first, then the hospital's, then colleagues', each by code.
  List<SmartPhrase> _ordered(List<SmartPhrase> all, String? uid) =>
      all.toList()..sort((a, b) {
        final byOwner = a.ownerFor(uid).index - b.ownerFor(uid).index;
        if (byOwner != 0) return byOwner;
        return a.code.toLowerCase().compareTo(b.code.toLowerCase());
      });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final canManageHospital = _canManageHospital;
    final newIsHospital = widget.newIsHospital && canManageHospital;

    final search = TextField(
      key: const Key('smart-phrase-search-input'),
      controller: _search,
      decoration: InputDecoration(
        hintText: 'Search by .trigger, title, category or author...',
        prefixIcon: const Icon(LucideIcons.search, size: 18),
        isDense: true,
        filled: true,
        fillColor: isDark
            ? Colors.white.withAlpha(12)
            : Colors.grey.withAlpha(20),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide.none,
        ),
        suffixIcon: _search.text.isNotEmpty
            ? IconButton(
                icon: const Icon(LucideIcons.x, size: 16),
                tooltip: 'Clear search',
                onPressed: () => setState(_search.clear),
              )
            : null,
      ),
      onChanged: (_) => setState(() {}),
    );

    final filters = SegmentedButton<SmartPhraseFilter>(
      key: const Key('smart-phrase-filter'),
      showSelectedIcon: false,
      segments: const [
        ButtonSegment(value: SmartPhraseFilter.all, label: Text('All')),
        ButtonSegment(value: SmartPhraseFilter.mine, label: Text('Mine')),
        ButtonSegment(value: SmartPhraseFilter.shared, label: Text('Shared')),
        ButtonSegment(
          value: SmartPhraseFilter.hospital,
          label: Text('Hospital'),
        ),
      ],
      selected: {_filter},
      onSelectionChanged: (s) => setState(() => _filter = s.first),
    );

    final newButton = FilledButton.icon(
      key: const Key('smart-phrase-new-btn'),
      icon: const Icon(LucideIcons.plus, size: 16),
      label: Text(newIsHospital ? 'New Hospital Phrase' : 'New Phrase'),
      onPressed: _newPhrase,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            if (constraints.maxWidth >= 720) {
              return Row(
                children: [
                  Expanded(child: search),
                  const SizedBox(width: 12),
                  filters,
                  const SizedBox(width: 12),
                  newButton,
                ],
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(child: search),
                    const SizedBox(width: 8),
                    newButton,
                  ],
                ),
                const SizedBox(height: 8),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: filters,
                ),
              ],
            );
          },
        ),
        const SizedBox(height: 12),
        Expanded(
          child: StreamBuilder<List<SmartPhrase>>(
            stream: _phrases,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting &&
                  !snapshot.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              if (snapshot.hasError && !snapshot.hasData) {
                return Center(
                  child: Text(
                    'Could not load phrases: ${snapshot.error}',
                    style: TextStyle(color: theme.colorScheme.error),
                  ),
                );
              }
              final all = snapshot.data ?? SmartPhraseCatalog.defaults;
              _latest = all;
              final uid = _uid;
              final inUse = {
                for (final p in SmartPhraseCatalog.inUseBy(all, uid)) p.id,
              };
              final query = _search.text.trim().toLowerCase();
              final shown = _ordered(all, uid)
                  .where((p) => _passesFilter(p, uid) && _matches(p, query))
                  .toList();

              if (shown.isEmpty) {
                return _EmptyLibrary(
                  searching: query.isNotEmpty,
                  filter: _filter,
                );
              }

              return ListView.separated(
                itemCount: shown.length,
                separatorBuilder: (_, _) => const SizedBox(height: 8),
                itemBuilder: (context, index) {
                  final phrase = shown[index];
                  final owner = phrase.ownerFor(uid);
                  final mine = owner == SmartPhraseOwner.mine;
                  final canEdit =
                      mine || (phrase.isSystem && canManageHospital);
                  return SmartPhraseCard(
                    key: ValueKey('smart-phrase-card-${phrase.id}'),
                    phrase: phrase,
                    owner: owner,
                    inUse: inUse.contains(phrase.id),
                    onInsert: widget.onInsert == null
                        ? null
                        : () => widget.onInsert!(phrase),
                    onEdit: canEdit
                        ? () => _openEditor(
                            editing: phrase,
                            hospital: phrase.isSystem,
                          )
                        : null,
                    onDelete: canEdit ? () => _delete(phrase) : null,
                    onShare: mine && _db != null
                        ? () => _setShared(phrase, !phrase.shared)
                        : null,
                    onCopy: mine ? null : () => _copyToMine(phrase),
                    onAddToHospital: canManageHospital && !phrase.isSystem
                        ? () => _addToHospital(phrase)
                        : null,
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }
}

class _EmptyLibrary extends StatelessWidget {
  const _EmptyLibrary({required this.searching, required this.filter});

  final bool searching;
  final SmartPhraseFilter filter;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hint = searching
        ? 'Try another word.'
        : switch (filter) {
            SmartPhraseFilter.mine =>
              'Write your first phrase with "New Phrase", or copy one from '
                  'the hospital or a colleague.',
            SmartPhraseFilter.shared =>
              'No one has shared a phrase yet. Share one of yours from its menu.',
            SmartPhraseFilter.hospital => 'The hospital has no phrases yet.',
            SmartPhraseFilter.all =>
              'Write your first phrase with "New Phrase".',
          };
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              LucideIcons.fileSearch,
              size: 40,
              color: theme.colorScheme.onSurfaceVariant.withAlpha(128),
            ),
            const SizedBox(height: 12),
            Text(
              'No SmartPhrases found',
              style: theme.textTheme.titleSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              hint,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

enum _CardAction { edit, share, copy, addToHospital, delete }

/// One phrase in the library: its trigger, whose it is, a glimpse of what
/// it writes, and what the reader may do with it.
class SmartPhraseCard extends StatelessWidget {
  const SmartPhraseCard({
    super.key,
    required this.phrase,
    required this.owner,
    this.inUse = true,
    this.onInsert,
    this.onEdit,
    this.onDelete,
    this.onShare,
    this.onCopy,
    this.onAddToHospital,
  });

  final SmartPhrase phrase;
  final SmartPhraseOwner owner;

  /// Whether typing the trigger gives this phrase; false when another of
  /// the reader's phrases has the same code and comes first.
  final bool inUse;
  final VoidCallback? onInsert;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;
  final VoidCallback? onShare;
  final VoidCallback? onCopy;
  final VoidCallback? onAddToHospital;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    final (badge, badgeColor) = switch (owner) {
      SmartPhraseOwner.hospital => ('HOSPITAL', Colors.blue),
      SmartPhraseOwner.mine when phrase.shared => (
        'MINE · SHARED',
        Colors.teal,
      ),
      SmartPhraseOwner.mine => ('MINE', Colors.teal),
      SmartPhraseOwner.colleague => (
        'SHARED BY ${(phrase.authorName ?? 'A COLLEAGUE').toUpperCase()}',
        Colors.deepPurple,
      ),
    };

    final actions = <PopupMenuEntry<_CardAction>>[
      if (onEdit != null)
        const PopupMenuItem(
          value: _CardAction.edit,
          child: _MenuRow(LucideIcons.pencil, 'Edit'),
        ),
      if (onShare != null)
        PopupMenuItem(
          value: _CardAction.share,
          child: phrase.shared
              ? const _MenuRow(LucideIcons.lock, 'Stop sharing')
              : const _MenuRow(LucideIcons.share2, 'Share with everyone'),
        ),
      if (onCopy != null)
        const PopupMenuItem(
          value: _CardAction.copy,
          child: _MenuRow(LucideIcons.copy, 'Copy to my phrases'),
        ),
      if (onAddToHospital != null)
        const PopupMenuItem(
          value: _CardAction.addToHospital,
          child: _MenuRow(LucideIcons.hospital, 'Add to hospital library'),
        ),
      if (onDelete != null) ...[
        const PopupMenuDivider(),
        PopupMenuItem(
          value: _CardAction.delete,
          child: _MenuRow(
            LucideIcons.trash2,
            'Delete',
            color: theme.colorScheme.error,
          ),
        ),
      ],
    ];

    return Card(
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(
          color: theme.colorScheme.outlineVariant.withAlpha(100),
        ),
      ),
      color: isDark
          ? theme.colorScheme.surfaceContainerHighest.withAlpha(80)
          : theme.colorScheme.surfaceContainerLow,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 4, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.primaryContainer,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    phrase.trigger,
                    style: TextStyle(
                      fontFamily: 'monospace',
                      fontWeight: FontWeight.bold,
                      fontSize: 13,
                      color: theme.colorScheme.onPrimaryContainer,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    phrase.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                if (onInsert != null)
                  Padding(
                    padding: const EdgeInsets.only(left: 4),
                    child: FilledButton.tonal(
                      key: Key('smart-phrase-insert-${phrase.code}'),
                      onPressed: onInsert,
                      child: const Text('Insert'),
                    ),
                  ),
                if (actions.isNotEmpty)
                  PopupMenuButton<_CardAction>(
                    key: Key('smart-phrase-actions-${phrase.id}'),
                    tooltip: 'Phrase actions',
                    icon: const Icon(LucideIcons.ellipsisVertical, size: 18),
                    itemBuilder: (_) => actions,
                    onSelected: (a) => switch (a) {
                      _CardAction.edit => onEdit?.call(),
                      _CardAction.share => onShare?.call(),
                      _CardAction.copy => onCopy?.call(),
                      _CardAction.addToHospital => onAddToHospital?.call(),
                      _CardAction.delete => onDelete?.call(),
                    },
                  )
                else
                  const SizedBox(width: 8),
              ],
            ),
            const SizedBox(height: 6),
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Wrap(
                spacing: 6,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  _Tag(label: badge, color: badgeColor),
                  _Tag(
                    label: phrase.category,
                    color: theme.colorScheme.onSurfaceVariant,
                    subtle: true,
                  ),
                  if (phrase.description != null &&
                      phrase.description!.isNotEmpty)
                    Text(
                      phrase.description!,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
            ),
            if (!inUse) ...[
              const SizedBox(height: 6),
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Row(
                  children: [
                    Icon(
                      LucideIcons.info,
                      size: 14,
                      color: theme.colorScheme.tertiary,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        owner == SmartPhraseOwner.hospital
                            ? 'Not in your notes: your own ${phrase.trigger} '
                                  'is used instead.'
                            : 'Not in your notes: ${phrase.trigger} is taken. '
                                  'Copy it under another code to use it.',
                        key: Key('smart-phrase-shadowed-${phrase.id}'),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.tertiary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: isDark ? Colors.black26 : Colors.white70,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(
                    color: theme.colorScheme.outlineVariant.withAlpha(60),
                  ),
                ),
                child: Text(
                  phrase.content,
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MenuRow extends StatelessWidget {
  const _MenuRow(this.icon, this.label, {this.color});

  final IconData icon;
  final String label;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 16, color: color),
        const SizedBox(width: 10),
        Flexible(
          child: Text(
            label,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: color),
          ),
        ),
      ],
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag({required this.label, required this.color, this.subtle = false});

  final String label;
  final Color color;
  final bool subtle;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withAlpha(subtle ? 18 : 30),
        borderRadius: BorderRadius.circular(4),
        border: subtle ? null : Border.all(color: color.withAlpha(100)),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: subtle ? 11 : 10,
          fontWeight: subtle ? FontWeight.normal : FontWeight.bold,
          color: color,
        ),
      ),
    );
  }
}

/// Writes or changes one phrase. Pops with the phrase as saved, or null.
///
/// [phrase] is the phrase being edited; [template] prefills a new one (a
/// copy, or a phrase being added to the hospital's). [hospital] writes a
/// hospital phrase. [existing] is every phrase the reader can see, to catch
/// a code already taken before the database does.
class SmartPhraseEditorDialog extends StatefulWidget {
  const SmartPhraseEditorDialog({
    super.key,
    this.phrase,
    this.template,
    this.hospital = false,
    this.heading,
    this.existing = const [],
    this.currentUserId,
    this.database,
  });

  final SmartPhrase? phrase;
  final SmartPhrase? template;
  final bool hospital;
  final String? heading;
  final List<SmartPhrase> existing;
  final String? currentUserId;
  final DatabaseService? database;

  @override
  State<SmartPhraseEditorDialog> createState() =>
      _SmartPhraseEditorDialogState();
}

class _SmartPhraseEditorDialogState extends State<SmartPhraseEditorDialog> {
  final _formKey = GlobalKey<FormState>();
  late final SmartPhrase? _start = widget.phrase ?? widget.template;
  late final _code = TextEditingController(text: _start?.code ?? '');
  late final _title = TextEditingController(text: _start?.title ?? '');
  late final _category = TextEditingController(
    text: _start?.category ?? 'General',
  );
  late final _description = TextEditingController(
    text: _start?.description ?? '',
  );
  late final _content = TextEditingController(text: _start?.content ?? '');
  late bool _shared = widget.phrase?.shared ?? false;
  bool _saving = false;
  String? _error;

  bool get _editing => widget.phrase != null;

  bool get _hospital => widget.phrase?.isSystem ?? widget.hospital;

  @override
  void initState() {
    super.initState();
    _code.addListener(_codeChanged);
  }

  @override
  void dispose() {
    _code.removeListener(_codeChanged);
    _code.dispose();
    _title.dispose();
    _category.dispose();
    _description.dispose();
    _content.dispose();
    super.dispose();
  }

  void _codeChanged() => setState(() {});

  /// Another phrase of the same kind already using [code]: the hospital's
  /// for a hospital phrase, the reader's own for theirs.
  bool _taken(String code) => widget.existing.any(
    (p) =>
        p.id != widget.phrase?.id &&
        p.code.toLowerCase() == code &&
        (_hospital
            ? p.isSystem
            : p.ownerFor(widget.currentUserId) == SmartPhraseOwner.mine),
  );

  /// A personal code the hospital also uses is allowed, and worth saying.
  String get _codeHelper {
    final code = SmartPhrase.normalizeCode(_code.text);
    final overridesHospital =
        code != null &&
        !_hospital &&
        widget.existing.any((p) => p.isSystem && p.code.toLowerCase() == code);
    return overridesHospital
        ? 'Your .$code will be used instead of the hospital\'s'
        : 'Typed as .code in a note';
  }

  void _insertAtCursor(String token) {
    final text = _content.text;
    final sel = _content.selection;
    if (sel.start >= 0 && sel.end >= 0) {
      _content.value = TextEditingValue(
        text: text.replaceRange(sel.start, sel.end, token),
        selection: TextSelection.collapsed(offset: sel.start + token.length),
      );
    } else {
      _content.text = '$text$token';
    }
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    final description = _description.text.trim();
    final category = _category.text.trim();
    final phrase = SmartPhrase(
      id: widget.phrase?.id ?? '',
      code: SmartPhrase.normalizeCode(_code.text)!,
      title: _title.text.trim(),
      category: category.isEmpty ? 'General' : category,
      description: description.isEmpty ? null : description,
      content: _content.text,
      isSystem: _hospital,
      shared: !_hospital && _shared,
      createdBy: widget.phrase?.createdBy ?? widget.currentUserId,
      authorName: widget.phrase?.authorName,
      createdAt: widget.phrase?.createdAt,
    );
    final db =
        widget.database ??
        (Get.isRegistered<DatabaseService>()
            ? Get.find<DatabaseService>()
            : null);
    try {
      var saved = phrase;
      if (db != null) {
        if (_editing) {
          await db.updateSmartPhrase(phrase);
        } else {
          saved = phrase.copyWith(id: await db.addSmartPhrase(phrase));
        }
      }
      if (mounted) Navigator.pop(context, saved);
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = _errorText(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hospital = _hospital;
    final heading =
        widget.heading ??
        switch ((_editing, hospital)) {
          (true, true) => 'Edit Hospital Phrase',
          (true, false) => 'Edit SmartPhrase',
          (false, true) => 'New Hospital Phrase',
          (false, false) => 'New SmartPhrase',
        };

    final code = TextFormField(
      key: const Key('phrase-editor-code-input'),
      controller: _code,
      decoration: InputDecoration(
        labelText: 'Shortcut Trigger *',
        prefixText: '.',
        hintText: 'e.g. burn, fast_abd',
        helperText: _codeHelper,
      ),
      validator: (val) {
        if (val == null || val.trim().isEmpty) return 'Code is required';
        final code = SmartPhrase.normalizeCode(val);
        if (code == null) {
          return 'Letters, numbers, - and _ only, up to '
              '${SmartPhrase.maxCodeLength}';
        }
        if (_taken(code)) {
          return hospital
              ? 'The hospital already has .$code'
              : 'You already have .$code';
        }
        return null;
      },
    );
    final title = TextFormField(
      key: const Key('phrase-editor-title-input'),
      controller: _title,
      decoration: const InputDecoration(
        labelText: 'Display Title *',
        hintText: 'e.g. FAST Ultrasound Note',
      ),
      validator: (val) =>
          val == null || val.trim().isEmpty ? 'Title is required' : null,
    );
    final category = TextFormField(
      key: const Key('phrase-editor-category-input'),
      controller: _category,
      decoration: const InputDecoration(
        labelText: 'Category',
        hintText: 'e.g. Trauma, Surgical, ICU',
      ),
    );
    final description = TextFormField(
      key: const Key('phrase-editor-description-input'),
      controller: _description,
      decoration: const InputDecoration(
        labelText: 'Description (Optional)',
        hintText: 'Brief clinical context',
      ),
    );

    return AlertDialog(
      title: Text(heading),
      content: SizedBox(
        width: 640,
        child: SingleChildScrollView(
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                LayoutBuilder(
                  builder: (context, c) => c.maxWidth >= 480
                      ? Column(
                          children: [
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(flex: 4, child: code),
                                const SizedBox(width: 12),
                                Expanded(flex: 6, child: title),
                              ],
                            ),
                            const SizedBox(height: 12),
                            Row(
                              children: [
                                Expanded(child: category),
                                const SizedBox(width: 12),
                                Expanded(child: description),
                              ],
                            ),
                          ],
                        )
                      : Column(
                          children: [
                            code,
                            const SizedBox(height: 8),
                            title,
                            const SizedBox(height: 8),
                            category,
                            const SizedBox(height: 8),
                            description,
                          ],
                        ),
                ),
                const SizedBox(height: 16),
                Text(
                  'Insert patient data (@SmartLinks) & picklists',
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final t in SmartLinkCatalog.all)
                      _TokenChip(
                        label: t.token,
                        tooltip: '${t.title}: ${t.description}',
                        onTap: () => _insertAtCursor(t.token),
                      ),
                    _TokenChip(
                      label: '{Option 1|Option 2}',
                      tooltip: 'A picklist the clinician chooses from',
                      isHighlight: true,
                      onTap: () =>
                          _insertAtCursor('{Normal|Abnormal|Not examined}'),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                TextFormField(
                  key: const Key('phrase-editor-content-input'),
                  controller: _content,
                  maxLines: 10,
                  minLines: 6,
                  decoration: const InputDecoration(
                    labelText: 'Template Content *',
                    hintText:
                        'The text the phrase writes. Use {a|b|c} for picklists '
                        'and @TOKEN@ for patient data.',
                    alignLabelWithHint: true,
                  ),
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
                  validator: (val) => val == null || val.trim().isEmpty
                      ? 'Template content is required'
                      : null,
                ),
                if (!hospital) ...[
                  const SizedBox(height: 8),
                  SwitchListTile(
                    key: const Key('phrase-editor-share-switch'),
                    contentPadding: EdgeInsets.zero,
                    value: _shared,
                    onChanged: (v) => setState(() => _shared = v),
                    title: const Text('Share with everyone'),
                    subtitle: const Text(
                      'Colleagues can use it and copy it into their own '
                      'phrases. Only you can change it.',
                    ),
                  ),
                ] else ...[
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Icon(
                        LucideIcons.hospital,
                        size: 16,
                        color: theme.colorScheme.primary,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'A hospital phrase is in every clinician\'s notes. '
                          'Changing it does not change notes already written.',
                          style: theme.textTheme.bodySmall,
                        ),
                      ),
                    ],
                  ),
                ],
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    _error!,
                    key: const Key('phrase-editor-error'),
                    style: TextStyle(color: theme.colorScheme.error),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const Key('phrase-editor-save-btn'),
          onPressed: _saving ? null : _save,
          child: _saving
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Text(_editing ? 'Save Changes' : 'Save Phrase'),
        ),
      ],
    );
  }
}

/// The message worth showing for a failed save: a [StateError]'s own words
/// (the database services put the duplicate-code message there), or the
/// error as it came.
String _errorText(Object e) => e is StateError ? e.message : '$e';

class _TokenChip extends StatelessWidget {
  const _TokenChip({
    required this.label,
    required this.tooltip,
    required this.onTap,
    this.isHighlight = false,
  });

  final String label;
  final String tooltip;
  final VoidCallback onTap;
  final bool isHighlight;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = isHighlight
        ? theme.colorScheme.primary
        : theme.colorScheme.secondary;
    return Tooltip(
      message: tooltip,
      child: ActionChip(
        avatar: Icon(
          isHighlight ? LucideIcons.squareCheck : LucideIcons.database,
          size: 13,
          color: color,
        ),
        label: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontFamily: 'monospace',
            fontWeight: FontWeight.w600,
            color: color,
          ),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 4),
        visualDensity: VisualDensity.compact,
        onPressed: onTap,
      ),
    );
  }
}
