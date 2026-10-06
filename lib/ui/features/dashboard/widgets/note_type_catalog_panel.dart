import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/models/app_permissions.dart';
import '../../../../data/models/clinical_entry.dart';
import '../../../../data/models/clinical_module.dart';
import '../../../../data/models/clinical_note_type.dart';
import '../../auth/controllers/auth_controller.dart';
import '../../patient/controllers/patient_controller.dart';
import 'clinical_module_field.dart';

/// The catalogue grouped for display: the seeded categories in their order,
/// then any category a facility invented, then the uncategorised under
/// 'other'. Every group is non-empty.
List<MapEntry<String, List<ClinicalNoteTypeDefinition>>> groupedNoteTypes(
  List<ClinicalNoteTypeDefinition> types,
) {
  final byCategory = <String, List<ClinicalNoteTypeDefinition>>{};
  for (final t in types) {
    byCategory.putIfAbsent(t.category ?? 'other', () => []).add(t);
  }
  final invented =
      byCategory.keys
          .where((c) => !ClinicalNoteTypeDefinition.categories.contains(c))
          .toList()
        ..sort();
  final order = [...ClinicalNoteTypeDefinition.categories, ...invented];
  return [
    for (final c in order)
      if (byCategory[c] case final list? when list.isNotEmpty)
        MapEntry(c, list..sort(ClinicalNoteTypeDefinition.compare)),
  ];
}

/// Settings panel for the note-type catalogue (`clinical_note_types`).
///
/// Anyone can read it; configure_facility adds, edits, deactivates and
/// reactivates. Two things take effect the moment a row is saved, because
/// the database reads the catalogue directly: whether a signed note of the
/// type waits in the cosign queue, and whether reading it needs the
/// sensitive-note permission. A type without one of the app's built-in
/// shapes documents as a title and a narrative.
class NoteTypeCatalogPanel extends StatelessWidget {
  const NoteTypeCatalogPanel({super.key});

  static const Color _accent = Color(0xFF7C3AED);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final patientCtrl = Get.find<PatientController>();
    final canEdit =
        Get.isRegistered<AuthController>() &&
        Get.find<AuthController>().canAny([AppPermissions.configureFacility]);

    return Container(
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
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(
                          LucideIcons.fileText,
                          size: 22,
                          color: _accent,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          'Clinical Note Types',
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'The note types this facility offers. Cosignature and '
                      'confidentiality rules apply as soon as they are saved. '
                      'A type without a built-in shape documents as a title '
                      'and a narrative. Inactive types keep their notes.',
                      style: TextStyle(fontSize: 13, color: Colors.grey),
                    ),
                  ],
                ),
              ),
              if (canEdit)
                ElevatedButton.icon(
                  key: const Key('note-type-add'),
                  icon: const Icon(LucideIcons.plus, size: 16),
                  label: const Text(
                    'Add Note Type',
                    style: TextStyle(fontSize: 12),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _accent,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                  ),
                  onPressed: () => _edit(context, patientCtrl),
                ),
            ],
          ),
          const Divider(height: 32),
          Obx(() {
            final types = patientCtrl.noteTypes.toList();
            if (types.isEmpty) {
              return const Text(
                'The catalogue has not loaded.',
                style: TextStyle(
                  fontSize: 13,
                  color: Colors.grey,
                  fontStyle: FontStyle.italic,
                ),
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final group in groupedNoteTypes(types)) ...[
                  Padding(
                    padding: const EdgeInsets.only(top: 8, bottom: 4),
                    child: Text(
                      group.key.toUpperCase(),
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 0.5,
                        color: isDark
                            ? Colors.white54
                            : const Color(0xFF64748B),
                      ),
                    ),
                  ),
                  for (final t in group.value)
                    _row(context, patientCtrl, t, canEdit, isDark),
                ],
              ],
            );
          }),
        ],
      ),
    );
  }

  Widget _badge(String label, Color color) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(6),
    ),
    child: Text(
      label,
      style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: color),
    ),
  );

  Widget _row(
    BuildContext context,
    PatientController ctrl,
    ClinicalNoteTypeDefinition t,
    bool canEdit,
    bool isDark,
  ) {
    // The generic note is the shape every other type falls back to; a
    // catalogue without it has nowhere to put a note it does not recognise.
    final canDeactivate = t.code != 'genericNote';
    return Padding(
      key: ValueKey('note-type-${t.code}'),
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      t.name,
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 14,
                        color: t.active ? null : Colors.grey,
                        decoration: t.active
                            ? null
                            : TextDecoration.lineThrough,
                      ),
                    ),
                    Text(
                      t.code,
                      style: TextStyle(
                        fontSize: 11,
                        fontFamily: 'monospace',
                        color: isDark ? Colors.white38 : Colors.grey.shade600,
                      ),
                    ),
                    if (!t.active) _badge('Inactive', Colors.grey),
                    if (t.requiresCosign)
                      _badge('Cosign required', const Color(0xFFD97706)),
                    if (t.isSensitive)
                      _badge('Confidential', const Color(0xFFDC2626)),
                    if (!t.hasBespokeShape)
                      _badge('Generic shape', const Color(0xFF64748B)),
                    if (t.allowedPermission != null)
                      _badge(
                        'Needs ${t.allowedPermission}',
                        const Color(0xFF0284C7),
                      ),
                  ],
                ),
                if (t.description != null)
                  Text(
                    t.description!,
                    style: TextStyle(
                      fontSize: 12,
                      color: isDark ? Colors.white38 : Colors.grey.shade600,
                    ),
                  ),
                if (t.sections.isNotEmpty)
                  Text(
                    t.sections.map((s) => s.title).join(' · '),
                    style: TextStyle(
                      fontSize: 11,
                      color: isDark ? Colors.white30 : Colors.grey.shade500,
                    ),
                  ),
              ],
            ),
          ),
          if (canEdit) ...[
            IconButton(
              tooltip: 'Edit',
              icon: const Icon(LucideIcons.pencil, size: 16),
              onPressed: () => _edit(context, ctrl, t),
            ),
            if (canDeactivate)
              TextButton(
                onPressed: () => _setActive(context, ctrl, t, !t.active),
                child: Text(t.active ? 'Deactivate' : 'Reactivate'),
              ),
          ],
        ],
      ),
    );
  }

  Future<void> _edit(
    BuildContext context,
    PatientController ctrl, [
    ClinicalNoteTypeDefinition? existing,
  ]) async {
    final taken = {
      for (final t in ctrl.noteTypes)
        if (t.id != existing?.id) t.code,
    };
    final result = await showDialog<ClinicalNoteTypeDefinition>(
      context: context,
      builder: (_) => NoteTypeDialog(existing: existing, takenCodes: taken),
    );
    if (result == null) return;
    if (existing == null) {
      await ctrl.addClinicalNoteType(result);
    } else {
      await ctrl.updateClinicalNoteType(result);
    }
  }

  Future<void> _setActive(
    BuildContext context,
    PatientController ctrl,
    ClinicalNoteTypeDefinition t,
    bool active,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(active ? 'Reactivate ${t.name}?' : 'Deactivate ${t.name}?'),
        content: Text(
          active
              ? 'It will be offered again.'
              : 'It will no longer be offered. Notes already written as '
                    '${t.name} stay exactly as they are.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(active ? 'Reactivate' : 'Deactivate'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await ctrl.setClinicalNoteTypeActive(t, active: active);
  }
}

/// Adds or edits one catalogue note type. [takenCodes] are the other
/// types' codes, which a new code may not repeat. On an edit the code is
/// shown but not editable: notes carry it.
class NoteTypeDialog extends StatefulWidget {
  final ClinicalNoteTypeDefinition? existing;
  final Set<String> takenCodes;

  const NoteTypeDialog({super.key, this.existing, this.takenCodes = const {}});

  @override
  State<NoteTypeDialog> createState() => _NoteTypeDialogState();
}

/// One row of the sections editor. The key is fixed once a saved template
/// holds it; a row added in this dialog derives its key from its title on
/// save, so an administrator retitling a new section before saving does
/// not end up with a key that no longer matches.
class _SectionRow {
  String? key;
  final bool lockedKey;
  final TextEditingController title;
  final TextEditingController hint;

  _SectionRow({this.key, required this.lockedKey, String? title, String? hint})
    : title = TextEditingController(text: title ?? ''),
      hint = TextEditingController(text: hint ?? '');

  void dispose() {
    title.dispose();
    hint.dispose();
  }
}

class _NoteTypeDialogState extends State<NoteTypeDialog> {
  late final TextEditingController _code;
  late final TextEditingController _name;
  late final TextEditingController _description;
  late final TextEditingController _permission;
  late final TextEditingController _sortOrder;
  late String _category;
  late bool _requiresCosign;
  late bool _isSensitive;

  /// The module whose page lists notes of this type.
  ClinicalModule? _module;
  final List<_SectionRow> _sections = [];
  String? _error;

  /// The built-in shape this type documents through, or null for a type
  /// the facility added, whose sections are its own.
  ClinicalEntryType? get _shape {
    final e = widget.existing;
    if (e == null || !e.hasBespokeShape) return null;
    return ClinicalEntryType.fromString(e.code);
  }

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _code = TextEditingController(text: e?.code ?? '');
    _name = TextEditingController(text: e?.name ?? '');
    _description = TextEditingController(text: e?.description ?? '');
    _permission = TextEditingController(text: e?.allowedPermission ?? '');
    _sortOrder = TextEditingController(text: (e?.sortOrder ?? 1000).toString());
    _category = e?.category ?? 'other';
    if (!ClinicalNoteTypeDefinition.categories.contains(_category)) {
      _category = 'other';
    }
    _requiresCosign = e?.requiresCosign ?? false;
    _isSensitive = e?.isSensitive ?? false;
    _module = e?.clinicalModule;

    final shape = _shape;
    final initial = e == null
        ? const <NoteSectionSpec>[]
        : e.sections.isNotEmpty
        ? e.sections
        : shape != null
        ? NoteSectionSpec.builtInFor(shape)
        : const <NoteSectionSpec>[];
    for (final spec in initial) {
      _sections.add(
        _SectionRow(
          key: spec.key,
          lockedKey: true,
          title: spec.title,
          hint: spec.hint,
        ),
      );
    }
    // A type with no sections of its own documents through the generic
    // shape, so it starts with that shape's narrative; the administrator
    // adds the rest.
    if (_sections.isEmpty) {
      _sections.add(
        _SectionRow(key: 'content', lockedKey: true, title: 'Note'),
      );
    }
  }

  @override
  void dispose() {
    for (final c in [_code, _name, _description, _permission, _sortOrder]) {
      c.dispose();
    }
    for (final r in _sections) {
      r.dispose();
    }
    super.dispose();
  }

  // ── sections ─────────────────────────────────────────────────────────

  Set<String> get _required =>
      _shape == null ? const {} : NoteSectionSpec.requiredFor(_shape!);

  /// Shape fields the template currently hides, which may be added back.
  List<NoteSectionSpec> get _hiddenShapeFields {
    final shape = _shape;
    if (shape == null) return const [];
    final shown = {for (final r in _sections) r.key};
    return [
      for (final s in NoteSectionSpec.builtInFor(shape))
        if (!shown.contains(s.key)) s,
    ];
  }

  void _addFreeSection() {
    setState(() => _sections.add(_SectionRow(lockedKey: false)));
  }

  void _restoreShapeField(NoteSectionSpec spec) {
    setState(() {
      _sections.add(
        _SectionRow(key: spec.key, lockedKey: true, title: spec.title),
      );
    });
  }

  void _removeSection(int i) {
    setState(() => _sections.removeAt(i).dispose());
  }

  void _moveSection(int i, int delta) {
    final j = i + delta;
    if (j < 0 || j >= _sections.length) return;
    setState(() {
      final row = _sections.removeAt(i);
      _sections.insert(j, row);
    });
  }

  /// The sections as they would be saved, or null with [_error] set.
  List<NoteSectionSpec>? _collectSections() {
    final specs = <NoteSectionSpec>[];
    final taken = <String>{
      for (final r in _sections)
        if (r.lockedKey && r.key != null) r.key!,
    };
    for (final r in _sections) {
      final title = r.title.text.trim();
      if (title.isEmpty) {
        setState(() => _error = 'Every section needs a title.');
        return null;
      }
      final key = r.lockedKey && r.key != null
          ? r.key!
          : NoteSectionSpec.keyFromTitle(title, taken: taken);
      taken.add(key);
      final hint = r.hint.text.trim();
      specs.add(NoteSectionSpec(key, title, hint: hint.isEmpty ? null : hint));
    }
    if (specs.isEmpty) {
      setState(() => _error = 'A note type needs at least one section.');
      return null;
    }
    final missing = _required.difference({for (final s in specs) s.key});
    if (missing.isNotEmpty) {
      setState(
        () => _error =
            'These sections are written by the note\'s own editors and '
            'cannot be hidden: ${missing.join(', ')}.',
      );
      return null;
    }
    return specs;
  }

  void _save() {
    final code = _code.text.trim();
    final name = _name.text.trim();
    final sortOrder = int.tryParse(_sortOrder.text.trim());
    String? error;
    if (code.isEmpty) {
      error = 'Enter a code.';
    } else if (!ClinicalNoteTypeDefinition.codeShape.hasMatch(code)) {
      error = 'A code is lowerCamelCase with no spaces, e.g. transferNote.';
    } else if (widget.takenCodes.contains(code)) {
      error = 'A note type with the code "$code" already exists.';
    } else if (name.isEmpty) {
      error = 'Enter a name.';
    } else if (sortOrder == null || sortOrder < 0) {
      error = 'Enter a sort order of 0 or more.';
    }
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    final sections = _collectSections();
    if (sections == null) return;
    final e = widget.existing;
    final description = _description.text.trim();
    final permission = _permission.text.trim();
    Navigator.of(context).pop(
      ClinicalNoteTypeDefinition(
        id: e?.id ?? '',
        code: code,
        name: name,
        description: description.isEmpty ? null : description,
        category: _category,
        requiresCosign: _requiresCosign,
        isSensitive: _isSensitive,
        allowedPermission: permission.isEmpty ? null : permission,
        active: e?.active ?? true,
        sortOrder: sortOrder!,
        sections: sections,
        clinicalModule: _module,
        createdAt: e?.createdAt,
        updatedAt: e?.updatedAt,
      ),
    );
  }

  Widget _sectionsEditor(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final shape = _shape;
    final required = _required;
    final hidden = _hiddenShapeFields;
    final muted = isDark ? Colors.white54 : const Color(0xFF64748B);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Sections',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.bold,
            letterSpacing: 0.3,
            color: muted,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          shape == null
              ? 'The headings a clinician writes under, in order. A key is '
                    'made from the title when a section is first saved and '
                    'then never changes, so retitling moves no text.'
              : 'Retitle, reorder or hide the fields of this shape. A '
                    'hidden field still shows on a note that has text under '
                    'it. Fields marked required are written by the note\'s '
                    'own editors.',
          style: TextStyle(fontSize: 11, color: muted),
        ),
        const SizedBox(height: 8),
        for (var i = 0; i < _sections.length; i++)
          _sectionRow(i, required.contains(_sections[i].key), muted),
        const SizedBox(height: 4),
        Row(
          children: [
            if (shape == null)
              TextButton.icon(
                key: const Key('nt-section-add'),
                onPressed: _addFreeSection,
                icon: const Icon(LucideIcons.plus, size: 14),
                label: const Text('Add section'),
              )
            else if (hidden.isNotEmpty)
              PopupMenuButton<NoteSectionSpec>(
                key: const Key('nt-section-restore'),
                tooltip: 'Show a hidden field',
                onSelected: _restoreShapeField,
                itemBuilder: (_) => [
                  for (final s in hidden)
                    PopupMenuItem(value: s, child: Text(s.title)),
                ],
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(LucideIcons.eye, size: 14),
                      SizedBox(width: 6),
                      Text('Show a hidden field'),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }

  Widget _sectionRow(int i, bool isRequired, Color muted) {
    final row = _sections[i];
    return Padding(
      key: ValueKey(row),
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Column(
            children: [
              IconButton(
                key: Key('nt-section-up-$i'),
                icon: const Icon(LucideIcons.chevronUp, size: 14),
                visualDensity: VisualDensity.compact,
                onPressed: i == 0 ? null : () => _moveSection(i, -1),
              ),
              IconButton(
                key: Key('nt-section-down-$i'),
                icon: const Icon(LucideIcons.chevronDown, size: 14),
                visualDensity: VisualDensity.compact,
                onPressed: i == _sections.length - 1
                    ? null
                    : () => _moveSection(i, 1),
              ),
            ],
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  key: Key('nt-section-title-$i'),
                  controller: row.title,
                  decoration: InputDecoration(
                    labelText: 'Title *',
                    helperText: row.key == null
                        ? 'Key is made from the title on save'
                        : isRequired
                        ? '${row.key} · required'
                        : row.key,
                    helperStyle: TextStyle(fontSize: 10, color: muted),
                    border: const OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 6),
                TextField(
                  key: Key('nt-section-hint-$i'),
                  controller: row.hint,
                  decoration: const InputDecoration(
                    labelText: 'Hint',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
              ],
            ),
          ),
          if (!isRequired)
            IconButton(
              key: Key('nt-section-remove-$i'),
              tooltip: _shape == null ? 'Remove' : 'Hide',
              icon: const Icon(LucideIcons.x, size: 14),
              visualDensity: VisualDensity.compact,
              onPressed: () => _removeSection(i),
            )
          else
            const SizedBox(width: 40),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.existing != null;
    return AlertDialog(
      title: Text(
        editing ? 'Edit ${widget.existing!.name}' : 'Add a Note Type',
      ),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                key: const Key('nt-code'),
                controller: _code,
                enabled: !editing,
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[A-Za-z0-9]')),
                ],
                decoration: InputDecoration(
                  labelText: 'Code *',
                  helperText: editing
                      ? 'Notes carry the code, so it cannot change.'
                      : 'lowerCamelCase, e.g. transferNote',
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const Key('nt-name'),
                controller: _name,
                decoration: const InputDecoration(
                  labelText: 'Name *',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const Key('nt-description'),
                controller: _description,
                decoration: const InputDecoration(
                  labelText: 'Description',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 12),
              InputDecorator(
                decoration: const InputDecoration(
                  labelText: 'Category',
                  border: OutlineInputBorder(),
                  isDense: true,
                  contentPadding: EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 4,
                  ),
                ),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    isExpanded: true,
                    value: _category,
                    items: [
                      for (final c in ClinicalNoteTypeDefinition.categories)
                        DropdownMenuItem(value: c, child: Text(c)),
                    ],
                    onChanged: (v) {
                      if (v != null) setState(() => _category = v);
                    },
                  ),
                ),
              ),
              const SizedBox(height: 4),
              SwitchListTile(
                key: const Key('nt-cosign'),
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: const Text('Requires a cosignature'),
                subtitle: const Text(
                  'A signed note waits in the cosign queue until a second '
                  'clinician endorses it.',
                ),
                value: _requiresCosign,
                onChanged: (v) => setState(() => _requiresCosign = v),
              ),
              SwitchListTile(
                key: const Key('nt-sensitive'),
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: const Text('Confidential'),
                subtitle: const Text(
                  'Reading needs the read_sensitive_note permission. '
                  'Administrators do not inherit it.',
                ),
                value: _isSensitive,
                onChanged: (v) => setState(() => _isSensitive = v),
              ),
              const SizedBox(height: 8),
              ClinicalModuleField(
                key: const Key('nt-clinical-module'),
                value: _module,
                helperText:
                    "The module's page lists these notes and offers to write "
                    'one',
                onChanged: (m) => setState(() => _module = m),
              ),
              const SizedBox(height: 8),
              TextField(
                key: const Key('nt-permission'),
                controller: _permission,
                decoration: const InputDecoration(
                  labelText: 'Permission to author',
                  helperText: 'Leave blank for the general progress-note gate.',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const Key('nt-sort'),
                controller: _sortOrder,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: const InputDecoration(
                  labelText: 'Sort order',
                  helperText: 'Lower comes first within its category.',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 16),
              _sectionsEditor(context),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(
                  _error!,
                  key: const Key('nt-error'),
                  style: const TextStyle(
                    color: Color(0xFFDC2626),
                    fontSize: 12,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const Key('nt-save'),
          onPressed: _save,
          child: const Text('Save'),
        ),
      ],
    );
  }
}
