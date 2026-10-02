import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// These blues used to be the accent. The accent is now teal
/// (`context.colors.accent`, or `AppTheme.action` where there is no context;
/// see docs/design_system.md), and the literals 2563EB and 3B82F6 that remain
/// are hues of a set that means something (a status, a category, a preset, a
/// chart line) and must not move when the accent does. These are the files
/// that keep one, and how many. Anything else is the old accent written out
/// again: use the accent token instead.
void main() {
  const action = {
    'admin/views/user_management_view.dart': 1, // audit "update"
    'mci/widgets/mci_encounter_orders_disposition_tab.dart': 1, // fluid preset
    'patient/views/er_encounter_view.dart': 1, // triage: expectant
    'patient/widgets/clinical_action_center_widget.dart': 3, // ongoing: filter, sections
    'patient/views/patient_timeline_view.dart': 1, // medication "resume"
    'patient/widgets/administer_medication_dialog.dart': 1, // dose tile
    'patient/widgets/clinical_plan_form.dart': 2, // "resume", elective
    'patient/widgets/er/er_fast_disposition_bar.dart': 2, // admit to ward
    'patient/widgets/er/er_stat_orders_panel.dart': 2, // fluid presets
    'patient/widgets/fluid_order_panel.dart': 1, // warning: info
    'patient/widgets/infusion_action_dialog.dart': 1, // mode: titrate
    'patient/widgets/maternity/partograph_chart.dart': 1, // descent line
    'patient/widgets/medication_chart_widget.dart': 6, // status: active
    'patient/widgets/opd/opd_prescriptions_orders_panel.dart': 4, // presets, pending
    'patient/widgets/opd/opd_specialty_lens_card.dart': 2, // module
    'patient/widgets/opd/opd_vitals_intake_bar.dart': 1, // SpO2
    'patient/widgets/smart_tools/clinical_note_help_dialog.dart': 3, // help cards
    'patient/widgets/structured_note_body.dart': 1, // examination section
    'pharmacy/views/pharmacy_portal_view.dart': 3, // to return, changed, returned
    'pharmacy/views/pharmacy_requisitions_view.dart': 1, // approved
    'surgery/views/surgery_calendar_view.dart': 4, // called, male
  };

  // The lighter blue is mostly a meaning of its own: scheduled, admitted or
  // discharged, male, a low value, SpO2 and weight, a return, a progress note,
  // the surgeon's part of the dossier.
  const actionBright = {
    'auth/views/login_view.dart': 1, // background glow
    'common/command_palette/controllers/command_palette_controller.dart': 2, // badges
    'common/widgets/app_toast.dart': 1, // info toast
    'dashboard/views/dashboard_view.dart': 4, // admissions
    'dashboard/views/inpatient_portal_view.dart': 14, // admitted, male, scope, SBAR
    'dashboard/views/opd_portal_view.dart': 5, // visits, visit in progress
    'dashboard/widgets/care_unit_config_panels.dart': 1, // admission service
    'dashboard/widgets/dashboard_home_widgets.dart': 1, // admissions
    'dashboard/widgets/er_visit_card.dart': 2, // admitted
    'lib/ui/widgets/anthropometric_trend_chart.dart': 1, // weight
    'lib/ui/widgets/attachment_section.dart': 1, // gallery
    'lib/ui/widgets/vitals_trend_chart.dart': 1, // SpO2
    'mci/widgets/mci_encounter_orders_disposition_tab.dart': 1, // step-down bed
    'mci/widgets/previous_mci_card.dart': 1, // road traffic incident
    'patient/views/anthropometrics_form_view.dart': 1, // weight
    'patient/views/encounter_form_view.dart': 2, // inpatient, future
    'patient/views/patient_detail_view.dart': 19, // admission, discharge, male
    'patient/views/patient_list_view.dart': 2, // male
    'patient/views/patient_timeline_view.dart': 7, // stays, scheduled
    'patient/views/vitals_form_view.dart': 1, // mild pain
    'patient/widgets/charts/blood_glucose_chart_widget.dart': 2, // low
    'patient/widgets/charts/lab_flowsheet_widget.dart': 1, // comparison series palette
    'patient/widgets/charts/quick_look_widget.dart': 1, // low
    'patient/widgets/clinical_entry_history_dialog.dart': 1, // progress note
    'patient/widgets/clinical_plan_form.dart': 2, // admission, improved
    'patient/widgets/diagnosis_management_widget.dart': 1, // link order
    'patient/widgets/encounter/disposition/encounter_discharge_card.dart': 2, // admitted
    'patient/widgets/encounter/disposition/encounter_disposition_tab.dart': 2, // admitted, in progress
    'patient/widgets/encounter/encounter_compact_metrics_section.dart': 3, // temp, weight, admission
    'patient/widgets/encounter/encounter_vitals_section.dart': 2, // SpO2, weight
    'patient/widgets/encounter/overview/encounter_arrival_info_card.dart': 1, // referral
    'patient/widgets/encounter/timeline/encounter_clinical_entry_card.dart': 5, // progress note
    'patient/widgets/encounter/timeline/encounter_order_timeline_cards.dart': 3, // imaging pending
    'patient/widgets/encounter/timeline/encounter_surgical_card.dart': 5, // scheduled
    'patient/widgets/encounter/timeline/encounter_timeline_tab.dart': 1, // encounter started
    'patient/widgets/medication_action_trail_widget.dart': 1, // version chip
    'patient/widgets/medication_chart_widget.dart': 2, // scheduled
    'pharmacy/views/pharmacy_portal_view.dart': 7, // returns
    'surgery/views/surgery_calendar_view.dart': 9, // scheduled, queue
    'surgery/views/surgical_dossier_view.dart': 3, // surgeon, scheduled
    'surgery/widgets/surgical_dossier_dashboard_tab.dart': 1, // surgeon
    'surgery/widgets/surgical_dossier_module_editors.dart': 9, // surgeon
    'workspace/models/workspace_tab.dart': 1, // tab palette
  };

  Map<String, int> literals(String hex) {
    final found = <String, int>{};
    const root = 'lib/ui/features/';
    final literal = RegExp(hex, caseSensitive: false);
    for (final file in Directory('lib/ui').listSync(recursive: true).whereType<File>()) {
      if (!file.path.endsWith('.dart')) continue;
      final n = literal.allMatches(file.readAsStringSync()).length;
      if (n > 0) found[file.path.replaceFirst(root, '')] = n;
    }
    return found;
  }

  test('the accent is written as AppTheme.action', () {
    expect(literals('0xFF2563EB'), action);
  });

  test('its lighter shade is written as AppTheme.actionBright', () {
    expect(literals('0xFF3B82F6'), actionBright);
  });
}
