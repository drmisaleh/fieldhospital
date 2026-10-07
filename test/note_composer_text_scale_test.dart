import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/app/theme/app_theme.dart';
import 'package:icrc_fieldhospital/data/models/clinical_entry.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/encounter_draft_workspace.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/encounter/notes/encounter_draft_panel.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/encounter/notes/encounter_notes_tab.dart';

/// Large text is a normal state: the note composer floating over the chart,
/// and the bar over a note read at phone width, lay out without overflowing
/// at every text size the app offers. A RenderFlex overflow reaches the test
/// as an exception, so a row that runs off the edge fails here.

const _scales = [1.0, 1.5, 2.0];

ClinicalEntry _generic() => ClinicalEntry(
  id: 'n1',
  encounterId: 'e1',
  patientId: 'p1',
  type: ClinicalEntryType.genericNote,
  authorId: 'u1',
  authorName: 'Dr A',
  authorRole: 'Resident',
  status: ClinicalNoteStatus.draft,
  createdAt: DateTime(2026, 9, 25, 9),
  genericNote: GenericNoteData(title: 'Note', content: ''),
);

/// Template sections, an Allergies heading (so the allergies bar shows) and
/// text in some sections but not others: the busiest toolbar a draft has.
ClinicalEntry _assessment() => ClinicalEntry(
  id: 'n2',
  encounterId: 'e1',
  patientId: 'p1',
  type: ClinicalEntryType.initialAssessment,
  authorId: 'u1',
  authorName: 'Dr A',
  authorRole: 'Resident',
  status: ClinicalNoteStatus.draft,
  createdAt: DateTime(2026, 9, 25, 9),
  initialAssessment: InitialAssessmentData(
    chiefComplaint: 'Abdominal pain for 1 day',
    hpi: 'Sudden onset colicky pain.',
    pastMedicalHistory: 'Appendicectomy 2019',
    physicalExam: PhysicalExamData(generalAppearance: 'Alert'),
  ),
);

ClinicalEntry _signed(String id, int hour) => ClinicalEntry(
  id: id,
  encounterId: 'e1',
  patientId: 'p1',
  type: ClinicalEntryType.clinicalProgress,
  authorId: 'u1',
  authorName: 'Dr A',
  authorRole: 'Resident',
  createdAt: DateTime(2026, 9, 25, hour),
);

/// As the app does it: one MediaQuery above every route carries the text
/// size.
Widget _app(double scale, Widget home) => MaterialApp(
  theme: AppTheme.lightTheme,
  builder: (context, routes) => MediaQuery(
    data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
    child: routes!,
  ),
  home: home,
);

void _setView(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}

void main() {
  group('the composer in the floating panel', () {
    late EncounterDraftWorkspace ws;

    setUp(() {
      Get.reset();
      ws = EncounterDraftWorkspace(
        encounterId: 'e1',
        db: MockDatabaseService(),
        checkpointDelay: Duration.zero,
      )..onInit();
    });

    tearDown(() {
      ws.onClose();
      Get.reset();
    });

    for (final note in [_generic, _assessment]) {
      for (final scale in _scales) {
        for (final width in [360.0, 1000.0]) {
          testWidgets('${note().type.name} at ${scale}x, $width wide', (
            tester,
          ) async {
            _setView(tester, Size(width, 800));
            await tester.pumpWidget(
              _app(
                scale,
                EncounterDraftHost(
                  workspace: ws,
                  child: const Scaffold(body: SizedBox.expand()),
                ),
              ),
            );
            await ws.open(note());
            ws.undock();
            await tester.pump();
            expect(find.byKey(const Key('draft-panel')), findsOneWidget);
            expect(tester.takeException(), isNull);

            // The mock server answers after 100 ms and the double-tap
            // recogniser waits 300 ms: let both finish. No pumpAndSettle:
            // a saving spinner never settles.
            await tester.pump(const Duration(milliseconds: 400));
            expect(tester.takeException(), isNull);
          });
        }
      }
    }
  });

  group('the reader bar at phone width, with a hidden draft', () {
    final notes = [_signed('a', 8), _signed('b', 10), _signed('c', 12)];
    final resume = find.text('Resume Draft');

    Future<void> pumpBar(
      WidgetTester tester,
      double scale,
      double width,
    ) async {
      _setView(tester, Size(width, 800));
      await tester.pumpWidget(
        _app(
          scale,
          Scaffold(
            body: Column(
              children: [
                NoteReaderBar(
                  onBack: () {},
                  navigation: NoteNavigationControl(
                    notes: notes,
                    currentNote: notes[1],
                    onSelectNote: (_) {},
                    getNoteTitle: (e) => 'Progress note ${e.id}',
                  ),
                  onResumeDraft: () {},
                ),
                const Expanded(child: SizedBox.expand()),
              ],
            ),
          ),
        ),
      );
      await tester.pump();
    }

    for (final scale in _scales) {
      testWidgets('lays out at ${scale}x, 360 wide, resume on screen', (
        tester,
      ) async {
        await pumpBar(tester, scale, 360);
        expect(tester.takeException(), isNull);
        expect(find.text('Back to Notes'), findsOneWidget);
        expect(
          find.byKey(const Key('note-navigation-control')),
          findsOneWidget,
        );
        expect(resume, findsOneWidget);
        final r = tester.getRect(resume);
        expect(r.left, greaterThanOrEqualTo(0));
        expect(r.right, lessThanOrEqualTo(360));
      });
    }

    testWidgets('resume still resumes', (tester) async {
      var resumed = 0;
      _setView(tester, const Size(360, 800));
      await tester.pumpWidget(
        _app(
          2.0,
          Scaffold(
            body: NoteReaderBar(
              onBack: () {},
              navigation: const SizedBox.shrink(),
              onResumeDraft: () => resumed++,
            ),
          ),
        ),
      );
      await tester.tap(resume);
      await tester.pump();
      expect(resumed, 1);
    });

    testWidgets('with room, resume sits at the far end of the same line', (
      tester,
    ) async {
      await pumpBar(tester, 1.0, 1000);
      expect(tester.takeException(), isNull);
      final back = tester.getRect(find.text('Back to Notes'));
      final r = tester.getRect(
        find.ancestor(
          of: resume,
          matching: find.byWidgetPredicate((w) => w is OutlinedButton),
        ),
      );
      expect(r.center.dy, closeTo(back.center.dy, 12));
      // Only the bar's own padding past it.
      expect(r.right, 1000 - 16);
    });

    testWidgets('no hidden draft, no resume button', (tester) async {
      _setView(tester, const Size(360, 800));
      await tester.pumpWidget(
        _app(
          2.0,
          Scaffold(
            body: NoteReaderBar(
              onBack: () {},
              navigation: const SizedBox.shrink(),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(resume, findsNothing);
    });
  });
}
