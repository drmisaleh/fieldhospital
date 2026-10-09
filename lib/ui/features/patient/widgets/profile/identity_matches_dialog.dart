import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../../data/models/app_permissions.dart';
import '../../../../../data/models/patient.dart';
import '../../../../design_system/design_system.dart';
import '../../../auth/controllers/auth_controller.dart';
import '../../controllers/patient_controller.dart';
import 'merge_patient_dialog.dart';

bool _can(String permission) =>
    Get.isRegistered<AuthController>() && Get.find<AuthController>().can(permission);

/// The records the database found that may be the same person as
/// [patient]: each is merged, or dismissed with a note and not raised again.
Future<void> showIdentityMatchesDialog(BuildContext context, Patient patient) =>
    showDialog<void>(context: context, builder: (_) => IdentityMatchesDialog(patient: patient));

class IdentityMatchesDialog extends StatefulWidget {
  final Patient patient;

  const IdentityMatchesDialog({super.key, required this.patient});

  @override
  State<IdentityMatchesDialog> createState() => _IdentityMatchesDialogState();
}

class _IdentityMatchesDialogState extends State<IdentityMatchesDialog> {
  late Future<List<IdentityCandidate>> _candidates = _load();
  String? _dismissing;
  final _note = TextEditingController();
  String? _error;
  bool _busy = false;

  PatientController get _ctrl => Get.find<PatientController>();

  Future<List<IdentityCandidate>> _load() => _ctrl.identityCandidates(widget.patient.id);

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _lookAgain() async {
    setState(() => _busy = true);
    try {
      await _ctrl.findIdentityCandidates(widget.patient.id);
    } catch (e) {
      _error = e is StateError ? e.message : '$e';
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _candidates = _load();
    });
  }

  Future<void> _dismiss(IdentityCandidate c) async {
    if (_note.text.trim().isEmpty) {
      setState(() => _error = 'Say why these are not the same person.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await _ctrl.dismissIdentityCandidate(c, note: _note.text.trim());
      _note.clear();
      _dismissing = null;
      _candidates = _load();
    } catch (e) {
      _error = e is StateError ? e.message : '$e';
    }
    if (mounted) setState(() => _busy = false);
  }

  void _merge(IdentityCandidate c, Patient other) {
    final me = widget.patient;
    // The unknown record is the one that goes; between two unknowns, the
    // later registration goes into the earlier.
    final (source, target) = !other.isUnidentified
        ? (me, other)
        : (me.createdAt.isAfter(other.createdAt) ? (me, other) : (other, me));
    Navigator.of(context).pop();
    showMergePatientDialog(context, source, into: target);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return AppDialog(
      key: const Key('identity-matches-dialog'),
      title: 'Possible matches for ${widget.patient.name}',
      subtitle: 'Records that may be the same person. Merge them, or say why they are not.',
      icon: LucideIcons.users,
      color: colors.warning,
      maxWidth: AppDimensions.dialogLarge,
      actions: [
        TextButton.icon(
          key: const Key('identity-matches-look-again'),
          onPressed: _busy ? null : _lookAgain,
          icon: const Icon(LucideIcons.refreshCw, size: AppDimensions.iconSm),
          label: const Text('Look again'),
        ),
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Close')),
      ],
      child: FutureBuilder<List<IdentityCandidate>>(
        future: _candidates,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) return const AppLoadingState();
          final list = snap.data ?? const <IdentityCandidate>[];
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (list.isEmpty)
                Text('No open possible match.', key: const Key('identity-matches-none'), style: context.text.body),
              for (final c in list) ...[
                _candidate(context, c),
                const SizedBox(height: AppSpacing.md),
              ],
              if (_error != null)
                Text(_error!, key: const Key('identity-matches-error'),
                    style: context.text.body.copyWith(color: colors.danger)),
            ],
          );
        },
      ),
    );
  }

  Widget _candidate(BuildContext context, IdentityCandidate c) {
    final colors = context.colors;
    final other = _ctrl.patientsById[c.otherThan(widget.patient.id)];
    final kind = c.isDuplicate ? 'Another unknown patient' : 'An existing record';
    return AppCard(
      key: Key('identity-match-${c.id}'),
      padding: AppInsets.cardDense,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(other?.name ?? 'A record you may not open', style: context.text.sectionTitle),
              AppBadge(label: kind, color: c.isDuplicate ? colors.warningStrong : colors.info),
            ],
          ),
          if (other != null)
            Text(
              '${other.mrnLabel} · ${other.gender == Gender.other ? 'Sex not known' : other.gender.displayName} · '
              'born ${DateFormat('d MMM yyyy').format(other.dateOfBirth)}${other.dobIsEstimated ? ' (est.)' : ''}'
              '${other.nationalId.isEmpty ? '' : ' · ID ${other.nationalId}'}',
              style: context.text.body,
            ),
          Text('Why: ${c.reasons.join('; ')}', style: context.text.caption),
          const SizedBox(height: AppSpacing.sm),
          if (_dismissing == c.id) ...[
            TextField(
              key: const Key('identity-match-note'),
              controller: _note,
              minLines: 1,
              maxLines: null,
              decoration: const InputDecoration(labelText: 'Why they are not the same person *'),
            ),
            const SizedBox(height: AppSpacing.sm),
          ],
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              if (other != null && _can(AppPermissions.mergePatient))
                FilledButton.icon(
                  key: Key('identity-match-merge-${c.id}'),
                  onPressed: _busy ? null : () => _merge(c, other),
                  icon: const Icon(LucideIcons.gitMerge, size: AppDimensions.iconSm),
                  label: const Text('Merge'),
                ),
              if (_can(AppPermissions.editEncounter))
                OutlinedButton(
                  key: Key('identity-match-dismiss-${c.id}'),
                  onPressed: _busy
                      ? null
                      : () => _dismissing == c.id ? _dismiss(c) : setState(() => _dismissing = c.id),
                  child: Text(_dismissing == c.id ? 'Not the same person: save' : 'Not the same person'),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
