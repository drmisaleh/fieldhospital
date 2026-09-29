import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The app's accent - buttons, selections, focused borders - is
/// AppTheme.action. The same blue as a literal is one hue of a set that means
/// something (a status, a category, a preset, a chart line) and must not move
/// when the accent does; these are the files that keep one, and how many.
/// Anything else is the accent written out again.
void main() {
  const identityHues = {
    'admin/views/user_management_view.dart': 1, // audit "update"
    'mci/widgets/mci_encounter_orders_disposition_tab.dart': 1, // fluid preset
    'patient/views/er_encounter_view.dart': 1, // triage: expectant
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

  test('the accent is written as AppTheme.action', () {
    final found = <String, int>{};
    const root = 'lib/ui/features/';
    for (final file in Directory('lib/ui').listSync(recursive: true).whereType<File>()) {
      if (!file.path.endsWith('.dart')) continue;
      final n = RegExp('0xFF2563EB', caseSensitive: false)
          .allMatches(file.readAsStringSync())
          .length;
      if (n > 0) found[file.path.replaceFirst(root, '')] = n;
    }
    expect(found, identityHues);
  });
}
