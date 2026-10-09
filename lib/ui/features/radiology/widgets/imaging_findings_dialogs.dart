import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/models/app_permissions.dart';
import '../../../../data/models/clinical_action_models.dart';
import '../../../../data/models/imaging_models.dart';
import '../../../../data/services/auth_service.dart';
import '../../../../data/services/database_service.dart';
import '../../../design_system/design_system.dart';
import '../../auth/controllers/auth_controller.dart';
import 'imaging_study_picker.dart';

/// What the examining doctor recorded of an eFAST.
typedef EfastRecord = ({EfastFindings findings, String? criticalFinding, String? criticalResponse});

/// What a doctor recorded of an ultrasound they performed.
typedef UltrasoundReport = ({String findings, String? criticalFinding});

bool _signedInCan(String permission) =>
    Get.isRegistered<AuthController>() && Get.find<AuthController>().can(permission);

/// Whether the signed-in user may record an eFAST: record_bedside_imaging
/// asks perform_ultrasound and create_clinical_plan, as it places the order.
bool mayRecordEfast() =>
    _signedInCan(AppPermissions.performUltrasound) && _signedInCan(AppPermissions.createClinicalPlan);

/// Whether someone holding the permissions [can] answers for may report a
/// requested ultrasound: perform_ultrasound for the study
/// (actions_guard_imaging_order), and leave to write the order at all
/// (actions_update) - without it the report would be refused unseen.
bool mayReportUltrasound(bool Function(String permission) can) =>
    can(AppPermissions.performUltrasound) &&
    (can(AppPermissions.createClinicalPlan) || can(AppPermissions.uploadImaging));

/// Records an eFAST for [patientId]'s [encounterId]: the findings form, then
/// the study, done and signed off by the doctor who performed it
/// (record_bedside_imaging). eFAST is the ER doctor's examination; it was
/// requested of the radiographers, who do not perform ultrasound. Returns
/// whether it was recorded.
Future<bool> recordEfast(
  BuildContext context, {
  required String patientId,
  required String encounterId,
  ActionPriority priority = ActionPriority.stat,
}) async {
  final study = imagingStudyFor('us_efast');
  if (study == null) {
    AppToast.warning('eFAST', 'eFAST is not in the imaging catalog.');
    return false;
  }
  if (!mayRecordEfast()) {
    AppToast.warning('eFAST', 'eFAST is recorded by a doctor who performs ultrasound.');
    return false;
  }
  final record = await showDialog<EfastRecord>(
    context: context,
    builder: (_) => const EfastFindingsDialog(),
  );
  if (record == null) return false;
  final user = Get.isRegistered<AuthService>() ? Get.find<AuthService>().currentUser : null;
  final now = DateTime.now();
  final order = RadiologyActionOrder.fromStudy(
    study,
    patientId: patientId,
    encounterId: encounterId,
    requestedBy: user?.name,
    requestedById: user?.uid,
    createdAt: now,
    priority: priority,
    portable: true,
  ).copyWith(
    status: 'completed',
    reportSummary: record.findings.summary,
    completedAt: now,
    criticalFinding: record.criticalFinding,
    efastFindings: record.findings,
  );
  try {
    await Get.find<DatabaseService>().recordBedsideImaging(
      patientId: patientId,
      encounterId: encounterId,
      order: order,
      criticalResponse: record.criticalResponse,
    );
    AppToast.success('eFAST recorded', record.findings.summary);
    return true;
  } catch (e) {
    AppToast.error('eFAST not recorded', e is StateError ? e.message : '$e');
    return false;
  }
}

/// The eFAST findings form: each of the eight windows, then - when anything
/// is positive - whether it is a critical finding the team is alerted to,
/// and what was done about it. Pops an [EfastRecord], or null.
class EfastFindingsDialog extends StatefulWidget {
  const EfastFindingsDialog({super.key});

  @override
  State<EfastFindingsDialog> createState() => _EfastFindingsDialogState();
}

class _EfastFindingsDialogState extends State<EfastFindingsDialog> {
  final _results = <EfastWindow, EfastResult>{};
  bool? _critical;
  final _finding = TextEditingController();

  /// Whether the doctor has written the critical finding themselves: their
  /// words are not replaced by the summary as more windows are answered.
  bool _findingEdited = false;
  final _response = TextEditingController();
  String? _error;

  EfastFindings get _findings => EfastFindings(Map.of(_results));

  /// Critical unless said otherwise once anything is positive: free fluid
  /// or a pneumothorax in a trauma patient is acted on now.
  bool get _isCritical => _critical ?? _findings.positive.isNotEmpty;

  @override
  void dispose() {
    _finding.dispose();
    _response.dispose();
    super.dispose();
  }

  void _set(EfastWindow w, EfastResult r) => setState(() {
        _results[w] = r;
        _error = null;
        if (!_findingEdited && _findings.positive.isNotEmpty) {
          _finding.text = _findings.summary;
        }
      });

  void _save() {
    final findings = _findings;
    if (!findings.isComplete) {
      setState(() => _error = 'Record every window: positive, negative or indeterminate.');
      return;
    }
    final critical = _isCritical && findings.positive.isNotEmpty;
    final finding = _finding.text.trim().isEmpty ? findings.summary : _finding.text.trim();
    if (critical && _response.text.trim().isEmpty) {
      setState(() => _error = 'Say what was done about the critical finding.');
      return;
    }
    Navigator.of(context).pop((
      findings: findings,
      criticalFinding: critical ? finding : null,
      criticalResponse: critical ? _response.text.trim() : null,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final positive = _findings.positive.isNotEmpty;
    return AppDialog(
      key: const Key('efast-dialog'),
      title: 'Record eFAST findings',
      subtitle: 'Recorded and signed off by you, the examining doctor.',
      icon: LucideIcons.scanLine,
      maxWidth: AppDimensions.dialogLarge,
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(key: const Key('efast-save'), onPressed: _save, child: const Text('Record eFAST')),
      ],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final w in EfastWindow.values) ...[
            Text('${w.label} · ${w.view}', style: context.text.label.copyWith(color: colors.textPrimary)),
            const SizedBox(height: AppSpacing.xs),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [
                for (final r in EfastResult.values)
                  ChoiceChip(
                    key: Key('efast-${w.key}-${r.name}'),
                    label: Text(r.labelFor(w), softWrap: true),
                    selected: _results[w] == r,
                    showCheckmark: false,
                    color: r == EfastResult.positive
                        ? AppChip.fill(context, selected: AppColors.tint(colors.danger))
                        : null,
                    onSelected: (_) => _set(w, r),
                  ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
          ],
          if (_results.isNotEmpty)
            Text(_findings.summary, key: const Key('efast-summary'), style: context.text.body),
          if (positive) ...[
            const SizedBox(height: AppSpacing.sm),
            SwitchListTile(
              key: const Key('efast-critical'),
              contentPadding: EdgeInsets.zero,
              title: const Text('Critical finding: alert the team'),
              value: _isCritical,
              onChanged: (v) => setState(() => _critical = v),
            ),
            if (_isCritical) ...[
              TextField(
                key: const Key('efast-critical-finding'),
                controller: _finding,
                onChanged: (_) => _findingEdited = true,
                maxLines: null,
                decoration: const InputDecoration(labelText: 'Critical finding', isDense: true),
              ),
              const SizedBox(height: AppSpacing.field),
              TextField(
                key: const Key('efast-critical-response'),
                controller: _response,
                maxLines: null,
                decoration: const InputDecoration(
                  labelText: 'What was done *',
                  hintText: 'e.g. Surgeon called, to theatre',
                  isDense: true,
                ),
              ),
            ],
          ],
          if (_error != null) ...[
            const SizedBox(height: AppSpacing.sm),
            Text(_error!, key: const Key('efast-error'), style: context.text.error),
          ],
        ],
      ),
    );
  }
}

/// A doctor's report of an ultrasound they performed: what was found, and
/// any critical finding the team is alerted to. The ordering doctor signs
/// it off as any result. Pops an [UltrasoundReport], or null.
class UltrasoundReportDialog extends StatefulWidget {
  const UltrasoundReportDialog({super.key, required this.orderTitle});

  final String orderTitle;

  @override
  State<UltrasoundReportDialog> createState() => _UltrasoundReportDialogState();
}

class _UltrasoundReportDialogState extends State<UltrasoundReportDialog> {
  final _findings = TextEditingController();
  final _critical = TextEditingController();
  bool _isCritical = false;
  String? _error;

  @override
  void dispose() {
    _findings.dispose();
    _critical.dispose();
    super.dispose();
  }

  void _save() {
    final findings = _findings.text.trim();
    if (findings.isEmpty) {
      setState(() => _error = 'Record what was found.');
      return;
    }
    if (_isCritical && _critical.text.trim().isEmpty) {
      setState(() => _error = 'Say what the critical finding is: it is what the team is alerted with.');
      return;
    }
    Navigator.of(context).pop((findings: findings, criticalFinding: _isCritical ? _critical.text.trim() : null));
  }

  @override
  Widget build(BuildContext context) {
    return AppDialog(
      key: const Key('ultrasound-report-dialog'),
      title: 'Record findings',
      subtitle: widget.orderTitle,
      icon: LucideIcons.scanLine,
      maxWidth: AppDimensions.dialogMedium,
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(key: const Key('ultrasound-report-save'), onPressed: _save, child: const Text('Save report')),
      ],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            key: const Key('ultrasound-findings'),
            controller: _findings,
            minLines: 4,
            maxLines: null,
            decoration: const InputDecoration(labelText: 'Findings and impression *', alignLabelWithHint: true),
          ),
          SwitchListTile(
            key: const Key('ultrasound-critical'),
            contentPadding: EdgeInsets.zero,
            title: const Text('Critical finding: alert the team'),
            value: _isCritical,
            onChanged: (v) => setState(() => _isCritical = v),
          ),
          if (_isCritical)
            TextField(
              key: const Key('ultrasound-critical-finding'),
              controller: _critical,
              maxLines: null,
              decoration: const InputDecoration(labelText: 'Critical finding', isDense: true),
            ),
          if (_error != null) ...[
            const SizedBox(height: AppSpacing.sm),
            Text(_error!, style: context.text.error),
          ],
        ],
      ),
    );
  }
}
