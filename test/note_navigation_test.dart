import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/clinical_entry.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/encounter/notes/encounter_notes_tab.dart';

ClinicalEntry _makeNote({
  required String id,
  required DateTime createdAt,
  ClinicalEntryType type = ClinicalEntryType.clinicalProgress,
}) {
  return ClinicalEntry(
    id: id,
    encounterId: 'e1',
    patientId: 'p1',
    type: type,
    authorId: 'doc1',
    authorName: 'Dr Test',
    authorRole: 'doctor',
    createdAt: createdAt,
  );
}

void main() {
  setUp(() {
    Get.reset();
  });

  group('NoteNavigationControl', () {
    testWidgets('renders nothing when there is only 1 note', (tester) async {
      final note1 = _makeNote(
        id: 'n1',
        createdAt: DateTime(2026, 9, 27, 10, 0),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: NoteNavigationControl(
              notes: [note1],
              currentNote: note1,
              onSelectNote: (_) {},
            ),
          ),
        ),
      );

      expect(find.byKey(const Key('note-navigation-control')), findsNothing);
    });

    testWidgets(
        'renders position indicator and enables navigation across multiple notes',
        (tester) async {
      final note1 = _makeNote(
        id: 'n1',
        createdAt: DateTime(2026, 9, 27, 8, 0),
      );
      final note2 = _makeNote(
        id: 'n2',
        createdAt: DateTime(2026, 9, 27, 12, 0),
      );
      final note3 = _makeNote(
        id: 'n3',
        createdAt: DateTime(2026, 9, 27, 18, 0),
      );

      final notes = [note1, note2, note3];
      String? selectedNoteId;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: NoteNavigationControl(
              notes: notes,
              currentNote: note2,
              onSelectNote: (id) => selectedNoteId = id,
              getNoteTitle: (e) => 'Note ${e.id}',
            ),
          ),
        ),
      );

      expect(find.byKey(const Key('note-navigation-control')), findsOneWidget);
      expect(find.text('2 of 3'), findsOneWidget);

      // Previous button should be enabled on note 2 -> taps to note 1
      final prevBtn = find.byKey(const Key('btn-prev-note'));
      expect(prevBtn, findsOneWidget);
      await tester.tap(prevBtn);
      await tester.pump();
      expect(selectedNoteId, 'n1');

      // Next button should be enabled on note 2 -> taps to note 3
      final nextBtn = find.byKey(const Key('btn-next-note'));
      expect(nextBtn, findsOneWidget);
      await tester.tap(nextBtn);
      await tester.pump();
      expect(selectedNoteId, 'n3');
    });

    testWidgets(
        'disables previous button on first note and next button on last note',
        (tester) async {
      final note1 = _makeNote(
        id: 'n1',
        createdAt: DateTime(2026, 9, 27, 8, 0),
      );
      final note2 = _makeNote(
        id: 'n2',
        createdAt: DateTime(2026, 9, 27, 12, 0),
      );

      final notes = [note1, note2];
      String? tappedId;

      // On first note:
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: NoteNavigationControl(
              notes: notes,
              currentNote: note1,
              onSelectNote: (id) => tappedId = id,
              getNoteTitle: (e) => 'Note ${e.id}',
            ),
          ),
        ),
      );

      expect(find.text('1 of 2'), findsOneWidget);
      await tester.tap(find.byKey(const Key('btn-prev-note')));
      await tester.pump();
      // Should not trigger since disabled
      expect(tappedId, isNull);

      // Next button should work
      await tester.tap(find.byKey(const Key('btn-next-note')));
      await tester.pump();
      expect(tappedId, 'n2');

      // Now on last note:
      tappedId = null;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: NoteNavigationControl(
              notes: notes,
              currentNote: note2,
              onSelectNote: (id) => tappedId = id,
              getNoteTitle: (e) => 'Note ${e.id}',
            ),
          ),
        ),
      );

      expect(find.text('2 of 2'), findsOneWidget);
      await tester.tap(find.byKey(const Key('btn-next-note')));
      await tester.pump();
      // Should not trigger since disabled
      expect(tappedId, isNull);

      // Prev button should work
      await tester.tap(find.byKey(const Key('btn-prev-note')));
      await tester.pump();
      expect(tappedId, 'n1');
    });

    testWidgets('opens jump dropdown menu and selects note directly',
        (tester) async {
      final note1 = _makeNote(
        id: 'n1',
        createdAt: DateTime(2026, 9, 27, 8, 0),
      );
      final note2 = _makeNote(
        id: 'n2',
        createdAt: DateTime(2026, 9, 27, 12, 0),
      );
      final note3 = _makeNote(
        id: 'n3',
        createdAt: DateTime(2026, 9, 27, 18, 0),
      );

      final notes = [note1, note2, note3];
      String? selectedId;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: NoteNavigationControl(
              notes: notes,
              currentNote: note1,
              onSelectNote: (id) => selectedId = id,
              getNoteTitle: (e) => 'Note ${e.id}',
            ),
          ),
        ),
      );

      // Tap dropdown
      final dropdown = find.byKey(const Key('btn-jump-note-dropdown'));
      expect(dropdown, findsOneWidget);
      await tester.tap(dropdown);
      await tester.pumpAndSettle();

      // All notes should be listed in the popup menu
      expect(find.text('1. Note n1'), findsOneWidget);
      expect(find.text('2. Note n2'), findsOneWidget);
      expect(find.text('3. Note n3'), findsOneWidget);

      // Select note 3
      await tester.tap(find.text('3. Note n3'));
      await tester.pumpAndSettle();

      expect(selectedId, 'n3');
    });

    testWidgets('marks the active draft note with EDITING badge in dropdown',
        (tester) async {
      final note1 = _makeNote(
        id: 'n1',
        createdAt: DateTime(2026, 9, 27, 8, 0),
      );
      final note2 = _makeNote(
        id: 'n2',
        createdAt: DateTime(2026, 9, 27, 12, 0),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: NoteNavigationControl(
              notes: [note1, note2],
              currentNote: note1,
              onSelectNote: (_) {},
              activeDraftNoteId: 'n2',
            ),
          ),
        ),
      );

      // Open dropdown
      await tester.tap(find.byKey(const Key('btn-jump-note-dropdown')));
      await tester.pumpAndSettle();

      // EDITING badge should be visible for note2
      expect(find.text('EDITING'), findsOneWidget);
    });
  });
}
