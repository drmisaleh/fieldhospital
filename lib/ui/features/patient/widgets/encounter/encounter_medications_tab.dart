import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../../../data/models/clinical_service.dart';
import '../../../../../data/models/patient.dart';
import '../medication_chart_widget.dart';
import '../prescription_list_widget.dart';
import '../../../workspace/widgets/patient_scope.dart';
import '../../../../design_system/design_system.dart';

/// What the patient is being given here, and what they are going home with.
///
/// The two are stacked panes rather than one scrolling page.
/// MedicationChartWidget fills whatever box it is given and scrolls inside it
/// - that is its own layout, a header and tabs above a scrolling body.
/// Putting it in a page that also scrolled meant two scrollables on one axis,
/// and Flutter does not chain between them: a drag anywhere over the chart
/// moved the chart and left the page still, so the prescriptions underneath
/// were awkward to reach.
///
/// On the ER and the wards the chart is what is worked in, so it takes the
/// room and the prescriptions fold to one line under it ("Prescriptions  2
/// current") until opened; open, they take what they need up to
/// [_listPaneShare] of the tab and scroll within that.
class EncounterMedicationsTab extends StatefulWidget {
  final Patient patient;
  final ClinicalService encounter;
  final bool canEdit;

  const EncounterMedicationsTab({
    super.key,
    required this.patient,
    required this.encounter,
    required this.canEdit,
  });

  @override
  State<EncounterMedicationsTab> createState() => _EncounterMedicationsTabState();
}

class _EncounterMedicationsTabState extends State<EncounterMedicationsTab> {
  /// The most of the tab the open prescription list may take before it
  /// scrolls inside its own pane, leaving the rest to the chart.
  static const double _listPaneShare = 0.4;

  bool _prescriptionsOpen = false;

  @override
  Widget build(BuildContext context) {
    final patient = widget.patient;
    final encounter = widget.encounter;
    final isEr = encounter.type == ServiceType.er;
    final chart = MedicationChartWidget(
      patientId: patient.id,
      encounterId: encounter.id,
      planId: '',
      isPhysician: widget.canEdit,
      isErEncounter: isEr,
    );

    // The ER and the wards chart doses given here first, and list what goes
    // home below. An OPD visit prescribes to take home; its chart shows only
    // once a dose is ordered to be given in clinic (a STAT injection, say).
    final isOpd = encounter.type == ServiceType.opd;
    if (!isOpd) {
      return _panes(
        chart: chart,
        list: PrescriptionListWidget(
          patientId: patient.id,
          encounterId: encounter.id,
          canPrescribe: widget.canEdit,
          expanded: _prescriptionsOpen,
          onToggle: () => setState(() => _prescriptionsOpen = !_prescriptionsOpen),
        ),
        chartFirst: true,
      );
    }

    final prescriptions = PrescriptionListWidget(
      patientId: patient.id,
      encounterId: encounter.id,
      canPrescribe: widget.canEdit,
    );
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
          // Sized to the list when it is short or folded, capped when it is
          // long.
          child: SingleChildScrollView(child: list),
        );
        final chartPane = Expanded(child: chart);

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: chartFirst
              ? [chartPane, const SizedBox(height: AppSpacing.sm), listPane]
              : [listPane, const SizedBox(height: AppSpacing.sm), chartPane],
        );
      },
    );
  }
}
