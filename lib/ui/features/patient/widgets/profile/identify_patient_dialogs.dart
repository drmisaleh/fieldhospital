import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../../app/utils/clinical_number.dart';
import '../../../../../data/models/patient.dart';
import '../../../../design_system/design_system.dart';
import '../../../../../data/models/app_permissions.dart';
import '../../../auth/controllers/auth_controller.dart';
import '../../controllers/patient_controller.dart';
import 'merge_patient_dialog.dart';

String _reason(Object e) => switch (e) {
      StateError(:final message) => message,
      ArgumentError(:final message) => '$message',
      _ => '$e',
    };

String _dob(DateTime dob, bool estimated) =>
    estimated ? 'about ${DateTime.now().year - dob.year} years (estimated)' : DateFormat('d MMM yyyy').format(dob);

/// Someone already in this hospital who may be [patient]: the same national
/// ID, or a name containing what was typed and a birth year within two.
/// Such a person is merged into, not identified in place.
List<Patient> possibleExistingRecords(
  Iterable<Patient> everyone,
  Patient patient, {
  required String name,
  required String nationalId,
  DateTime? dateOfBirth,
}) {
  final nid = nationalId.trim().toUpperCase();
  final typed = name.trim().toLowerCase();
  return everyone.where((p) {
    if (p.id == patient.id || p.isMerged || p.isUnidentified) return false;
    if (nid.isNotEmpty && p.nationalId.trim().toUpperCase() == nid) return true;
    if (typed.length < 3 || !p.name.toLowerCase().contains(typed)) return false;
    return dateOfBirth == null || (p.dateOfBirth.year - dateOfBirth.year).abs() <= 2;
  }).take(5).toList();
}

/// Enters who an unknown patient is and how that is known. A second person
/// then checks it (showReviewIdentityDialog) before the record takes the name.
Future<void> showIdentifyPatientDialog(BuildContext context, Patient patient) =>
    showDialog<void>(context: context, builder: (_) => IdentifyPatientDialog(patient: patient));

class IdentifyPatientDialog extends StatefulWidget {
  final Patient patient;

  const IdentifyPatientDialog({super.key, required this.patient});

  @override
  State<IdentifyPatientDialog> createState() => _IdentifyPatientDialogState();
}

class _IdentifyPatientDialogState extends State<IdentifyPatientDialog> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _age = TextEditingController();
  final _nationalId = TextEditingController();
  final _phone = TextEditingController();
  final _evidence = TextEditingController();
  bool _ageOnly = false;
  DateTime? _dateOfBirth;
  late Gender _gender = widget.patient.gender;
  IdentitySource? _source;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    for (final c in [_name, _age, _nationalId, _phone, _evidence]) {
      c.dispose();
    }
    super.dispose();
  }

  DateTime? get _effectiveDob {
    if (!_ageOnly) return _dateOfBirth;
    final age = ClinicalNumber.parseWhole(_age.text.trim());
    return age == null ? null : DateTime(DateTime.now().year - age, 1, 1);
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _dateOfBirth ?? DateTime(now.year - 30),
      firstDate: DateTime(now.year - 130),
      lastDate: now,
    );
    if (picked != null) setState(() => _dateOfBirth = picked);
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final dob = _effectiveDob;
    if (dob == null) {
      setState(() => _error = _ageOnly ? 'Enter the age in years.' : 'Pick the date of birth.');
      return;
    }
    if (_source == null) {
      setState(() => _error = 'Say how this identity is known.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await Get.find<PatientController>().proposePatientIdentity(
        patientId: widget.patient.id,
        name: _name.text.trim(),
        dateOfBirth: dob,
        dobIsEstimated: _ageOnly,
        gender: _gender,
        nationalId: _nationalId.text.trim(),
        phoneNumbers: [if (_phone.text.trim().isNotEmpty) _phone.text.trim()],
        source: _source!,
        evidence: _evidence.text.trim(),
      );
      if (!mounted) return;
      Navigator.of(context).pop();
      AppToast.success('Identity entered', 'A second person now checks it before ${widget.patient.name} is renamed.');
    } catch (e) {
      if (mounted) setState(() => _error = _reason(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final matches = Get.isRegistered<PatientController>()
        ? possibleExistingRecords(
            Get.find<PatientController>().patients,
            widget.patient,
            name: _name.text,
            nationalId: _nationalId.text,
            dateOfBirth: _effectiveDob,
          )
        : const <Patient>[];
    return AppDialog(
      key: const Key('identify-patient-dialog'),
      title: 'Identify ${widget.patient.name}',
      subtitle: 'For a person with no record in this hospital. The record keeps its '
          '${widget.patient.mrnLabel}; a second person checks the identity before it takes the name.',
      icon: LucideIcons.userCheck,
      maxWidth: AppDimensions.dialogLarge,
      actions: [
        TextButton(onPressed: _saving ? null : () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(
          key: const Key('identify-patient-save'),
          onPressed: _saving ? null : _save,
          child: const Text('Send for second check'),
        ),
      ],
      child: Form(
        key: _form,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (Get.isRegistered<AuthController>() &&
                Get.find<AuthController>().can(AppPermissions.mergePatient))
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton.icon(
                  key: const Key('identify-merge-link'),
                  onPressed: () {
                    Navigator.of(context).pop();
                    showMergePatientDialog(context, widget.patient);
                  },
                  icon: const Icon(LucideIcons.gitMerge, size: AppDimensions.iconSm),
                  label: const Text('Already has a record here? Merge instead'),
                ),
              ),
            TextFormField(
              key: const Key('identify-name'),
              controller: _name,
              decoration: const InputDecoration(labelText: 'Full name *'),
              textCapitalization: TextCapitalization.words,
              onChanged: (_) => setState(() {}),
              validator: (v) => (v ?? '').trim().isEmpty ? 'Enter the name' : null,
            ),
            const SizedBox(height: AppSpacing.md),
            Text('Age', style: context.text.label.copyWith(color: colors.textPrimary)),
            const SizedBox(height: AppSpacing.xs),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [
                ChoiceChip(
                  key: const Key('identify-dob-exact'),
                  label: const Text('Date of birth'),
                  selected: !_ageOnly,
                  showCheckmark: false,
                  onSelected: (_) => setState(() => _ageOnly = false),
                ),
                ChoiceChip(
                  key: const Key('identify-dob-age'),
                  label: const Text('Age only (estimated)'),
                  selected: _ageOnly,
                  showCheckmark: false,
                  onSelected: (_) => setState(() => _ageOnly = true),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            if (_ageOnly)
              TextFormField(
                key: const Key('identify-age'),
                controller: _age,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Age in years *'),
                onChanged: (_) => setState(() {}),
                validator: (v) {
                  final age = ClinicalNumber.parseWhole((v ?? '').trim());
                  return age == null || age < 0 || age > 130 ? 'Enter an age from 0 to 130' : null;
                },
              )
            else
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: OutlinedButton.icon(
                  key: const Key('identify-pick-dob'),
                  onPressed: _pickDate,
                  icon: const Icon(LucideIcons.calendar, size: AppDimensions.iconSm),
                  label: Text(_dateOfBirth == null
                      ? 'Pick the date of birth *'
                      : DateFormat('d MMM yyyy').format(_dateOfBirth!)),
                ),
              ),
            const SizedBox(height: AppSpacing.md),
            Text('Sex', style: context.text.label.copyWith(color: colors.textPrimary)),
            const SizedBox(height: AppSpacing.xs),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [
                for (final g in Gender.values)
                  ChoiceChip(
                    key: Key('identify-sex-${g.name}'),
                    label: Text(g.displayName),
                    selected: _gender == g,
                    showCheckmark: false,
                    onSelected: (_) => setState(() => _gender = g),
                  ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            TextFormField(
              key: const Key('identify-national-id'),
              controller: _nationalId,
              decoration: const InputDecoration(labelText: 'National ID', helperText: 'Leave empty if there is none'),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: AppSpacing.md),
            TextFormField(
              key: const Key('identify-phone'),
              controller: _phone,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(labelText: 'Phone number'),
            ),
            if (matches.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.md),
              _ExistingRecords(patient: widget.patient, matches: matches),
            ],
            const SizedBox(height: AppSpacing.md),
            Text('How is this known? *', style: context.text.label.copyWith(color: colors.textPrimary)),
            const SizedBox(height: AppSpacing.xs),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [
                for (final s in IdentitySource.values)
                  ChoiceChip(
                    key: Key('identify-source-${s.wire}'),
                    label: Text(s.label, softWrap: true),
                    selected: _source == s,
                    showCheckmark: false,
                    onSelected: (_) => setState(() {
                      _source = s;
                      _error = null;
                    }),
                  ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            TextFormField(
              key: const Key('identify-evidence'),
              controller: _evidence,
              minLines: 2,
              maxLines: null,
              decoration: const InputDecoration(
                labelText: 'What was seen or said *',
                hintText: 'e.g. Brother at the bedside named him; ID card found in his jacket',
              ),
              validator: (v) => (v ?? '').trim().isEmpty ? 'Say what the identity rests on' : null,
            ),
            if (_error != null) ...[
              const SizedBox(height: AppSpacing.md),
              Text(_error!, key: const Key('identify-error'), style: context.text.body.copyWith(color: colors.danger)),
            ],
          ],
        ),
      ),
    );
  }
}

/// Records already in this hospital that the typed identity may be.
class _ExistingRecords extends StatelessWidget {
  final Patient patient;
  final List<Patient> matches;

  const _ExistingRecords({required this.patient, required this.matches});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return AppCard(
      key: const Key('identify-existing-records'),
      padding: AppInsets.cardDense,
      color: AppColors.tint(colors.warningStrong),
      borderColor: AppColors.tintBorder(colors.warningStrong),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Already in this hospital? If this is the same person, merge into their record instead.',
            style: context.text.body,
          ),
          const SizedBox(height: AppSpacing.sm),
          for (final m in matches)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.xs),
              child: Text(
                '${m.name} · ${m.mrnLabel} · born ${DateFormat('d MMM yyyy').format(m.dateOfBirth)}'
                '${m.nationalId.isEmpty ? '' : ' · ID ${m.nationalId}'}',
                style: context.text.caption,
              ),
            ),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: OutlinedButton.icon(
              key: const Key('identify-merge-instead'),
              onPressed: () {
                Navigator.of(context).pop();
                showMergePatientDialog(context, patient);
              },
              icon: const Icon(LucideIcons.gitMerge, size: AppDimensions.iconSm),
              label: const Text('Merge instead'),
            ),
          ),
        ],
      ),
    );
  }
}

/// The second person's check of [proposal]: confirm (the record takes the
/// name) or reject, optionally leaving the identity disputed. The person
/// who entered it can only withdraw it.
Future<void> showReviewIdentityDialog(
  BuildContext context,
  Patient patient,
  PatientIdentityProposal proposal, {
  required bool canConfirm,
  required bool isProposer,
}) =>
    showDialog<void>(
      context: context,
      builder: (_) => ReviewIdentityDialog(
        patient: patient,
        proposal: proposal,
        canConfirm: canConfirm,
        isProposer: isProposer,
      ),
    );

class ReviewIdentityDialog extends StatefulWidget {
  final Patient patient;
  final PatientIdentityProposal proposal;

  /// Holds merge_patient and did not enter the identity.
  final bool canConfirm;
  final bool isProposer;

  const ReviewIdentityDialog({
    super.key,
    required this.patient,
    required this.proposal,
    required this.canConfirm,
    required this.isProposer,
  });

  @override
  State<ReviewIdentityDialog> createState() => _ReviewIdentityDialogState();
}

class _ReviewIdentityDialogState extends State<ReviewIdentityDialog> {
  final _note = TextEditingController();
  bool _checked = false;
  bool _disputed = false;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function(PatientController c) action, String done, String detail) async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await action(Get.find<PatientController>());
      if (!mounted) return;
      Navigator.of(context).pop();
      AppToast.success(done, detail);
    } catch (e) {
      if (mounted) setState(() => _error = _reason(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _confirm() {
    if (!_checked) {
      setState(() => _error = 'Check the name and date of birth against what the identity rests on first.');
      return;
    }
    final note = _note.text.trim();
    _run((c) => c.confirmPatientIdentity(widget.proposal, note: note.isEmpty ? null : note),
        'Patient identified',
        '${widget.patient.name} is now ${widget.proposal.name}. Print a new wristband: the old one carries the alias.');
  }

  void _reject() {
    final reason = _note.text.trim();
    if (reason.isEmpty) {
      setState(() => _error = widget.isProposer ? 'Say why it is withdrawn.' : 'Say why it is rejected.');
      return;
    }
    _run((c) => c.rejectPatientIdentity(widget.proposal, reason: reason, disputed: _disputed),
        widget.isProposer ? 'Identity withdrawn' : 'Identity rejected',
        '${widget.patient.name} stays unidentified${_disputed ? ', marked disputed' : ''}.');
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final p = widget.proposal;
    final patient = widget.patient;
    return AppDialog(
      key: const Key('review-identity-dialog'),
      title: widget.isProposer ? 'Identity you entered' : 'Check this identity',
      subtitle: widget.isProposer
          ? 'A second person confirms it. You can withdraw it if it was wrong.'
          : 'Confirm only what you have checked yourself. ${patient.name} keeps '
              '${patient.mrnLabel} and takes the name.',
      icon: LucideIcons.shieldCheck,
      maxWidth: AppDimensions.dialogLarge,
      actions: [
        TextButton(onPressed: _saving ? null : () => Navigator.of(context).pop(), child: const Text('Cancel')),
        if (widget.isProposer || widget.canConfirm)
          OutlinedButton(
            key: const Key('review-identity-reject'),
            onPressed: _saving ? null : _reject,
            child: Text(widget.isProposer ? 'Withdraw' : 'Reject'),
          ),
        if (widget.canConfirm)
          FilledButton(
            key: const Key('review-identity-confirm'),
            onPressed: _saving ? null : _confirm,
            child: const Text('Confirm identity'),
          ),
      ],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppDetailRow(label: 'Now', value: '${patient.name} · ${patient.mrnLabel}'),
          AppDetailRow(label: 'Name', value: p.name),
          AppDetailRow(label: 'Born', value: _dob(p.dateOfBirth, p.dobIsEstimated)),
          AppDetailRow(label: 'Sex', value: p.gender.displayName),
          AppDetailRow(label: 'National ID', value: p.nationalId ?? 'None'),
          if (p.phoneNumbers.isNotEmpty) AppDetailRow(label: 'Phone', value: p.phoneNumbers.join(', ')),
          AppDetailRow(label: 'Known from', value: p.source.label),
          AppDetailRow(label: 'Rests on', value: p.evidence),
          AppDetailRow(
            label: 'Entered by',
            value: '${p.proposedByName}, ${DateFormat('d MMM HH:mm').format(p.proposedAt)}',
          ),
          const SizedBox(height: AppSpacing.md),
          if (widget.canConfirm)
            CheckboxListTile(
              key: const Key('review-identity-checked'),
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: _checked,
              onChanged: (v) => setState(() {
                _checked = v ?? false;
                _error = null;
              }),
              title: const Text('I have checked the name and date of birth against what this rests on'),
            ),
          if (!widget.isProposer && widget.canConfirm)
            CheckboxListTile(
              key: const Key('review-identity-disputed'),
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: _disputed,
              onChanged: (v) => setState(() => _disputed = v ?? false),
              title: const Text('If rejected, mark the identity as disputed'),
            ),
          TextField(
            key: const Key('review-identity-note'),
            controller: _note,
            minLines: 2,
            maxLines: null,
            decoration: InputDecoration(
              labelText: widget.isProposer ? 'Why withdraw it' : 'Note (required to reject)',
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: AppSpacing.md),
            Text(_error!, key: const Key('review-identity-error'), style: context.text.body.copyWith(color: colors.danger)),
          ],
        ],
      ),
    );
  }
}
