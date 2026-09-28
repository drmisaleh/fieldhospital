import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:icrc_fieldhospital/data/models/clinical_entry.dart';
import 'package:icrc_fieldhospital/data/models/clinical_narrative.dart';
import 'package:icrc_fieldhospital/data/models/clinical_note_type.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/clinical_note_composer_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/clinical_note_composer.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/smart_tools/note_document.dart';

ClinicalEntry progress() => ClinicalEntry(
  id: 'n1',
  encounterId: 'e1',
  patientId: 'p1',
  type: ClinicalEntryType.clinicalProgress,
  authorId: 'u1',
  authorName: 'Dr A',
  authorRole: 'Resident',
  createdAt: DateTime(2026, 9, 25, 9),
  clinicalProgress: ClinicalProgressNoteData(
    subjective: 'Slept well.',
    objective: '',
    assessment: '',
    plan: '',
  ),
);

const specs = [
  NoteSectionSpec('subjective', 'Subjective'),
  NoteSectionSpec('objective', 'Objective'),
  NoteSectionSpec('plan', 'Plan'),
];

void main() {
  group('1. the document format', () {
    test('composes headings and bodies in order', () {
      final doc = NoteDocument.compose(
        specs,
        (k) => {'subjective': 'A', 'plan': 'C'}[k] ?? '',
      );
      expect(doc, '## Subjective\nA\n\n## Objective\n\n\n## Plan\nC');
    });

    test('parses the bodies back, trimmed', () {
      final parsed = NoteDocument.parse(
        specs,
        '## Subjective\n A \n\n\n## Objective\n\n## Plan\nC\n',
      );
      expect(parsed, {'subjective': 'A', 'objective': '', 'plan': 'C'});
    });

    test('parses the bodies back case-insensitively, trimmed', () {
      final parsed = NoteDocument.parse(
        specs,
        '## subjective\n A \n\n\n## OBJECTIVE\n\n## pLaN\nC\n',
      );
      expect(parsed, {'subjective': 'A', 'objective': '', 'plan': 'C'});
    });

    test('refuses a document whose headings are not intact', () {
      expect(
        NoteDocument.parse(specs, '## Subjective\nA\n\n## Plan\nC'),
        isNull,
        reason: 'missing',
      );
      expect(
        NoteDocument.parse(
          specs,
          '## Subjectiv\nA\n\n## Objective\n\n## Plan\n',
        ),
        isNull,
        reason: 'altered',
      );
      expect(
        NoteDocument.parse(
          specs,
          'x\n## Subjective\nA\n\n## Objective\n\n## Plan\n',
        ),
        isNull,
        reason: 'text before the first',
      );
      expect(
        NoteDocument.parse(
          specs,
          '## Objective\n\n## Subjective\nA\n\n## Plan\n',
        ),
        isNull,
        reason: 'out of order',
      );
      expect(
        NoteDocument.parse(
          specs,
          '## Subjective\nA\n## Plan\n\n## Objective\n\n## Plan\n',
        ),
        isNull,
        reason: 'repeated',
      );
      expect(
        NoteDocument.parse(
          specs,
          '## Subjective\nsee ## Objective below\n\n## Objective\n\n## Plan\n',
        ),
        isNotNull,
        reason: 'a heading mid-line is just text',
      );
    });

    test('knows which section an offset is in', () {
      const doc = '## Subjective\nA\n\n## Objective\nB\n\n## Plan\nC';
      expect(
        NoteDocument.sectionAt(specs, doc, doc.indexOf('A')),
        'subjective',
      );
      expect(NoteDocument.sectionAt(specs, doc, doc.indexOf('B')), 'objective');
      expect(
        NoteDocument.sectionAt(specs, doc, 3),
        isNull,
        reason: 'on a heading line',
      );
    });
  });

  group("1b. the document's own headings", () {
    test('every heading is found, with its level and where its text starts', () {
      const doc =
          '## Subjective\nSlept.\n\n### Overnight\nQuiet.\n# Big\nnot a heading: ##x\n## Plan';
      final hs = NoteDocument.headings(doc);
      expect(hs.map((h) => '${h.level}:${h.title}'), [
        '2:Subjective',
        '3:Overnight',
        '1:Big',
        '2:Plan',
      ]);
      expect(doc.substring(hs[0].bodyStart, hs[0].bodyStart + 6), 'Slept.');
      expect(
        hs.last.bodyStart,
        doc.length,
        reason: 'a heading on the last line has no text yet',
      );
      expect(NoteDocument.headings('no headings here'), isEmpty);
    });

    test('headings keyed against a template, numbered when repeated', () {
      final keys = NoteDocument.keyedHeadings(
        '## Subjective\nA\n## Wound care\nB\n## Plan\nC\n## Plan\nD',
        specs,
      ).map((h) => h.key);
      expect(keys, ['subjective', 'wound-care', 'plan', 'plan-2']);
    });

    test('headings matching against template is case-insensitive', () {
      final keys = NoteDocument.keyedHeadings(
        '## subjective\nA\n## OBJECTIVE\nB\n## pLaN\nC',
        specs,
      ).map((h) => h.key);
      expect(keys, ['subjective', 'objective', 'plan']);
    });

    test('signing can name the template headings a note lacks', () {
      expect(
        NoteDocument.missingTemplateHeadings(
          '## Subjective\nA\n### Plan\nB',
          specs,
        ),
        ['Objective'],
        reason: 'any level counts, and the title is what matters',
      );
      expect(
        NoteDocument.missingTemplateHeadings(
          '## subjective\nA\n### PLAN\nB',
          specs,
        ),
        ['Objective'],
        reason: 'heading detection is case-insensitive',
      );
      expect(
        NoteDocument.missingTemplateHeadings(
          '## SUBJECTIVE:\nA\n## OBJECTIVE:\nB\n## PLAN:\nC',
          specs,
        ),
        isEmpty,
        reason: 'uppercase headings with trailing colons are recognized',
      );
      expect(
        NoteDocument.missingTemplateHeadings(
          'SUBJECTIVE:\nA\nOBJECTIVE:\nB\nPLAN:\nC',
          specs,
        ),
        isEmpty,
        reason: 'standalone uppercase headings with colons are recognized',
      );
      expect(
        NoteDocument.missingTemplateHeadings(
          '**SUBJECTIVE:**\nA\n**OBJECTIVE**\nB\n## PLAN ##\nC',
          specs,
        ),
        isEmpty,
        reason: 'bold and closing-hash uppercase headings are recognized',
      );
      expect(
        NoteDocument.missingTemplateHeadings(
          '## HPI\nPatient cough.\n## ASSESSMENT AND PLAN\nRx.',
          const [
            NoteSectionSpec('hpi', 'History of Present Illness'),
            NoteSectionSpec('assessmentAndPlan', 'Assessment & Plan'),
          ],
        ),
        isEmpty,
        reason: 'clinical acronyms and & vs and are recognized across casing',
      );
      expect(NoteDocument.missingTemplateHeadings('', specs), [
        'Subjective',
        'Objective',
        'Plan',
      ]);
    });

    test('a heading names its section by a slug of its title', () {
      expect(NoteDocument.slug('Reason for transfer'), 'reason-for-transfer');
      expect(NoteDocument.slug('  Wound care (L) leg! '), 'wound-care-l-leg');
      expect(NoteDocument.slug('***'), 'section');
      expect(
        const NoteHeading(level: 2, title: 'Plan', start: 0, bodyStart: 8).key,
        'plan',
      );
    });

    test('insertSection appends or inserts with valid caret offset', () {
      final res1 = NoteDocument.insertSection('## Subjective\nA', 'Objective');
      expect(res1.doc, '## Subjective\nA\n\n## Objective\n\n');
      expect(res1.caretOffset, res1.doc.length);

      final res2 = NoteDocument.insertSection('', 'Assessment');
      expect(res2.doc, '## Assessment\n\n');
      expect(res2.caretOffset, res2.doc.length);
    });

    test('reorderHeadings moves section blocks cleanly', () {
      final doc = '## Subjective\nText A\n\n## Objective\nText B\n\n## Plan\nText C\n';
      // Move Plan (index 2) to before Objective (target index 1)
      final reordered = NoteDocument.reorderHeadings(doc, specs, 2, 1);
      expect(
        reordered,
        '## Subjective\nText A\n\n## Plan\nText C\n\n## Objective\nText B\n',
      );
    });
  });

  group('2. the composer is one field', () {
    late MockDatabaseService db;
    setUp(() {
      Get.reset();
      db = MockDatabaseService();
    });
    tearDown(Get.reset);

    Future<ClinicalNoteComposerController> pump(
      WidgetTester tester, {
      Size size = const Size(700, 1400),
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final c = ClinicalNoteComposerController(
        database: db,
        note: progress(),
        checkpointDelay: Duration.zero,
      )..onInit();
      addTearDown(c.onClose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ClinicalNoteComposer(
              controller: c,
              sections: composerSectionsFor(progress()),
            ),
          ),
        ),
      );
      await tester.pump();
      return c;
    }

    TextField field(WidgetTester tester) =>
        tester.widget<TextField>(find.byKey(const Key('composer-field-note')));

    testWidgets('holds every section under its fixed heading', (tester) async {
      await pump(tester);
      expect(find.byType(TextField), findsOneWidget);
      final text = field(tester).controller!.text;
      expect(text, startsWith('## Subjective\nSlept well.\n\n## Objective\n'));
      expect(text, contains('\n## Plan\n'));
      expect(text, contains('\n## Patient Condition'));
    });

    testWidgets('typing under a heading writes that section', (tester) async {
      final c = await pump(tester);
      final before = field(tester).controller!.text;
      final at = before.indexOf('## Objective\n') + '## Objective\n'.length;
      await tester.enterText(
        find.byKey(const Key('composer-field-note')),
        '${before.substring(0, at)}Afebrile, chest clear.${before.substring(at)}',
      );
      await tester.pump();

      expect(c.sections['objective']?.narrative, 'Afebrile, chest clear.');
      expect(c.sections['objective']?.origin, NarrativeOrigin.human);
      expect(
        c.sections['subjective']?.narrative,
        'Slept well.',
        reason: 'untouched',
      );
      expect(find.text('Unsaved changes'), findsOneWidget);
    });

    testWidgets('the headings are the clinician\'s: renamed, added, removed', (
      tester,
    ) async {
      final c = await pump(tester);
      final before = field(tester).controller!.text;

      // Rename Objective to Exam, with text under it: the text moves to a
      // key of its own and the template field is emptied, not left stale.
      var edited = before.replaceFirst(
        '## Objective\n',
        '## Exam\nAfebrile.\n',
      );
      await tester.enterText(
        find.byKey(const Key('composer-field-note')),
        edited,
      );
      await tester.pump();
      expect(field(tester).controller!.text, edited, reason: 'nothing refused');
      expect(c.sections['exam']?.narrative, 'Afebrile.');
      expect(c.sections['objective']?.narrative ?? '', '');
      expect(c.note.document, edited);

      // Remove the Assessment heading: its region merges into the one above.
      edited = edited.replaceFirst('## Assessment\n', '');
      await tester.enterText(
        find.byKey(const Key('composer-field-note')),
        edited,
      );
      await tester.pump();
      expect(c.sections['assessment']?.narrative ?? '', '');
      expect(field(tester).controller!.text, edited);

      // Prose above the first heading is the preamble.
      edited = 'Seen on the ward round.\n$edited';
      await tester.enterText(
        find.byKey(const Key('composer-field-note')),
        edited,
      );
      await tester.pump();
      expect(
        c.sections[NoteDocument.preambleKey]?.narrative,
        'Seen on the ward round.',
      );
    });

    testWidgets('an accepted regeneration lands in its region', (tester) async {
      final c = await pump(tester);
      c.applyStructuredChange(
        sectionKey: 'objective',
        structured: const {'t': 37.2},
        generate: (_) => 'Temp 37.2.',
      );
      await tester.pump();

      expect(
        field(tester).controller!.text,
        contains('## Objective\nTemp 37.2.\n\n## Assessment'),
      );
      expect(
        field(tester).controller!.text,
        contains('## Subjective\nSlept well.'),
      );
    });

    testWidgets('the navigator puts the cursor at a section', (tester) async {
      await pump(tester, size: const Size(1100, 1400));
      await tester.tap(find.byKey(const Key('section-pill-plan')));
      await tester.pump();

      final f = field(tester);
      expect(f.focusNode!.hasFocus, isTrue);
      final plan = NoteDocument.regionsByHeading(
        f.controller!.text,
        composerSectionsFor(
          progress(),
        ).map((s) => NoteSectionSpec(s.key, s.title)).toList(),
      )['plan']!;
      expect(f.controller!.selection.baseOffset, plan.start);
    });

    testWidgets('the outline is the document\'s headings, and follows the text', (
      tester,
    ) async {
      await pump(tester, size: const Size(1100, 1400));
      for (final key in ['subjective', 'objective', 'plan']) {
        expect(find.byKey(Key('section-pill-$key')), findsOneWidget);
      }
      expect(find.byKey(const Key('section-pill-wound-care')), findsNothing);

      // A heading the clinician types inside a section is a section too.
      final before = field(tester).controller!.text;
      final at = before.indexOf('## Plan\n') + '## Plan\n'.length;
      await tester.enterText(
        find.byKey(const Key('composer-field-note')),
        '${before.substring(0, at)}Mobilise.\n\n### Wound care\nDaily dressing.${before.substring(at)}',
      );
      await tester.pump();

      expect(find.byKey(const Key('section-pill-wound-care')), findsOneWidget);

      await tester.tap(find.byKey(const Key('section-pill-wound-care')));
      await tester.pump();
      final f = field(tester);
      final cursor = f.controller!.selection.baseOffset;
      expect(
        f.controller!.text.substring(cursor, cursor + 14),
        'Daily dressing',
      );
    });

    testWidgets(
      'signing points out a missing template heading, and only points',
      (tester) async {
        final c = await pump(tester);
        final before = field(tester).controller!.text;
        final edited = before.replaceFirst('## Plan\n', '');
        await tester.enterText(
          find.byKey(const Key('composer-field-note')),
          edited,
        );
        await tester.pump();
        expect(c.note.document, edited);

        await tester.tap(find.byKey(const Key('composer-sign')));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('composer-sign-missing-headings')),
          findsOneWidget,
        );
        expect(find.textContaining('no Plan heading'), findsOneWidget);
        expect(
          find.byKey(const Key('composer-confirm-sign')),
          findsOneWidget,
          reason: 'a warning, not a refusal',
        );
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
      },
    );

    testWidgets('a signed note is rendered, headings and all', (tester) async {
      tester.view.physicalSize = const Size(700, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final signed = progress().copyWith(
        status: ClinicalNoteStatus.signed,
        signedBy: 'Dr A',
        signedAt: DateTime(2026, 9, 25),
      );
      final c = ClinicalNoteComposerController(
        database: db,
        note: signed,
        checkpointDelay: Duration.zero,
      )..onInit();
      addTearDown(c.onClose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ClinicalNoteComposer(
              controller: c,
              sections: composerSectionsFor(signed),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.byType(TextField), findsNothing);
      expect(find.byKey(const Key('composer-rendered-note')), findsOneWidget);
    });

    testWidgets(
      'missing template sections chip inserts heading into document on tap',
      (tester) async {
        await pump(tester, size: const Size(1100, 1400));
        final f = field(tester);

        // Erase "## Plan" from the note to make it a missing template heading
        final textWithoutPlan = f.controller!.text.replaceAll(
          RegExp(r'## Plan\n[^\n]*\n?'),
          '',
        );
        f.controller!.text = textWithoutPlan;
        await tester.pump();

        // The missing sections bar should appear with a "+ Plan" chip
        expect(find.text('Missing sections:'), findsOneWidget);
        final planChip = find.widgetWithText(ActionChip, 'Plan');
        expect(planChip, findsOneWidget);

        // Tap the chip to insert the missing section
        await tester.tap(planChip);
        await tester.pump();

        // The document now has ## Plan restored and chip is removed
        expect(f.controller!.text, contains('## Plan'));
        expect(find.widgetWithText(ActionChip, 'Plan'), findsNothing);
      },
    );

    testWidgets(
      'collapsible markdown sections toggle folding state when tapped',
      (tester) async {
        tester.view.physicalSize = const Size(700, 1400);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final signed = progress().copyWith(
          status: ClinicalNoteStatus.signed,
          signedBy: 'Dr A',
          signedAt: DateTime(2026, 9, 25),
        );
        final c = ClinicalNoteComposerController(
          database: db,
          note: signed,
          checkpointDelay: Duration.zero,
        )..onInit();
        addTearDown(c.onClose);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: ClinicalNoteComposer(
                controller: c,
                sections: composerSectionsFor(signed),
              ),
            ),
          ),
        );
        await tester.pump();

        // In signed mode, rendered note with collapsibleSections is active
        expect(find.text('Collapse all'), findsOneWidget);

        // Tap "Collapse all"
        await tester.tap(find.text('Collapse all'));
        await tester.pump();
        expect(find.text('Expand all'), findsOneWidget);

        // Tap "Expand all"
        await tester.tap(find.text('Expand all'));
        await tester.pump();
        expect(find.text('Collapse all'), findsOneWidget);
      },
    );

    testWidgets(
      'top section navigator provides full-width layout and opens reorder dialog',
      (tester) async {
        await pump(tester, size: const Size(800, 900));

        // Editor is full-width (no sidebar, no VerticalDivider)
        expect(find.byType(VerticalDivider), findsNothing);
        expect(find.byKey(const Key('section-pill-subjective')), findsOneWidget);
        expect(find.byKey(const Key('section-pill-objective')), findsOneWidget);
        expect(find.byKey(const Key('section-pill-plan')), findsOneWidget);

        // Tap the Reorder button in the top navigator to open the reorder dialog
        final reorderBtn = find.byKey(const Key('composer-reorder-sections'));
        expect(reorderBtn, findsOneWidget);
        await tester.tap(reorderBtn);
        await tester.pumpAndSettle();

        // Reorder dialog is open with grip drag handles
        expect(find.text('Reorder Sections'), findsOneWidget);
        expect(find.byIcon(LucideIcons.gripVertical), findsWidgets);

        // Close the dialog
        await tester.tap(find.text('Done'));
        await tester.pumpAndSettle();
        expect(find.text('Reorder Sections'), findsNothing);
      },
    );

    testWidgets(
      'typing debounces section syncing and flushes on delay or blur',
      (tester) async {
        tester.view.physicalSize = const Size(700, 1400);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final c = ClinicalNoteComposerController(
          database: db,
          note: progress(),
          checkpointDelay: const Duration(seconds: 20),
        )..onInit();
        addTearDown(c.onClose);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: ClinicalNoteComposer(
                controller: c,
                sections: composerSectionsFor(progress()),
              ),
            ),
          ),
        );
        await tester.pump();

        final before = field(tester).controller!.text;
        final at = before.indexOf('## Objective\n') + '## Objective\n'.length;
        await tester.enterText(
          find.byKey(const Key('composer-field-note')),
          '${before.substring(0, at)}Debounced text.${before.substring(at)}',
        );
        // Immediate frame without advancing timer: section has not synced yet
        await tester.pump();
        expect(c.sections['objective']?.narrative, isNot('Debounced text.'));

        // Advance past the 250ms debounce delay
        await tester.pump(const Duration(milliseconds: 300));
        expect(c.sections['objective']?.narrative, 'Debounced text.');
        c.onClose();
      },
    );

    testWidgets(
      'closing the composer mid-typing still syncs what was typed, after dispose',
      (tester) async {
        tester.view.physicalSize = const Size(700, 1400);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final c = ClinicalNoteComposerController(
          database: db,
          note: progress(),
          checkpointDelay: const Duration(seconds: 20),
        )..onInit();
        addTearDown(c.onClose);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: ClinicalNoteComposer(
                controller: c,
                sections: composerSectionsFor(progress()),
              ),
            ),
          ),
        );
        await tester.pump();

        final before = field(tester).controller!.text;
        final at = before.indexOf('## Objective\n') + '## Objective\n'.length;
        await tester.enterText(
          find.byKey(const Key('composer-field-note')),
          '${before.substring(0, at)}Typed then closed.${before.substring(at)}',
        );
        await tester.pump();
        expect(c.sections['objective']?.narrative, isNot('Typed then closed.'));

        // Gone before the debounce fires: the sync runs just after dispose,
        // from what was read before the field was disposed.
        await tester.pumpWidget(const MaterialApp(home: SizedBox()));
        await tester.pump();

        expect(tester.takeException(), isNull);
        expect(c.sections['objective']?.narrative, 'Typed then closed.');
        c.onClose();
      },
    );

    testWidgets(
      'split preview throttles markdown rendering until debounce finishes',
      (tester) async {
        tester.view.physicalSize = const Size(1200, 1400);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final c = ClinicalNoteComposerController(
          database: db,
          note: progress(),
          checkpointDelay: const Duration(seconds: 20),
        )..onInit();
        addTearDown(c.onClose);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: ClinicalNoteComposer(
                controller: c,
                sections: composerSectionsFor(progress()),
              ),
            ),
          ),
        );
        await tester.pump();

        // Enable preview mode (split view on wide screen)
        await tester.tap(find.byKey(const Key('composer-preview-toggle-note')));
        await tester.pump();

        final before = field(tester).controller!.text;
        await tester.enterText(
          find.byKey(const Key('composer-field-note')),
          '# Instant Note\nLive preview test.',
        );
        await tester.pump();

        // Before preview debounce (300ms), rendered preview has not updated yet
        expect(find.text('Live preview test.'), findsNothing);

        // Advance 350ms for preview debounce
        await tester.pump(const Duration(milliseconds: 350));
        expect(find.text('Live preview test.'), findsOneWidget);
        c.onClose();
      },
    );
  });
}
