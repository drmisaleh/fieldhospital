import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../../../data/models/allergen_catalog.dart';
import '../../../../../data/models/patient_allergy.dart';
import '../../../../../data/services/legacy_allergy_parser.dart';
import 'package:icrc_fieldhospital/ui/design_system/design_system.dart';

/// Records one allergy, or edits one (docs/allergy-design.md). Returns the
/// row to save, or null if cancelled.
///
/// The substance is picked from the catalog - which is what lets
/// prescribing match it against a drug - or, when the catalog does not have
/// it, recorded in the words given. An existing uncoded entry (one imported
/// from free text) can be given a code here; a coded one keeps its code, as
/// changing what an allergy is to is recording a different allergy.
Future<PatientAllergy?> showAllergyEntryDialog(
  BuildContext context, {
  required String patientId,
  required AllergyCatalog catalog,
  PatientAllergy? existing,
  String? encounterId,
}) =>
    showDialog<PatientAllergy>(
      context: context,
      builder: (_) => AllergyEntryDialog(
        patientId: patientId,
        catalog: catalog,
        existing: existing,
        encounterId: encounterId,
      ),
    );

class AllergyEntryDialog extends StatefulWidget {
  final String patientId;
  final AllergyCatalog catalog;
  final PatientAllergy? existing;
  final String? encounterId;

  const AllergyEntryDialog({
    super.key,
    required this.patientId,
    required this.catalog,
    this.existing,
    this.encounterId,
  });

  @override
  State<AllergyEntryDialog> createState() => _AllergyEntryDialogState();
}

class _AllergyEntryDialogState extends State<AllergyEntryDialog> {
  String? _code;
  String _typed = '';
  TextEditingController? _searchCtrl;
  late final TextEditingController _reactionNote;
  late final TextEditingController _onset;
  late final TextEditingController _note;
  late AllergyType _type;
  late Set<AllergyReaction> _reactions;
  AllergySeverity? _severity;
  late AllergyCriticality _criticality;
  bool _criticalityTouched = false;
  late AllergySource _source;
  String? _error;

  PatientAllergy? get _e => widget.existing;
  bool get _codeLocked => _e?.allergenCode != null;

  @override
  void initState() {
    super.initState();
    final e = _e;
    _code = e?.allergenCode;
    _typed = e?.allergenCode == null ? (e?.substance ?? '') : '';
    _reactionNote = TextEditingController(text: e?.reactionNote ?? '');
    _onset = TextEditingController(text: e?.onsetNote ?? '');
    _note = TextEditingController(text: e?.note ?? '');
    _type = e?.type ?? AllergyType.allergy;
    _reactions = {...?e?.reactions};
    _severity = e?.severity;
    _criticality = e?.criticality ?? AllergyCriticality.unableToAssess;
    _criticalityTouched = e != null;
    _source = e == null || e.source == AllergySource.legacyImport ? AllergySource.patient : e.source;
  }

  @override
  void dispose() {
    for (final c in [_reactionNote, _onset, _note]) {
      c.dispose();
    }
    super.dispose();
  }

  void _toggleReaction(AllergyReaction r, bool on) {
    setState(() {
      on ? _reactions.add(r) : _reactions.remove(r);
      // A severe reaction makes the next one likely to be dangerous: say so
      // unless the clinician has already said otherwise.
      if (!_criticalityTouched) {
        _criticality =
            _reactions.any((x) => x.isSevere) ? AllergyCriticality.high : AllergyCriticality.unableToAssess;
      }
    });
  }

  void _save() {
    final allergen = widget.catalog.byCode(_code);
    final typed = _typed.trim();
    if (allergen == null && typed.isEmpty) {
      setState(() => _error = 'Choose what the patient reacts to, or type it.');
      return;
    }
    String? text(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();
    final category = allergen != null ? LegacyAllergyParser.categoryOf(allergen.kind) : AllergyCategory.other;
    final base = _e ??
        PatientAllergy(
          patientId: widget.patientId,
          encounterId: widget.encounterId,
          substance: '',
          recordedAt: DateTime.now(),
        );
    final row = base.copyWith(
      allergenCode: allergen?.code,
      clearAllergenCode: allergen == null,
      substance: allergen?.name ?? typed,
      category: category,
      type: _type,
      reactions: AllergyReaction.values.where(_reactions.contains).toList(),
      severity: _severity,
      clearSeverity: _severity == null,
      criticality: _criticality,
      reactionNote: text(_reactionNote),
      onsetNote: text(_onset),
      note: text(_note),
      source: _source,
    );
    Navigator.of(context).pop(row);
  }

  Widget _label(String text) => Padding(
        padding: const EdgeInsets.only(top: 14, bottom: 6),
        child: Text(text, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
      );

  Widget _substanceField() {
    final allergen = widget.catalog.byCode(_code);
    if (allergen != null) {
      return InputDecorator(
        decoration: const InputDecoration(border: OutlineInputBorder(), isDense: true),
        child: Row(
          children: [
            const Icon(LucideIcons.badgeCheck, size: 16, color: Color(0xFF0D9488)),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                widget.catalog.describe(allergen.code),
                key: const Key('allergy-entry-coded'),
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
            if (!_codeLocked)
              IconButton(
                tooltip: 'Choose again',
                icon: const Icon(LucideIcons.x, size: 16),
                onPressed: () => setState(() => _code = null),
              ),
          ],
        ),
      );
    }
    return Autocomplete<Allergen>(
      key: const Key('allergy-entry-search'),
      initialValue: TextEditingValue(text: _typed),
      displayStringForOption: (a) => a.name,
      optionsBuilder: (v) => widget.catalog.search(v.text, limit: 12),
      optionsViewBuilder: (context, onSelected, options) => Align(
        alignment: Alignment.topLeft,
        child: Material(
          elevation: 4,
          borderRadius: BorderRadius.circular(8),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 280, maxWidth: 460),
            child: ListView(
              padding: EdgeInsets.zero,
              shrinkWrap: true,
              children: [
                for (final a in options)
                  ListTile(
                    key: Key('allergy-option-${a.code}'),
                    dense: true,
                    title: Text(a.name),
                    subtitle: Text(
                      [
                        a.kind.displayName,
                        if (a.parentCode != null) widget.catalog.byCode(a.parentCode)?.name ?? '',
                        if (a.classEffect) 'whole class',
                      ].where((s) => s.isNotEmpty).join(' · '),
                      style: const TextStyle(fontSize: 11),
                    ),
                    onTap: () => onSelected(a),
                  ),
              ],
            ),
          ),
        ),
      ),
      onSelected: (a) => setState(() {
        _code = a.code;
        _error = null;
      }),
      fieldViewBuilder: (context, controller, focusNode, onSubmitted) {
        if (!identical(_searchCtrl, controller)) {
          _searchCtrl = controller;
          controller.addListener(() => _typed = controller.text);
        }
        return TextField(
          key: const Key('allergy-entry-substance'),
          controller: controller,
          focusNode: focusNode,
          autofocus: _e == null,
          decoration: InputDecoration(
            hintText: 'Drug, class, food or material: penicillin, latex, peanut',
            prefixIcon: const Icon(LucideIcons.search, size: 16),
            helperText: _e?.legacyText != null
                ? 'Imported from: "${_e!.legacyText}". Pick the catalog entry it means.'
                : 'Not in the list? Type it and save: it is recorded as written, and matched by name.',
            helperMaxLines: 2,
            border: const OutlineInputBorder(),
            isDense: true,
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final editing = _e != null;
    return AlertDialog(
      title: Row(
        children: [
          const Icon(LucideIcons.shieldAlert, size: 20, color: Color(0xFFDC2626)),
          const SizedBox(width: 8),
          Expanded(child: Text(editing ? 'Edit ${_e!.substance}' : 'Record an allergy')),
        ],
      ),
      content: SizedBox(
        width: 500,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _label('Reacts to *'),
              _substanceField(),
              _label('Kind of reaction'),
              SegmentedButton<AllergyType>(
                key: const Key('allergy-entry-type'),
                segments: const [
                  ButtonSegment(
                    value: AllergyType.allergy,
                    label: Text('Allergy'),
                    icon: Icon(LucideIcons.shieldAlert, size: 14),
                  ),
                  ButtonSegment(
                    value: AllergyType.intolerance,
                    label: Text('Intolerance / side effect'),
                    icon: Icon(LucideIcons.info, size: 14),
                  ),
                ],
                selected: {_type},
                onSelectionChanged: (s) => setState(() => _type = s.first),
              ),
              _label('What happened'),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final r in AllergyReaction.values)
                    FilterChip(
                      key: Key('allergy-reaction-${r.name}'),
                      label: Text(r.displayName, style: const TextStyle(fontSize: 12)),
                      avatar: r.isSevere ? const Icon(LucideIcons.triangleAlert, size: 14) : null,
                      selected: _reactions.contains(r),
                      color: AppChip.fill(context, selected: r.isSevere ? AppColors.tint(context.colors.danger) : null),
                      onSelected: (on) => _toggleReaction(r, on),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              TextField(
                key: const Key('allergy-entry-reaction-note'),
                controller: _reactionNote,
                decoration: const InputDecoration(
                  labelText: 'Reaction in their words',
                  hintText: 'e.g. lips swelled, needed adrenaline at a clinic',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _label('Severity of the last reaction'),
                        DropdownButtonFormField<AllergySeverity?>(
                          key: const Key('allergy-entry-severity'),
                          initialValue: _severity,
                          isExpanded: true,
                          decoration: const InputDecoration(border: OutlineInputBorder(), isDense: true),
                          items: [
                            const DropdownMenuItem(value: null, child: Text('Not known')),
                            for (final s in AllergySeverity.values)
                              DropdownMenuItem(value: s, child: Text(s.displayName)),
                          ],
                          onChanged: (s) => setState(() {
                            _severity = s;
                            if (!_criticalityTouched && s == AllergySeverity.severe) {
                              _criticality = AllergyCriticality.high;
                            }
                          }),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _label('Risk of the next one'),
                        DropdownButtonFormField<AllergyCriticality>(
                          key: ValueKey('allergy-entry-criticality-${_criticality.name}'),
                          initialValue: _criticality,
                          isExpanded: true,
                          decoration: const InputDecoration(border: OutlineInputBorder(), isDense: true),
                          items: [
                            for (final c in AllergyCriticality.values)
                              DropdownMenuItem(
                                value: c,
                                child: Text(c == AllergyCriticality.high ? 'High: could be life-threatening' : c.displayName),
                              ),
                          ],
                          onChanged: (c) => setState(() {
                            _criticality = c ?? _criticality;
                            _criticalityTouched = true;
                          }),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _label('Who says so'),
                        DropdownButtonFormField<AllergySource>(
                          key: const Key('allergy-entry-source'),
                          initialValue: _source,
                          isExpanded: true,
                          decoration: const InputDecoration(border: OutlineInputBorder(), isDense: true),
                          items: [
                            for (final s in AllergySource.values)
                              if (s != AllergySource.legacyImport) DropdownMenuItem(value: s, child: Text(s.displayName)),
                          ],
                          onChanged: (s) => setState(() => _source = s ?? _source),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _label('When'),
                        TextField(
                          key: const Key('allergy-entry-onset'),
                          controller: _onset,
                          decoration: const InputDecoration(
                            hintText: 'e.g. childhood, 2019',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              _label('Note'),
              TextField(
                key: const Key('allergy-entry-note'),
                controller: _note,
                maxLines: 2,
                decoration: const InputDecoration(border: OutlineInputBorder(), isDense: true),
              ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(_error!, style: const TextStyle(color: Color(0xFFDC2626), fontSize: 12)),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton.icon(
          key: const Key('allergy-entry-save'),
          icon: const Icon(LucideIcons.save, size: 16),
          label: Text(editing ? 'Save changes' : 'Record allergy'),
          onPressed: _save,
        ),
      ],
    );
  }
}
