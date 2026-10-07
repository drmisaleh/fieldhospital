import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/models/medication_models.dart';
import '../../../../data/services/database_service.dart';
import '../../../design_system/design_system.dart';
import '../controllers/medication_controller.dart';

/// Corrects a charted dose: what really happened, and why
/// (amend_medication_administration). A dose charted on the wrong patient
/// or never given is "Entered in error", and its slot can be charted again.
/// Every correction is kept, and listed here.
///
/// There was no way to do this: the amend method had no caller, though the
/// "already charted" message told nurses to amend the record.
class AmendDoseDialog extends StatefulWidget {
  final MedicationOrder order;
  final MedicationAdministrationRecord record;
  final MedicationController controller;

  const AmendDoseDialog({
    super.key,
    required this.order,
    required this.record,
    required this.controller,
  });

  static Future<bool?> show(
    BuildContext context, {
    required MedicationOrder order,
    required MedicationAdministrationRecord record,
    required MedicationController controller,
  }) =>
      showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => AmendDoseDialog(order: order, record: record, controller: controller),
      );

  /// What a dose may be corrected to.
  static const choices = [
    AdministrationStatus.enteredInError,
    AdministrationStatus.given,
    AdministrationStatus.delayed,
    AdministrationStatus.refused,
    AdministrationStatus.held,
    AdministrationStatus.notAvailable,
    AdministrationStatus.missed,
  ];

  @override
  State<AmendDoseDialog> createState() => _AmendDoseDialogState();
}

class _AmendDoseDialogState extends State<AmendDoseDialog> {
  AdministrationStatus? _to;
  final _reason = TextEditingController();
  late final TextEditingController _dose = TextEditingController(text: widget.record.doseGiven ?? '');
  bool _saving = false;
  String? _error;
  late final Future<List<DoseAmendment>> _history =
      Get.find<DatabaseService>().getDoseAmendments(widget.record.id).catchError((_) => <DoseAmendment>[]);

  @override
  void dispose() {
    _reason.dispose();
    _dose.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final to = _to;
    if (to == null) {
      setState(() => _error = 'Choose what really happened.');
      return;
    }
    if (_reason.text.trim().isEmpty) {
      setState(() => _error = 'Say why the record is wrong.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.controller.amendAdministration(
        adminId: widget.record.id,
        to: to,
        reason: _reason.text.trim(),
        doseGiven: to.countsAsAdministered ? _dose.text.trim() : null,
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = e is StateError ? e.message : '$e';
      });
      return;
    }
    if (mounted) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final text = context.text;
    final r = widget.record;
    final at = r.administeredTime ?? r.createdAt;
    return AppDialog(
      key: const Key('amend-dose-dialog'),
      title: 'Amend ${widget.order.medicationName}',
      subtitle: 'Charted ${r.status.displayName.toLowerCase()} at ${DateFormat('d MMM HH:mm').format(at)}'
          '${r.doseGiven == null ? '' : ' · ${r.doseGiven} ${r.administeredDoseUnit ?? ''}'.trimRight()}',
      icon: LucideIcons.filePen,
      maxWidth: AppDimensions.dialogMedium,
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton.icon(
          key: const Key('amend-dose-save'),
          onPressed: _saving ? null : _save,
          icon: const Icon(LucideIcons.check, size: AppDimensions.iconSm),
          label: Text(_saving ? 'Saving…' : 'Amend'),
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('What really happened', style: text.label),
          const SizedBox(height: AppSpacing.xs),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              for (final s in AmendDoseDialog.choices)
                if (s != r.status || s.countsAsAdministered)
                  ChoiceChip(
                    key: ValueKey('amend-to-${s.name}'),
                    label: Text(s.displayName),
                    selected: _to == s,
                    onSelected: (_) => setState(() {
                      _to = s;
                      _error = null;
                    }),
                  ),
            ],
          ),
          if (_to?.countsAsAdministered ?? false) ...[
            const SizedBox(height: AppSpacing.md),
            TextField(
              key: const Key('amend-dose-amount'),
              controller: _dose,
              decoration: InputDecoration(
                labelText: 'Dose given',
                suffixText: r.administeredDoseUnit ?? widget.order.unit,
                isDense: true,
              ),
            ),
          ],
          const SizedBox(height: AppSpacing.md),
          TextField(
            key: const Key('amend-dose-reason'),
            controller: _reason,
            maxLines: 2,
            decoration: const InputDecoration(
              labelText: 'Why the record is wrong *',
              hintText: 'e.g. charted on the wrong patient; the dose was refused, not given',
              isDense: true,
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: AppSpacing.sm),
            Text(_error!, key: const Key('amend-dose-error'), style: text.bodySmall.copyWith(color: colors.danger)),
          ],
          FutureBuilder<List<DoseAmendment>>(
            future: _history,
            builder: (context, snap) {
              final history = snap.data ?? const <DoseAmendment>[];
              if (history.isEmpty) return const SizedBox.shrink();
              return Padding(
                padding: const EdgeInsets.only(top: AppSpacing.lg),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Earlier corrections', style: text.label),
                    const SizedBox(height: AppSpacing.xs),
                    for (final a in history)
                      Padding(
                        padding: const EdgeInsets.only(bottom: AppSpacing.xs),
                        child: Text(
                          '${DateFormat('d MMM HH:mm').format(a.amendedAt)} · '
                          '${a.fromStatus.displayName} → ${a.toStatus.displayName}'
                          '${a.amendedByName == null ? '' : ' by ${a.amendedByName}'}: ${a.reason}',
                          style: text.bodySmall,
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}
