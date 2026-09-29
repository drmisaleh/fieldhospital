import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/patient_allergy.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/smart_tools/clinical_markdown_view.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/smart_tools/note_document.dart';

void main() {
  group('NoteDocument.replaceOrInsertSection', () {
    test('replaces body of existing Allergies section', () {
      const doc = '''## Subjective
Patient reports mild pain.

## Allergies
Old allergy notes

## Plan
Rest and analgesia.''';

      final updated = NoteDocument.replaceOrInsertSection(
        doc,
        'Allergies',
        'Penicillin - anaphylaxis (confirmed); NSAIDs (unverified)',
      );

      expect(
        updated,
        '''## Subjective
Patient reports mild pain.

## Allergies
Penicillin - anaphylaxis (confirmed); NSAIDs (unverified)

## Plan
Rest and analgesia.''',
      );
    });

    test('replaces body when heading uses alias Known Allergies', () {
      const doc = '''## Subjective
Patient reports mild pain.

## Known Allergies
None recorded

## Plan
Rest.''';

      final updated = NoteDocument.replaceOrInsertSection(
        doc,
        'Allergies',
        'NKDA',
      );

      expect(
        updated,
        '''## Subjective
Patient reports mild pain.

## Known Allergies
NKDA

## Plan
Rest.''',
      );
    });

    test('inserts Allergies section when none is present', () {
      const doc = '''## Subjective
Patient reports headache.

## Plan
Hydration.''';

      final updated = NoteDocument.replaceOrInsertSection(
        doc,
        'Allergies',
        'NKDA',
      );

      expect(updated, contains('## Allergies\nNKDA\n'));
      expect(updated.startsWith('## Subjective'), isTrue);
    });
  });

  group('ClinicalMarkdownView allergies buttons', () {
    testWidgets('renders Update Allergies and Sync buttons when header matches', (
      tester,
    ) async {
      var updateCalled = false;
      var syncCalled = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ClinicalMarkdownView(
              source: '''## Allergies
NKDA

## Plan
Continue care.''',
              collapsibleSections: true,
              onUpdateAllergies: () async {
                updateCalled = true;
              },
              onSyncAllergies: () async {
                syncCalled = true;
              },
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      final updateBtn = find.byKey(const Key('btn-header-update-allergies'));
      final syncBtn = find.byKey(const Key('btn-header-sync-allergies'));

      expect(updateBtn, findsOneWidget);
      expect(syncBtn, findsOneWidget);

      await tester.tap(updateBtn);
      await tester.pump();
      expect(updateCalled, isTrue);

      await tester.tap(syncBtn);
      await tester.pump();
      expect(syncCalled, isTrue);
    });

    testWidgets('renders Update Allergies button without sync button when onSyncAllergies is null', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ClinicalMarkdownView(
              source: '''## Allergies
Penicillin allergy''',
              collapsibleSections: true,
              onUpdateAllergies: () async {},
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.byKey(const Key('btn-header-update-allergies')), findsOneWidget);
      expect(find.byKey(const Key('btn-header-sync-allergies')), findsNothing);
    });

    testWidgets('does not render allergy buttons for non-allergy headings', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ClinicalMarkdownView(
              source: '''## Subjective
Chest pain

## Plan
ECG''',
              collapsibleSections: true,
              onUpdateAllergies: () async {},
              onSyncAllergies: () async {},
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.byKey(const Key('btn-header-update-allergies')), findsNothing);
      expect(find.byKey(const Key('btn-header-sync-allergies')), findsNothing);
    });
  });

  group('PatientAllergyProfile.noteText formatting', () {
    test('formats confirmed and unverified allergy correctly', () {
      final profile = PatientAllergyProfile(
        status: PatientAllergyStatus.hasAllergies,
        entries: [
          PatientAllergy(
            id: 'a1',
            patientId: 'p1',
            substance: 'Penicillin',
            reactions: [AllergyReaction.anaphylaxis],
            verificationStatus: AllergyVerificationStatus.confirmed,
            type: AllergyType.allergy,
            category: AllergyCategory.drug,
            recordedAt: DateTime(2026, 9, 28),
          ),
          PatientAllergy(
            id: 'a2',
            patientId: 'p1',
            substance: 'NSAIDs',
            verificationStatus: AllergyVerificationStatus.unverified,
            type: AllergyType.allergy,
            category: AllergyCategory.drug,
            recordedAt: DateTime(2026, 9, 28),
          ),
        ],
      );

      expect(
        profile.noteText,
        'Penicillin - anaphylaxis (high risk, confirmed); NSAIDs (unverified)',
      );
    });

    test('formats NKDA when status is nkda and no rows', () {
      final profile = const PatientAllergyProfile(
        status: PatientAllergyStatus.nkda,
      );
      expect(profile.noteText, 'NKDA');
    });

    test('formats unrecorded when status is unknown and no rows', () {
      final profile = const PatientAllergyProfile(
        status: PatientAllergyStatus.unknown,
      );
      expect(profile.noteText, 'Allergy status not recorded');
    });
  });
}
