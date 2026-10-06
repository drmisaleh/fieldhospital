import 'package:flutter/material.dart';

import '../../../../data/models/clinical_module.dart';
import '../../../../data/models/clinical_service.dart';
import '../../../../data/models/patient.dart';
import 'burns_tab.dart';
import 'maternity/maternity_tab.dart';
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
/// Only modules whose definition names a tab should reach here, so anything
/// without one is a bug rather than a blank page - but every module has a
/// page today, and the switch is exhaustive, so a new module that forgets one
/// fails to compile rather than throwing in a clinician's face.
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
    switch (module) {
      case ClinicalModule.maternity:
        return MaternityTab(patient: patient, encounter: encounter);
      case ClinicalModule.stomaClosure:
        return StomaPathwayTab(patient: patient, encounter: encounter);
      case ClinicalModule.stumpRevision:
        return StumpPathwayTab(patient: patient, encounter: encounter);
      case ClinicalModule.burns:
        return BurnsTab(patient: patient, encounter: encounter);
      case ClinicalModule.trauma:
        return TraumaTab(patient: patient, encounter: encounter);
      case ClinicalModule.pediatrics:
        return PediatricsTab(patient: patient, encounter: encounter);
      case ClinicalModule.physiotherapy:
        return PhysioPathwayTab(patient: patient, encounter: encounter);
      case ClinicalModule.mhpss:
        return MhpssPathwayTab(patient: patient, encounter: encounter);
    }
  }
}
