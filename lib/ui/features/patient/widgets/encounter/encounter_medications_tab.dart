import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../../../data/models/clinical_service.dart';
import '../../../../../data/models/patient.dart';
import '../../controllers/medication_controller.dart';
import '../medication_chart_widget.dart';
import '../prescription_list_widget.dart';
import '../../../workspace/widgets/patient_scope.dart';

/// What the patient is being given here, and what they are going home with.
///
/// The two are stacked panes rather than one scrolling page.
/// MedicationChartWidget fills whatever box it is given and scrolls inside it
/// - that is its own layout, a header and tabs above a scrolling body.
/// Putting it in a page that also scrolled meant two scrollables on one axis,
/// and Flutter does not chain between them: a drag anywhere over the chart
/// moved the chart and left the page still, so the prescriptions underneath
/// were awkward to reach. It was given a hard 720px box, which on a tablet is
/// most of the screen.
///
/// So the chart takes the room that is left and scrolls itself, the list
/// takes what it needs up to [_listPaneShare] of the tab and scrolls within
/// that, and neither one sits inside the other.
class EncounterMedicationsTab extends StatelessWidget {
  final Patient patient;
  final ClinicalService encounter;
  final bool canEdit;

  const EncounterMedicationsTab({
    super.key,
    required this.patient,
    required this.encounter,
    required this.canEdit,
  });

  /// The most of the tab the prescription list may take before it starts
  /// scrolling inside its own pane, leaving the rest to the chart.
  static const double _listPaneShare = 0.35;

  @override
  Widget build(BuildContext context) {
    final isEr = encounter.type == ServiceType.er;
    final prescriptions = PrescriptionListWidget(
      patientId: patient.id,
      encounterId: encounter.id,
      canPrescribe: canEdit,
      isErEncounter: isEr,
    );
    final chart = MedicationChartWidget(
      patientId: patient.id,
      encounterId: encounter.id,
      planId: '',
      isPhysician: canEdit,
      isErEncounter: isEr,
    );

    // The ER and the wards chart doses given here first, and list what goes
    // home below. An OPD visit prescribes to take home; its chart shows only
    // once a dose is ordered to be given in clinic (a STAT injection, say).
    final isOpd = encounter.type == ServiceType.opd &&
        true;
    if (!isOpd) {
      return _panes(chart: chart, list: prescriptions, chartFirst: true);
    }

    final medCtrl = PatientScope.medicationsOf(context);
    return Obx(() {
      final givenHere = medCtrl.orders
          .any((o) => o.encounterId == encounter.id && !o.isPrescription);
      if (!givenHere) {
        // Nothing was given in clinic, so the list is the whole tab and can
        // have all of it.
        return SingleChildScrollView(child: prescriptions);
      }
      return _panes(chart: chart, list: prescriptions, chartFirst: false);
    });
  }

  Widget _panes({
    required Widget chart,
    required Widget list,
    required bool chartFirst,
  }) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final listPane = ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: constraints.maxHeight * _listPaneShare,
          ),
          // Sized to the list when it is short, capped when it is long: a
          // handful of take-home drugs should not hold a third of the screen
          // whether it needs it or not.
          child: SingleChildScrollView(child: list),
        );
        final chartPane = Expanded(child: chart);

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: chartFirst
              ? [chartPane, const SizedBox(height: 16), listPane]
              : [listPane, const SizedBox(height: 16), chartPane],
        );
      },
    );
  }
}
