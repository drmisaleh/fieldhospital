import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/models/app_permissions.dart';
import '../../../../data/models/clinical_note_type.dart';
import '../../auth/controllers/auth_controller.dart';
import '../../patient/controllers/patient_controller.dart';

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

class _NoteTypeDialogState extends State<NoteTypeDialog> {
  late final TextEditingController _code;
  late final TextEditingController _name;
  late final TextEditingController _description;
  late final TextEditingController _permission;
  late final TextEditingController _sortOrder;
  late String _category;
  late bool _requiresCosign;
  late bool _isSensitive;
  String? _error;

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
  }

  @override
  void dispose() {
    for (final c in [_code, _name, _description, _permission, _sortOrder]) {
      c.dispose();
    }
    super.dispose();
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
        createdAt: e?.createdAt,
        updatedAt: e?.updatedAt,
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
