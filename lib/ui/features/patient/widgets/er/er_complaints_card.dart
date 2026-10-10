import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../../data/models/clinical_module.dart';
import '../../../../../data/models/clinical_service.dart';
import '../../../../../data/models/patient.dart';
import '../../../../../data/models/presenting_complaint.dart';
import '../../../../design_system/design_system.dart';
import '../../../common/widgets/presenting_complaint_picker.dart';
import '../../controllers/patient_controller.dart';

/// Why the patient came, on the ER chart (docs/presenting-complaints-design.md):
/// the complaints the desk picked, in order, with their detail - a
/// confidential one named here, where only those who may open the chart see
/// it - and, for whoever may edit the visit, a correction.
///
/// A visit registered before the list, or with the complaint typed, shows the
/// typed line.
class ErComplaintsCard extends StatefulWidget {
  final ClinicalService encounter;
  final Patient patient;
  final bool canEdit;

  const ErComplaintsCard({
    super.key,
    required this.encounter,
    required this.patient,
    this.canEdit = false,
  });

  @override
  State<ErComplaintsCard> createState() => _ErComplaintsCardState();
}

class _ErComplaintsCardState extends State<ErComplaintsCard> {
  late Stream<List<EncounterComplaint>> _complaints;

  @override
  void initState() {
    super.initState();
    _complaints = Get.find<PatientController>().encounterComplaintsOf(
      widget.encounter.id,
    );
  }

  @override
  void didUpdateWidget(covariant ErComplaintsCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.encounter.id != widget.encounter.id) {
      _complaints = Get.find<PatientController>().encounterComplaintsOf(
        widget.encounter.id,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = Get.find<PatientController>();
    return StreamBuilder<List<EncounterComplaint>>(
      stream: _complaints,
      builder: (context, snap) {
        final rows = snap.data ?? const <EncounterComplaint>[];
        return AppCard(
          key: const Key('er-complaints'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AppSectionHeader(
                title: 'Presenting complaint',
                icon: LucideIcons.messageSquareText,
                tintTitle: false,
                trailing: widget.canEdit
                    ? TextButton.icon(
                        key: const Key('er-complaints-edit'),
                        style: AppButtonStyles.dense(),
                        icon: const Icon(
                          LucideIcons.pencil,
                          size: AppDimensions.iconXs,
                        ),
                        label: const Text('Correct'),
                        onPressed: () => _EditComplaintsDialog.show(
                          context,
                          encounter: widget.encounter,
                          patient: widget.patient,
                          current: rows,
                        ),
                      )
                    : null,
              ),
              const SizedBox(height: AppSpacing.xs),
              Obx(() {
                ctrl.presentingComplaints.length;
                return _ComplaintLines(
                  rows: rows,
                  catalog: ctrl.complaintCatalog,
                  typed: widget.encounter.chiefComplaint,
                );
              }),
            ],
          ),
        );
      },
    );
  }
}

class _ComplaintLines extends StatelessWidget {
  final List<EncounterComplaint> rows;
  final PresentingComplaintCatalog catalog;
  final String? typed;

  const _ComplaintLines({
    required this.rows,
    required this.catalog,
    required this.typed,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    if (rows.isEmpty) {
      final line = typed?.trim() ?? '';
      return Text(
        line.isEmpty ? 'Not recorded' : line,
        key: const Key('er-complaints-typed'),
        style: line.isEmpty
            ? context.text.bodySmall.copyWith(color: colors.textFaint)
            : context.text.body,
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (i, c) in rows.indexed)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.xxs),
            child: Wrap(
              spacing: AppSpacing.xs,
              runSpacing: AppSpacing.xxs,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  c.code == null
                      ? (c.detail ?? '')
                      : (catalog.byCode(c.code!)?.name ?? c.code!),
                  style: i == 0 ? context.text.cardTitle : context.text.body,
                ),
                if (c.code != null && c.detail != null)
                  Text(c.detail!, style: context.text.bodySmall),
                if (i == 0 && rows.length > 1)
                  AppBadge.neutral(context, 'Main'),
                if (c.code != null &&
                    catalog.byCode(c.code!)?.confidential == true)
                  AppBadge(
                    label: 'Confidential',
                    color: colors.dangerStrong,
                    icon: LucideIcons.eyeOff,
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

/// Corrects the visit's complaints: the same picker as the desk, and the
/// modules the new complaints add that the chart does not have yet - never
/// one a clinician took off.
class _EditComplaintsDialog extends StatefulWidget {
  final ClinicalService encounter;
  final Patient patient;
  final List<EncounterComplaint> current;

  const _EditComplaintsDialog({
    required this.encounter,
    required this.patient,
    required this.current,
  });

  static Future<void> show(
    BuildContext context, {
    required ClinicalService encounter,
    required Patient patient,
    required List<EncounterComplaint> current,
  }) => showAppDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _EditComplaintsDialog(
      encounter: encounter,
      patient: patient,
      current: current,
    ),
  );

  @override
  State<_EditComplaintsDialog> createState() => _EditComplaintsDialogState();
}

class _EditComplaintsDialogState extends State<_EditComplaintsDialog> {
  late final PatientController _ctrl = Get.find<PatientController>();
  late List<EncounterComplaint> _value = widget.current;
  Set<ClinicalModule> _unticked = const {};
  bool _saving = false;

  /// What the picked complaints add that the chart does not carry and no
  /// clinician took off; what they suggest is offered on the chart instead.
  ComplaintModules get _modules {
    final onChart = _ctrl.modulesFor(widget.encounter, widget.patient).toSet();
    final all = _ctrl.complaintCatalog.modulesFor(
      _value.map((c) => c.code).whereType<String>(),
      service: widget.encounter.type,
      patient: widget.patient,
    );
    return ComplaintModules(
      attach: [
        for (final m in all.attach)
          if (!onChart.contains(m) &&
              widget.encounter.moduleSources[m.wire] != ModuleSource.removed)
            m,
      ],
    );
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    final ok = await _ctrl.setEncounterComplaints(
      widget.encounter.id,
      _value,
      addModules: _modules.attach.where((m) => !_unticked.contains(m)).toList(),
    );
    if (!mounted) return;
    setState(() => _saving = false);
    if (ok) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return AppDialog(
      title: 'Correct the presenting complaint',
      subtitle:
          'Replaces what the desk recorded. The change is kept in the visit\'s audit trail.',
      icon: LucideIcons.messageSquareText,
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const Key('er-complaints-save'),
          onPressed: _saving ? null : _save,
          child: Text(_saving ? 'Saving…' : 'Save'),
        ),
      ],
      child: Obx(() {
        _ctrl.presentingComplaints.length;
        _ctrl.complaintModuleLinks.length;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PresentingComplaintPicker(
              catalog: _ctrl.complaintCatalog,
              service: widget.encounter.type,
              value: _value,
              onChanged: (next) => setState(() => _value = next),
            ),
            const SizedBox(height: AppSpacing.sm),
            PresentingComplaintModules(
              modules: _modules,
              unticked: _unticked,
              onChanged: (next) => setState(() => _unticked = next),
            ),
          ],
        );
      }),
    );
  }
}
