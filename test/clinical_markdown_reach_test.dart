// Phase 6: where markdown applies, and where it deliberately does not.
//
// The decision this locks in is that narrative fields get styled and short
// structured ones do not. Left undecided it becomes ad hoc — some fields
// styling a stray asterisk and some not, with no rule anyone can state.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Files that compose clinical prose and should style it as it is typed.
const _narrativeSurfaces = <String>[
  'lib/ui/features/patient/widgets/clinical_note_composer.dart',
  'lib/ui/features/patient/widgets/opd/opd_soap_note_section.dart',
];

String read(String path) => File(path).readAsStringSync();

void main() {
  group('narrative fields are styled', () {
    for (final path in _narrativeSurfaces) {
      test('${path.split('/').last} uses the styling controller', () {
        expect(
          read(path),
          contains('SmartTextEditingController('),
          reason: '$path composes clinical prose and should style it',
        );
      });
    }
  });

  group('the rule is written down where it will be read', () {
    test('the controller says which fields it is for', () {
      final source = read(
        'lib/ui/features/patient/widgets/smart_tools/'
        'smart_text_editing_controller.dart',
      ).replaceAll(RegExp(r'\s+'), ' ');

      // Not a style check: without this, the next person adding a field has
      // no way to know whether it should be styled, and the answer drifts.
      expect(source, contains('Which fields should use this'));
    });
  });

  group('short structured fields are left alone', () {
    // Spot-checks rather than an exhaustive sweep: these are fields where a
    // clinician types a reason or a code, not prose.
    const shortFields = <String>[
      'lib/ui/features/patient/widgets/administer_medication_dialog.dart',
      'lib/ui/features/patient/widgets/diagnosis_form_dialog.dart',
      'lib/ui/features/patient/widgets/discharge_encounter_dialog.dart',
    ];

    for (final path in shortFields) {
      test('${path.split('/').last} stays plain', () {
        expect(
          read(path),
          isNot(contains('SmartTextEditingController')),
          reason: 'markdown in a short reason field is noise',
        );
      });
    }
  });
}
