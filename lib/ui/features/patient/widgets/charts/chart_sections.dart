import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../../data/models/clinical_module.dart';
import '../../../../../data/models/clinical_service.dart';
import '../../../../../data/models/patient.dart';
import '../../controllers/patient_controller.dart';
import 'anthropometric_chart_widget.dart';
import 'blood_glucose_chart_widget.dart';
import 'bowel_function_chart_widget.dart';
import 'fetal_heart_rate_chart_widget.dart';
import 'fluid_balance_widget.dart';
import 'quick_look_widget.dart';
import 'stump_measurement_chart_widget.dart';
import 'vitals_chart_widget.dart';
import 'lab_flowsheet_widget.dart';

/// What a section of the Charts tab is handed.
class ChartSectionArgs {
  final Patient patient;
  final ClinicalService encounter;
  final bool canEdit;
  final PatientController patientCtrl;

  const ChartSectionArgs({
    required this.patient,
    required this.encounter,
    required this.canEdit,
    required this.patientCtrl,
  });
}

/// One section of the Charts tab.
///
/// A descriptor rather than an enum, which is the whole point: a module can
/// add a section without anyone editing the switch that used to list them
/// all.
class ChartSection {
  final String id;
  final String label;
  final IconData icon;

  /// The module that brings this section, or null for one every chart has.
  final ClinicalModule? module;

  final Widget Function(ChartSectionArgs args) build;

  const ChartSection({
    required this.id,
    required this.label,
    required this.icon,
    this.module,
    required this.build,
  });
}

abstract class ChartSections {
  /// The sections every chart has, in the order they are shown.
  static final List<ChartSection> core = [
    ChartSection(
      id: 'quick_look',
      label: 'Quick Look',
      icon: LucideIcons.zap,
      build: (a) => QuickLookWidget(
        patient: a.patient,
        encounter: a.encounter,
        patientCtrl: a.patientCtrl,
      ),
    ),
    ChartSection(
      id: 'vitals',
      label: 'Vitals',
      icon: LucideIcons.activity,
      build: (a) => VitalsChartWidget(
        patient: a.patient,
        encounter: a.encounter,
        canEdit: a.canEdit,
        patientCtrl: a.patientCtrl,
      ),
    ),
    ChartSection(
      id: 'anthropometric',
      label: 'Anthropometric',
      icon: LucideIcons.scale,
      build: (a) => AnthropometricChartWidget(
        patient: a.patient,
        encounter: a.encounter,
        canEdit: a.canEdit,
        patientCtrl: a.patientCtrl,
      ),
    ),
    ChartSection(
      id: 'fluid_balance',
      label: 'Fluid Balance',
      icon: LucideIcons.droplets,
      build: (a) => FluidBalanceWidget(
        patient: a.patient,
        encounter: a.encounter,
        canEdit: a.canEdit,
        patientCtrl: a.patientCtrl,
      ),
    ),
    ChartSection(
      id: 'blood_glucose',
      label: 'Blood Glucose',
      icon: LucideIcons.testTube,
      build: (a) => BloodGlucoseChartWidget(
        patient: a.patient,
        encounter: a.encounter,
        patientCtrl: a.patientCtrl,
      ),
    ),
    ChartSection(
      id: 'lab_results',
      label: 'Lab Flowsheet',
      icon: LucideIcons.flaskConical,
      build: (a) => LabFlowsheetWidget(
        patient: a.patient,
        encounter: a.encounter,
        canEdit: a.canEdit,
        patientCtrl: a.patientCtrl,
      ),
    ),
  ];

  /// The sections modules bring.
  static final List<ChartSection> module = [
    ChartSection(
      id: 'fetal_heart_rate',
      label: 'Fetal Heart Rate',
      icon: LucideIcons.heartPulse,
      module: ClinicalModule.maternity,
      build: (a) => FetalHeartRateChartWidget(
        patient: a.patient,
        patientCtrl: a.patientCtrl,
      ),
    ),
    ChartSection(
      id: 'bowel_function',
      label: 'Bowel Function',
      icon: LucideIcons.circleDot,
      module: ClinicalModule.stomaClosure,
      build: (a) => BowelFunctionChartWidget(
        patient: a.patient,
        patientCtrl: a.patientCtrl,
      ),
    ),
    ChartSection(
      id: 'stump_measurements',
      label: 'Stump Measurements',
      icon: LucideIcons.ruler,
      module: ClinicalModule.stumpRevision,
      build: (a) => StumpMeasurementChartWidget(
        patient: a.patient,
        patientCtrl: a.patientCtrl,
      ),
    ),
  ];

  /// The core sections, then whatever [modules] add - core first, always, so
  /// the tab a clinician reaches for does not move when a module is attached.
  static List<ChartSection> forModules(Iterable<ClinicalModule> modules) {
    final wanted = modules.toSet();
    return [
      ...core,
      for (final section in module)
        if (section.module != null && wanted.contains(section.module))
          section,
    ];
  }
}
