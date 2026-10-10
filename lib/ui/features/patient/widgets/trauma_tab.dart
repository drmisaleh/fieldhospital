import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../../data/models/clinical_module.dart';
import '../../../../data/models/clinical_service.dart';
import '../../../../data/models/patient.dart';
import '../../../../data/services/database_service.dart';
import '../../../design_system/design_system.dart';
import '../controllers/patient_controller.dart';
import 'checkpoint_forms/encounter_checkpoint_forms_card.dart';
import 'trauma/injury_list_card.dart';
import 'trauma/primary_survey_card.dart';

/// The Trauma module's chart tab: the same records the ER wrote, carried
/// through the stay (docs/trauma-assessment-design.md, phase 5).
///
/// This visit's primary surveys and injuries, recorded and edited here as
/// in the ER; below them, read-only, what the ER visit the patient was
/// admitted from found, since the wounded are surveyed and mapped there;
/// and the trauma care prompts - the tertiary survey - to start.
///
/// It once held dropdowns and a checklist that were never saved, and an
/// injury map with a save button of its own; each record now saves as it
/// is made.
class TraumaTab extends StatefulWidget {
  final Patient patient;
  final ClinicalService encounter;

  const TraumaTab({super.key, required this.patient, required this.encounter});

  @override
  State<TraumaTab> createState() => _TraumaTabState();
}

class _TraumaTabState extends State<TraumaTab> {
  ClinicalService? _cameFrom;

  @override
  void initState() {
    super.initState();
    _loadCameFrom();
  }

  @override
  void didUpdateWidget(covariant TraumaTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.encounter.parentEncounterId !=
        widget.encounter.parentEncounterId) {
      _loadCameFrom();
    }
  }

  /// The visit this one was opened from (the ER visit of an admission).
  Future<void> _loadCameFrom() async {
    final parentId = widget.encounter.parentEncounterId;
    if (parentId == null || !Get.isRegistered<DatabaseService>()) {
      if (mounted) setState(() => _cameFrom = null);
      return;
    }
    final parent = await Get.find<DatabaseService>().getEncounterById(parentId);
    if (mounted) setState(() => _cameFrom = parent);
  }

  @override
  Widget build(BuildContext context) {
    final cameFrom = _cameFrom;
    final where = cameFrom?.type == ServiceType.er ? 'in the ER' : 'before';
    return SingleChildScrollView(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PrimarySurveyCard(encounter: widget.encounter),
          const SizedBox(height: AppSpacing.lg),
          InjuryListCard(
            key: const Key('trauma-tab-injuries'),
            encounter: widget.encounter,
          ),
          if (cameFrom != null) ...[
            const SizedBox(height: AppSpacing.lg),
            PrimarySurveyCard(
              key: const Key('trauma-tab-came-from-surveys'),
              encounter: cameFrom,
              canEdit: false,
              title: 'Primary surveys $where',
            ),
            const SizedBox(height: AppSpacing.lg),
            InjuryListCard(
              key: const Key('trauma-tab-came-from-injuries'),
              encounter: cameFrom,
              canEdit: false,
              title: 'Injuries found $where',
            ),
          ],
          // The care prompts read the chart's controllers, which the app
          // always has and a bare host may not.
          if (Get.isRegistered<DatabaseService>() &&
              Get.isRegistered<PatientController>()) ...[
            const SizedBox(height: AppSpacing.lg),
            EncounterCheckpointForms(
              encounter: widget.encounter,
              module: ClinicalModule.trauma,
              showWhenEmpty: true,
            ),
          ],
        ],
      ),
    );
  }
}
