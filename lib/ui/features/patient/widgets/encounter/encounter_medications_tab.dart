import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../../data/models/app_permissions.dart';
import '../../../../../data/models/clinical_service.dart';
import '../../../../../data/models/patient.dart';
import '../medication_chart_widget.dart';
import '../prescription_list_widget.dart';
import '../../controllers/medication_controller.dart';
import '../../../auth/controllers/auth_controller.dart';
import '../../../workspace/widgets/patient_scope.dart';
import '../../../../design_system/design_system.dart';

/// What the patient is being given here, and what they are going home with:
/// two panes, one at a time, chosen on the pane's own header row.
///
/// They were stacked - the chart above, the prescriptions below - and each
/// took room from the other: the chart got two rows on a laptop. Now the
/// chart has the whole tab, and so does the list. The ER and the wards open
/// on Given here; an OPD visit, which mostly prescribes, on Take home. The
/// choice lives on the chart's controller, so it survives the encounter
/// view being rebuilt on a tab switch.
///
/// MedicationChartWidget fills whatever box it is given and scrolls inside
/// it; it is never put in a page that also scrolls, where a drag over it
/// would move one and not the other.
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

  /// The viewer's own permission, or none when nobody is signed in.
  static bool _can(String permission) =>
      Get.isRegistered<AuthController>() && Get.find<AuthController>().can(permission);

  @override
  Widget build(BuildContext context) {
    final medCtrl = PatientScope.medicationsOf(context);
    final fallback = encounter.type == ServiceType.opd
        ? MedicationPane.home
        : MedicationPane.ward;
    return Obx(() {
      final pane = medCtrl.pane.value ?? fallback;
      final visit = medCtrl.orders.where(
        (o) => o.encounterId == encounter.id && o.isLive,
      );
      final givenHere = visit.where((o) => !o.isPrescription).length;
      final takeHome = visit.where((o) => o.isPrescription).length;
      final switcher = AppTabBar<MedicationPane>(
        tabKey: const Key('medication-pane'),
        // As wide as its two labels, so the rest of the header row fits
        // beside it.
        fitContent: true,
        selectedValue: pane,
        items: [
          AppTabItem(
            value: MedicationPane.ward,
            label: givenHere == 0 ? 'Given here' : 'Given here ($givenHere)',
            icon: LucideIcons.pill,
          ),
          AppTabItem(
            value: MedicationPane.home,
            label: takeHome == 0 ? 'Take home' : 'Take home ($takeHome)',
            icon: LucideIcons.fileText,
          ),
        ],
        onSelected: (p) => medCtrl.pane.value = p,
      );

      if (pane == MedicationPane.ward) {
        return MedicationChartWidget(
          patientId: patient.id,
          encounterId: encounter.id,
          planId: '',
          canPrescribe: canEdit && _can(AppPermissions.prescribeMedication),
          canModify: canEdit && _can(AppPermissions.modifyMedicationOrder),
          canAdminister: canEdit && _can(AppPermissions.administerMedication),
          isErEncounter: encounter.type == ServiceType.er,
          leading: switcher,
        );
      }
      return SingleChildScrollView(
        child: PrescriptionListWidget(
          patientId: patient.id,
          encounterId: encounter.id,
          canPrescribe: canEdit && _can(AppPermissions.prescribeMedication),
          leading: switcher,
        ),
      );
    });
  }
}
