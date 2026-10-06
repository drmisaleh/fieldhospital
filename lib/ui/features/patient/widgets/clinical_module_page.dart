import 'package:flutter/material.dart';

import '../../../../data/models/clinical_module.dart';
import '../../../../data/models/clinical_service.dart';
import '../../../../data/models/patient.dart';
import 'burns_tab.dart';
import 'composed_module_page.dart';
import 'maternity/maternity_tab.dart';
import 'orthopaedics/orthopaedics_tab.dart';
import 'pathways/mhpss_pathway_tab.dart';
import 'pathways/physio_pathway_tab.dart';
import 'pathways/stoma_pathway_tab.dart';
import 'pathways/stump_pathway_tab.dart';
import 'pediatrics_tab.dart';
import 'trauma_tab.dart';

/// The page a module's record lives on: the chart tab it injects, and the
/// same page the OPD screen opens in a dialog. One switch, so the two can
/// never disagree about where a module's findings are written.
///
/// The switch is on the definition's page, not the module: a built-in page
/// is code, and every other module is composed. A new built-in page that
/// forgets its case fails to compile rather than throwing in a clinician's
/// face.
///
/// Each page scrolls itself, so give it a bounded height.
class ClinicalModulePage extends StatelessWidget {
  final ClinicalModule module;
  final Patient patient;
  final ClinicalService encounter;

  const ClinicalModulePage({
    super.key,
    required this.module,
    required this.patient,
    required this.encounter,
  });

  @override
  Widget build(BuildContext context) {
    switch (module.definition.page) {
      case ModulePage.maternity:
        return MaternityTab(patient: patient, encounter: encounter);
      case ModulePage.stoma:
        return StomaPathwayTab(patient: patient, encounter: encounter);
      case ModulePage.stump:
        return StumpPathwayTab(patient: patient, encounter: encounter);
      case ModulePage.burns:
        return BurnsTab(patient: patient, encounter: encounter);
      case ModulePage.trauma:
        return TraumaTab(patient: patient, encounter: encounter);
      case ModulePage.pediatrics:
        return PediatricsTab(patient: patient, encounter: encounter);
      case ModulePage.physiotherapy:
        return PhysioPathwayTab(patient: patient, encounter: encounter);
      case ModulePage.mhpss:
        return MhpssPathwayTab(patient: patient, encounter: encounter);
      case ModulePage.orthopaedics:
        return OrthopaedicsTab(patient: patient, encounter: encounter);
      case ModulePage.composed:
        return ComposedModulePage(
          module: module,
          patient: patient,
          encounter: encounter,
        );
    }
  }
}
