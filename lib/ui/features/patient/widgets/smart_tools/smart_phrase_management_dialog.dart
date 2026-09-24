import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../../data/models/smart_tools/smart_phrase.dart';
import '../../../../../data/services/auth_service.dart';
import '../../../../../data/services/database_service.dart';

/// Modal dialog for clinicians to view, search, create, edit, and delete
/// custom SmartPhrases (dot-phrases).
class SmartPhraseManagementDialog extends StatefulWidget {
  final ValueChanged<SmartPhrase>? onSelect;

  const SmartPhraseManagementDialog({super.key, this.onSelect});

  static Future<SmartPhrase?> show(BuildContext context) {
    return showDialog<SmartPhrase>(
      context: context,
      barrierDismissible: true,
      builder: (context) => const SmartPhraseManagementDialog(),
    );
  }

  @override
  State<SmartPhraseManagementDialog> createState() =>
      _SmartPhraseManagementDialogState();
}

enum _PhraseFilter { all, mine, system }

class _SmartPhraseManagementDialogState
    extends State<SmartPhraseManagementDialog> {
  late final Stream<List<SmartPhrase>> _phrasesStream;
  final TextEditingController _searchController = TextEditingController();
  _PhraseFilter _activeFilter = _PhraseFilter.all;

  @override
  void initState() {
    super.initState();
    // Memoize stream in initState to comply with stream lifecycle rules.
    if (Get.isRegistered<DatabaseService>()) {
      _phrasesStream = Get.find<DatabaseService>().getSmartPhrasesStream();
    } else {
      _phrasesStream = Stream.value(SmartPhraseCatalog.defaults);
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  String? get _currentUserId {
    if (Get.isRegistered<AuthService>()) {
      return Get.find<AuthService>().currentUser?.uid;
    }
    return null;
  }

  void _openPhraseEditor([SmartPhrase? existing]) {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) =>
          _PhraseEditorDialog(phrase: existing, currentUserId: _currentUserId),
    );
  }

  Future<void> _confirmDelete(SmartPhrase phrase) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete SmartPhrase'),
        content: Text(
          'Are you sure you want to delete ".${phrase.code}" (${phrase.title})? This action cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (confirm == true && mounted) {
      if (Get.isRegistered<DatabaseService>()) {
        try {
          await Get.find<DatabaseService>().deleteSmartPhrase(phrase.id);
          if (mounted) {
            ScaffoldMessenger.of(
              context,
            ).showSnackBar(SnackBar(content: Text('Deleted .${phrase.code}')));
          }
        } catch (e) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('Error deleting phrase: $e')),
            );
          }
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Container(
        width: 720,
        height: 640,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          color: theme.colorScheme.surface,
        ),
        child: Column(
          children: [
            // Header
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 16, 12),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primaryContainer.withAlpha(128),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Icon(
                      LucideIcons.sparkles,
                      color: theme.colorScheme.primary,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'SmartPhrase Library',
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        Text(
                          'Dot-phrases for quick documentation shortcuts and templates',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  FilledButton.icon(
                    key: const Key('smart-phrase-new-btn'),
                    icon: const Icon(LucideIcons.plus, size: 16),
                    label: const Text('New Phrase'),
                    onPressed: () => _openPhraseEditor(),
                  ),
                  const SizedBox(width: 8),
                  IconButton(
                    icon: const Icon(LucideIcons.x, size: 20),
                    tooltip: 'Close',
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),

            // Search and Filters Bar
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      key: const Key('smart-phrase-search-input'),
                      controller: _searchController,
                      decoration: InputDecoration(
                        hintText: 'Search by .trigger, title, or category...',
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
                        suffixIcon: _searchController.text.isNotEmpty
                            ? IconButton(
                                icon: const Icon(LucideIcons.x, size: 16),
                                onPressed: () {
                                  setState(() {
                                    _searchController.clear();
                                  });
                                },
                              )
                            : null,
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                  const SizedBox(width: 12),
                  SegmentedButton<_PhraseFilter>(
                    segments: const [
                      ButtonSegment(
                        value: _PhraseFilter.all,
                        label: Text('All'),
                      ),
                      ButtonSegment(
                        value: _PhraseFilter.mine,
                        label: Text('My Phrases'),
                      ),
                      ButtonSegment(
                        value: _PhraseFilter.system,
                        label: Text('System'),
                      ),
                    ],
                    selected: {_activeFilter},
                    onSelectionChanged: (selected) {
                      setState(() {
                        _activeFilter = selected.first;
                      });
                    },
                  ),
                ],
              ),
            ),

            // Phrases List
            Expanded(
              child: StreamBuilder<List<SmartPhrase>>(
                stream: _phrasesStream,
                builder: (context, snapshot) {
                  if (snapshot.connectionState == ConnectionState.waiting &&
                      !snapshot.hasData) {
                    return const Center(child: CircularProgressIndicator());
                  }

                  final allPhrases =
                      snapshot.data ?? SmartPhraseCatalog.defaults;
                  final query = _searchController.text.trim().toLowerCase();
                  final uid = _currentUserId;

                  final filtered = allPhrases.where((phrase) {
                    // Filter tab
                    if (_activeFilter == _PhraseFilter.system &&
                        !phrase.isSystem) {
                      return false;
                    }
                    if (_activeFilter == _PhraseFilter.mine) {
                      if (phrase.isSystem) return false;
                      if (uid != null && phrase.createdBy != uid) return false;
                    }

                    // Query search
                    if (query.isNotEmpty) {
                      final codeMatch = phrase.code.toLowerCase().contains(
                        query,
                      );
                      final titleMatch = phrase.title.toLowerCase().contains(
                        query,
                      );
                      final catMatch = phrase.category.toLowerCase().contains(
                        query,
                      );
                      final descMatch =
                          phrase.description?.toLowerCase().contains(query) ??
                          false;
                      if (!codeMatch &&
                          !titleMatch &&
                          !catMatch &&
                          !descMatch) {
                        return false;
                      }
                    }

                    return true;
                  }).toList();

                  if (filtered.isEmpty) {
                    return Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            LucideIcons.fileSearch,
                            size: 48,
                            color: theme.colorScheme.onSurfaceVariant.withAlpha(
                              128,
                            ),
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
                            query.isNotEmpty
                                ? 'Try refining your search keyword'
                                : 'Create your first custom phrase with "+ New Phrase"',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    );
                  }

                  return ListView.separated(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 8,
                    ),
                    itemCount: filtered.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (context, index) {
                      final phrase = filtered[index];
                      final isAuthor =
                          !phrase.isSystem &&
                          (uid == null || phrase.createdBy == uid);

                      return _PhraseCard(
                        phrase: phrase,
                        isAuthor: isAuthor,
                        onEdit: isAuthor
                            ? () => _openPhraseEditor(phrase)
                            : null,
                        onDelete: isAuthor
                            ? () => _confirmDelete(phrase)
                            : null,
                        onSelect: widget.onSelect != null
                            ? () {
                                Navigator.pop(context, phrase);
                                widget.onSelect!(phrase);
                              }
                            : null,
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PhraseCard extends StatelessWidget {
  final SmartPhrase phrase;
  final bool isAuthor;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;
  final VoidCallback? onSelect;

  const _PhraseCard({
    required this.phrase,
    required this.isAuthor,
    this.onEdit,
    this.onDelete,
    this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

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
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                // Trigger tag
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
                // Title
                Expanded(
                  child: Text(
                    phrase.title,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                // System vs Custom Badge
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: phrase.isSystem
                        ? Colors.blue.withAlpha(30)
                        : Colors.teal.withAlpha(30),
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(
                      color: phrase.isSystem
                          ? Colors.blue.withAlpha(100)
                          : Colors.teal.withAlpha(100),
                    ),
                  ),
                  child: Text(
                    phrase.isSystem ? 'SYSTEM' : 'PERSONAL',
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                      color: phrase.isSystem ? Colors.blue : Colors.teal,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                // Category Chip
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surfaceContainerHighest.withAlpha(
                      80,
                    ),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    phrase.category,
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontSize: 11,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
                if (onEdit != null) ...[
                  const SizedBox(width: 4),
                  IconButton(
                    icon: const Icon(LucideIcons.edit2, size: 16),
                    tooltip: 'Edit',
                    visualDensity: VisualDensity.compact,
                    onPressed: onEdit,
                  ),
                ],
                if (onDelete != null) ...[
                  IconButton(
                    icon: Icon(
                      LucideIcons.trash2,
                      size: 16,
                      color: theme.colorScheme.error,
                    ),
                    tooltip: 'Delete',
                    visualDensity: VisualDensity.compact,
                    onPressed: onDelete,
                  ),
                ],
                if (onSelect != null) ...[
                  const SizedBox(width: 4),
                  FilledButton.tonal(
                    onPressed: onSelect,
                    child: const Text('Insert'),
                  ),
                ],
              ],
            ),
            if (phrase.description != null &&
                phrase.description!.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                phrase.description!,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
            const SizedBox(height: 8),
            // Content snippet
            Container(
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
                phrase.content.length > 160
                    ? '${phrase.content.substring(0, 160)}...'
                    : phrase.content,
                style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PhraseEditorDialog extends StatefulWidget {
  final SmartPhrase? phrase;
  final String? currentUserId;

  const _PhraseEditorDialog({this.phrase, this.currentUserId});

  @override
  State<_PhraseEditorDialog> createState() => _PhraseEditorDialogState();
}

class _PhraseEditorDialogState extends State<_PhraseEditorDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _codeController;
  late final TextEditingController _titleController;
  late final TextEditingController _categoryController;
  late final TextEditingController _descriptionController;
  late final TextEditingController _contentController;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final p = widget.phrase;
    _codeController = TextEditingController(text: p?.code ?? '');
    _titleController = TextEditingController(text: p?.title ?? '');
    _categoryController = TextEditingController(text: p?.category ?? 'General');
    _descriptionController = TextEditingController(text: p?.description ?? '');
    _contentController = TextEditingController(text: p?.content ?? '');
  }

  @override
  void dispose() {
    _codeController.dispose();
    _titleController.dispose();
    _categoryController.dispose();
    _descriptionController.dispose();
    _contentController.dispose();
    super.dispose();
  }

  void _insertAtCursor(String token) {
    final text = _contentController.text;
    final selection = _contentController.selection;
    if (selection.start >= 0 && selection.end >= 0) {
      final newText = text.replaceRange(selection.start, selection.end, token);
      _contentController.value = TextEditingValue(
        text: newText,
        selection: TextSelection.collapsed(
          offset: selection.start + token.length,
        ),
      );
    } else {
      _contentController.text = '$text$token';
    }
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() => _saving = true);
    try {
      final code = _codeController.text
          .trim()
          .replaceAll('.', '')
          .toLowerCase();
      final title = _titleController.text.trim();
      final category = _categoryController.text.trim().isEmpty
          ? 'General'
          : _categoryController.text.trim();
      final description = _descriptionController.text.trim().isEmpty
          ? null
          : _descriptionController.text.trim();
      final content = _contentController.text;

      final isEditing = widget.phrase != null;
      final newPhrase = SmartPhrase(
        id: isEditing ? widget.phrase!.id : '',
        code: code,
        title: title,
        category: category,
        description: description,
        content: content,
        isSystem: false,
        createdBy: widget.phrase?.createdBy ?? widget.currentUserId,
      );

      if (Get.isRegistered<DatabaseService>()) {
        final db = Get.find<DatabaseService>();
        if (isEditing) {
          await db.updateSmartPhrase(newPhrase);
        } else {
          await db.addSmartPhrase(newPhrase);
        }
      }

      if (mounted) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(isEditing ? 'Updated .$code' : 'Created .$code'),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Failed to save phrase: $e')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isEditing = widget.phrase != null;

    return AlertDialog(
      title: Text(isEditing ? 'Edit SmartPhrase' : 'New SmartPhrase'),
      content: SizedBox(
        width: 600,
        child: SingleChildScrollView(
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Trigger Code Field
                    Expanded(
                      flex: 4,
                      child: TextFormField(
                        key: const Key('phrase-editor-code-input'),
                        controller: _codeController,
                        decoration: const InputDecoration(
                          labelText: 'Shortcut Trigger *',
                          prefixText: '.',
                          hintText: 'e.g. burn, fast_abd',
                          helperText: 'Triggered when typing .code',
                        ),
                        validator: (val) {
                          if (val == null || val.trim().isEmpty) {
                            return 'Code is required';
                          }
                          final sanitized = val.trim().replaceAll('.', '');
                          if (sanitized.contains(RegExp(r'[^a-zA-Z0-9_-]'))) {
                            return 'Letters, numbers, dash & underscore only';
                          }
                          return null;
                        },
                      ),
                    ),
                    const SizedBox(width: 12),
                    // Title Field
                    Expanded(
                      flex: 6,
                      child: TextFormField(
                        key: const Key('phrase-editor-title-input'),
                        controller: _titleController,
                        decoration: const InputDecoration(
                          labelText: 'Display Title *',
                          hintText: 'e.g. FAST Ultrasound Note',
                        ),
                        validator: (val) {
                          if (val == null || val.trim().isEmpty) {
                            return 'Title is required';
                          }
                          return null;
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                Row(
                  children: [
                    // Category Field
                    Expanded(
                      flex: 5,
                      child: TextFormField(
                        controller: _categoryController,
                        decoration: const InputDecoration(
                          labelText: 'Category',
                          hintText: 'e.g. Trauma, Surgical, ICU',
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    // Description Field
                    Expanded(
                      flex: 5,
                      child: TextFormField(
                        controller: _descriptionController,
                        decoration: const InputDecoration(
                          labelText: 'Description (Optional)',
                          hintText: 'Brief clinical context',
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),

                // Helper tokens bar
                Text(
                  'Insert Dynamic Tokens (@SmartLinks) & Picklists',
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    _TokenChip(
                      label: '@VITALS@',
                      tooltip: 'Latest vital signs block',
                      onTap: () => _insertAtCursor('@VITALS@'),
                    ),
                    _TokenChip(
                      label: '@NAME@',
                      tooltip: 'Patient full name',
                      onTap: () => _insertAtCursor('@NAME@'),
                    ),
                    _TokenChip(
                      label: '@AGE_GENDER@',
                      tooltip: 'Patient age & gender',
                      onTap: () => _insertAtCursor('@AGE_GENDER@'),
                    ),
                    _TokenChip(
                      label: '@ALLERGIES@',
                      tooltip: 'Documented allergies',
                      onTap: () => _insertAtCursor('@ALLERGIES@'),
                    ),
                    _TokenChip(
                      label: '@MEDS@',
                      tooltip: 'Active medication orders',
                      onTap: () => _insertAtCursor('@MEDS@'),
                    ),
                    _TokenChip(
                      label: '@DIAGNOSES@',
                      tooltip: 'Active diagnoses list',
                      onTap: () => _insertAtCursor('@DIAGNOSES@'),
                    ),
                    _TokenChip(
                      label: '@DATE@',
                      tooltip: 'Current date (DD/MM/YYYY)',
                      onTap: () => _insertAtCursor('@DATE@'),
                    ),
                    _TokenChip(
                      label: '@TIME@',
                      tooltip: 'Current time (HH:MM)',
                      onTap: () => _insertAtCursor('@TIME@'),
                    ),
                    _TokenChip(
                      label: '{Option 1|Option 2}',
                      tooltip: 'Interactive picklist placeholder',
                      isHighlight: true,
                      onTap: () =>
                          _insertAtCursor('{Normal|Abnormal|Not examined}'),
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                // Content Field
                TextFormField(
                  key: const Key('phrase-editor-content-input'),
                  controller: _contentController,
                  maxLines: 8,
                  decoration: const InputDecoration(
                    labelText: 'Template Content *',
                    hintText:
                        'Enter note template text. Use {a|b|c} for picklists and @TOKEN@ for dynamic data.',
                    alignLabelWithHint: true,
                  ),
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
                  validator: (val) {
                    if (val == null || val.trim().isEmpty) {
                      return 'Template content is required';
                    }
                    return null;
                  },
                ),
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
              : Text(isEditing ? 'Save Changes' : 'Create Phrase'),
        ),
      ],
    );
  }
}

class _TokenChip extends StatelessWidget {
  final String label;
  final String tooltip;
  final VoidCallback onTap;
  final bool isHighlight;

  const _TokenChip({
    required this.label,
    required this.tooltip,
    required this.onTap,
    this.isHighlight = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Tooltip(
      message: tooltip,
      child: ActionChip(
        avatar: Icon(
          isHighlight ? LucideIcons.checkSquare : LucideIcons.database,
          size: 13,
          color: isHighlight
              ? theme.colorScheme.primary
              : theme.colorScheme.secondary,
        ),
        label: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontFamily: 'monospace',
            fontWeight: FontWeight.w600,
            color: isHighlight
                ? theme.colorScheme.primary
                : theme.colorScheme.secondary,
          ),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 4),
        visualDensity: VisualDensity.compact,
        onPressed: onTap,
      ),
    );
  }
}
