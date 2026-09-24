// Phase 2 of putting Markdown into clinical notes.
//
// Phase 1 proved the styling never moves a character. This proves the other
// half of the claim the whole design rests on: that Markdown is *just text*
// to everything downstream of the editor. If the guard, the payload, the
// provenance or copy-forward treat a note with `**bold**` in it differently
// from one without, then Markdown was never free and the storage argument
// for it was wrong.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/clinical_entry.dart';
import 'package:icrc_fieldhospital/data/models/clinical_note_copy_forward.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/data/services/smart_tools/smart_tools_guard.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/clinical_note_composer_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/smart_tools/clinical_markdown_spans.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/smart_tools/smart_text_editing_controller.dart';

const _theme = MarkdownSpanTheme(
  markerColor: Color(0x66000000),
  codeBackground: Color(0x11000000),
);

/// A ward round note as one would actually be written: headings, a table, a
/// task list, emphasis, and an unresolved choice still in it.
const _markdownNote = '''
## Ward round

**Day 3** post-op. Patient _afebrile_, mobilising.

| Site | Finding | Action |
|---|---|---|
| Wound | {clean|discharging} | Redress |
| Chest | Clear | None |

- [x] FBC sent
- [ ] Chase cultures

Plan: continue {IV|oral} antibiotics. #3 rib fracture stable, -ve for
tenderness, 2-3 cm laceration healing.''';

ClinicalEntry note({
  String id = 'n1',
  String content = 'original',
  ClinicalNoteStatus status = ClinicalNoteStatus.draft,
}) => ClinicalEntry(
  id: id,
  encounterId: 'e1',
  patientId: 'p1',
  type: ClinicalEntryType.genericNote,
  authorId: 'u1',
  authorName: 'Dr A',
  authorRole: 'doctor',
  status: status,
  createdAt: DateTime(2026, 9, 24, 9),
  genericNote: GenericNoteData(title: 'Note', content: content),
);

/// Records what was actually handed to the server, so the assertion is about
/// what gets persisted rather than what the controller holds in memory.
class _CapturingDatabase extends MockDatabaseService {
  ClinicalEntry? lastSaved;

  @override
  Future<void> updateClinicalEntry(ClinicalEntry entry) async {
    lastSaved = entry;
    return super.updateClinicalEntry(entry);
  }
}

void main() {
  late _CapturingDatabase db;

  setUp(() async {
    Get.reset();
    db = _CapturingDatabase();
    await db.addClinicalEntry(note());
  });

  tearDown(() => Get.reset());

  ClinicalNoteComposerController controllerFor(ClinicalEntry n) {
    final ctrl = ClinicalNoteComposerController(
      database: db,
      note: n,
      checkpointDelay: const Duration(milliseconds: 20),
    );
    ctrl.onInit();
    return ctrl;
  }

  group('1. the signing guard still sees through the markup', () {
    test('an unresolved choice inside a table row still blocks signing', () {
      final reason = SmartToolsGuard.blockingReason({
        'content': '| Wound | {clean|discharging} | Redress |',
      });
      expect(reason, isNotNull);
      expect(reason, contains('content'));
    });

    test('an unresolved choice inside bold still blocks signing', () {
      expect(
        SmartToolsGuard.hasUnresolved({'content': '**{mild|severe}** pain'}),
        isTrue,
      );
    });

    test('counts every choice in a fully marked-up note', () {
      // Two in the sample: {clean|discharging} and {IV|oral}.
      expect(SmartToolsGuard.unresolvedBySection({'content': _markdownNote}), {
        'content': 2,
      });
    });

    test('markup alone never blocks signing', () {
      const resolved = '## Ward round\n\n**Day 3** post-op.\n\n- [x] FBC sent';
      expect(SmartToolsGuard.blockingReason({'content': resolved}), isNull);
    });
  });

  group('2. what reaches the server is the text, byte for byte', () {
    test('a markdown narrative is stored exactly as typed', () async {
      final c = controllerFor(note());
      c.onNarrativeTyped('content', _markdownNote);

      expect(c.sections['content']?.narrative, _markdownNote);

      await c.checkpointNow();

      expect(db.lastSaved, isNotNull);
      expect(
        db.lastSaved!.payload['content'],
        _markdownNote,
        reason: 'the payload must carry the markdown source unchanged',
      );
    });

    test('provenance still records the clinician, not the markup', () async {
      final c = controllerFor(note());
      c.onNarrativeTyped('content', '**Stable** overnight.');
      await c.checkpointNow();

      final provenance =
          db.lastSaved!.narrativeProvenance['content'] as Map<String, dynamic>;
      expect(provenance['edited'], isTrue);
      expect(provenance['origin'], isNotNull);
      // The text lives in the payload; provenance is only how it got there.
      expect(provenance.containsKey('narrative'), isFalse);
    });

    test('a signed note still refuses markdown like any other typing', () {
      final c = controllerFor(note(status: ClinicalNoteStatus.signed));
      c.onNarrativeTyped('content', '**trying to change it**');
      expect(c.sections['content']?.narrative, isNot(contains('trying')));
    });
  });

  group('3. copy-forward carries markdown verbatim', () {
    test('a copied section keeps its markup intact', () {
      final source = note(id: 'src', content: _markdownNote);

      final draft = ClinicalNoteCopyForward.from(
        source: source,
        sections: {'content'},
        newId: 'n2',
      );

      expect(draft.copied, contains('content'));
      expect(
        draft.draft.payload['content'],
        _markdownNote,
        reason: 'copy-forward must not reformat or re-escape the source',
      );
    });

    test('the §19 exclusions are unaffected by markup', () {
      final source = note(id: 'src', content: _markdownNote);
      final draft = ClinicalNoteCopyForward.from(
        source: source,
        sections: {'content', 'objective'},
        newId: 'n2',
      );
      expect(draft.withheld, contains('objective'));
    });
  });

  group('4. styling is cheap enough for a field tablet', () {
    test('a note far longer than any real one still styles in a few ms', () {
      // A deliberately loose ceiling. An earlier version of this test compared
      // a note against one four times longer and asserted the ratio: at these
      // sizes that measured JIT warm-up rather than the scanner, passed alone
      // and failed inside the full suite. What is worth catching is a blow-up,
      // not a millisecond, so this uses an input an order of magnitude beyond
      // a real ward round and a bound nothing healthy can reach.
      final huge = List.filled(64, _markdownNote).join('\n\n');
      expect(huge.length, greaterThan(20000));

      ClinicalMarkdownSpans.scan(huge, theme: _theme); // warm up

      final stopwatch = Stopwatch()..start();
      const runs = 5;
      for (var i = 0; i < runs; i++) {
        final marks = ClinicalMarkdownSpans.scan(huge, theme: _theme);
        ClinicalMarkdownSpans.flatten(
          text: huge,
          base: const TextStyle(fontSize: 14),
          marks: marks,
        );
      }
      stopwatch.stop();

      final micros = stopwatch.elapsedMicroseconds / runs;
      // ignore: avoid_print
      print('styling ${huge.length} chars: ${micros.round()}\u00b5s');
      expect(
        micros,
        lessThan(120000),
        reason: 'styling has stopped being proportional to the note',
      );
    });

    testWidgets('an unchanged note is not scanned twice', (tester) async {
      final controller = SmartTextEditingController(text: _markdownNote);
      final spans = <TextSpan>[];

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              // EditableText rebuilds more than once per keystroke; both
              // builds must reuse one span rather than rescanning.
              spans.add(
                controller.buildTextSpan(
                  context: context,
                  withComposing: false,
                ),
              );
              spans.add(
                controller.buildTextSpan(
                  context: context,
                  withComposing: false,
                ),
              );
              return const SizedBox();
            },
          ),
        ),
      );

      expect(identical(spans[0], spans[1]), isTrue);
    });

    testWidgets('editing the note invalidates the cached span', (tester) async {
      final controller = SmartTextEditingController(text: _markdownNote);
      late BuildContext ctx;

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              ctx = context;
              return const SizedBox();
            },
          ),
        ),
      );

      final first = controller.buildTextSpan(
        context: ctx,
        withComposing: false,
      );
      controller.text = '$_markdownNote\n\nAddendum: **reviewed**.';
      final second = controller.buildTextSpan(
        context: ctx,
        withComposing: false,
      );

      expect(identical(first, second), isFalse);
      expect(second.toPlainText(), controller.text);
    });
  });
}
