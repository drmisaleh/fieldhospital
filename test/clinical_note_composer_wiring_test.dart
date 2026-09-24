// Wiring the composer into the chart.
//
// Until this, every part of the note lifecycle — signing, addenda, retraction,
// the version trail, the cosign queue — existed in the database and was
// reachable from nothing a clinician could press. Seven migrations of
// behaviour with no way in.
//
// These pin the two things the wiring has to get right:
//
//   * The composer is reachable from a note, whatever its status. A signed
//     note is where an addendum starts; a retracted one still wants reading.
//   * The old Edit button is gone from a signed note. It opens a form that
//     saves through an UPDATE, which RLS now refuses — offering it is a dead
//     end that looks like a way forward.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/clinical_entry.dart';

String cardSource() => File(
  'lib/ui/features/patient/widgets/encounter/timeline/'
  'encounter_clinical_entry_card.dart',
).readAsStringSync();

String sheetSource() => File(
  'lib/ui/features/patient/widgets/clinical_note_composer_sheet.dart',
).readAsStringSync();

/// The condition on the per-type form's Edit button, in both action rows.
final RegExp _editGuard = RegExp(
  r'if \(canEdit &&\s*entry\.status\.isEditable &&\s*!composerAuthorsType\(entry\.type\)\)',
);

void main() {
  group('1. the composer is reachable from a note', () {
    test('both the card and its detail sheet open it', () {
      final source = cardSource();

      expect(source, contains('ClinicalNoteComposerSheet.show'));
      expect(
        RegExp('ClinicalNoteComposerSheet.show').allMatches(source).length,
        greaterThanOrEqualTo(2),
        reason:
            'the compact card and the expanded detail sheet are separate '
            'action rows and both need the way in',
      );
    });

    test('it is not gated on the note being editable', () {
      final source = cardSource();

      // The open-composer button sits outside any status condition: a signed
      // note is exactly where an addendum starts.
      final opener = source.indexOf("key: const Key('entry-open-composer')");
      expect(opener, greaterThan(-1));

      final guarded = _editGuard.firstMatch(source)?.start ?? -1;
      expect(
        guarded,
        greaterThan(opener),
        reason:
            'the status guard belongs to the Edit button that follows, '
            'not to the composer',
      );
    });
  });

  group('2. the dead-end Edit button is gone', () {
    test('structured editing is offered only on a draft', () {
      final source = cardSource();

      // A signed note is immutable and the server refuses the update, so an
      // Edit button on one leads nowhere.
      expect(source, matches(_editGuard));
      expect(
        RegExp(r'if \(canEdit\)\s*\n\s*IconButton').hasMatch(source),
        isFalse,
        reason: 'an unguarded Edit button would offer a save RLS refuses',
      );
    });

    test('and only for the types the composer does not author', () {
      final source = cardSource();

      // For a narrative note the composer beside the Edit button is the
      // editor; a second way in that saves without provenance or a
      // checkpoint would be the split this build is closing.
      expect(
        _editGuard.allMatches(source).length,
        2,
        reason: 'the compact card and the detail sheet each guard their Edit',
      );
    });
  });

  group('3. the sheet refuses what the server refuses', () {
    test('an addendum only on a signed, non-addendum note', () {
      final source = sheetSource();

      expect(
        source,
        contains('widget.note.status == ClinicalNoteStatus.signed'),
      );
      expect(
        source,
        contains('!widget.note.isAddendum'),
        reason:
            'a chain of addenda would have to be walked to know what '
            'the note says',
      );
    });

    test('retraction needs the permission and an un-retracted note', () {
      final source = sheetSource();

      expect(source, contains('AppPermissions.amendClinicalNote'));
      expect(source, contains('!widget.note.status.isRetracted'));
    });

    test('both acts require a reason the dialog will not let be empty', () {
      // Read with line breaks collapsed: this is asserting a behaviour, and
      // it should not fail the next time dart format decides to wrap the
      // expression differently.
      final composer = File(
        'lib/ui/features/patient/widgets/clinical_note_composer.dart',
      ).readAsStringSync().replaceAll(RegExp(r'\s+'), ' ');

      expect(composer, contains('_askForReason'));
      expect(
        composer,
        contains('text.isEmpty ? null :'),
        reason: 'the confirm button stays disabled until a reason is typed',
      );
    });

    test('leaving checkpoints, so typing is not left on the device', () {
      // The composer's timer will not fire once the sheet is gone.
      expect(sheetSource(), contains('_controller.checkpointNow()'));
      expect(sheetSource(), contains('PopScope'));
    });

    test('the controller is disposed with the sheet', () {
      expect(sheetSource(), contains('_controller.onClose()'));
    });
  });

  group('4. a note says what state it is in', () {
    test('anything not plainly signed is called out on the card', () {
      final source = cardSource();

      expect(source, contains('_clinicalEntryStatusChip'));
      expect(
        source,
        contains('entry.status != ClinicalNoteStatus.signed'),
        reason:
            "an unsigned note is somebody's unfinished work, not a "
            'record, and that is the first thing worth knowing',
      );
    });

    test('in words, not by colour alone', () {
      // §50: clinical information must survive a sunlit tent and a reader who
      // cannot distinguish the palette.
      expect(cardSource(), contains("'ENTERED IN ERROR'"));
      expect(cardSource(), contains('entry.status.displayName.toUpperCase()'));
    });

    test('an addendum is marked as one', () {
      expect(cardSource(), contains('entry.isAddendum'));
    });

    test('the status names come from the model, not the widget', () {
      // So the chart and the composer cannot drift apart.
      expect(ClinicalNoteStatus.draft.displayName, equals('Draft'));
      expect(
        ClinicalNoteStatus.enteredInError.displayName,
        equals('Entered in error'),
      );
    });
  });
}
