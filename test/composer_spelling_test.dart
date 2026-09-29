import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/clinical_entry.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/data/services/lexicon/lexicon_service.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/clinical_note_composer_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/clinical_note_composer.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/smart_tools/smart_text_editing_controller.dart';

/// Serves a small word list in place of the bundled one.
class _Bundle extends CachingAssetBundle {
  _Bundle(this.assets);

  final Map<String, String> assets;

  @override
  Future<ByteData> load(String key) async {
    final text = assets[key];
    if (text == null) throw StateError('Unable to load asset: $key');
    return ByteData.sublistView(Uint8List.fromList(text.codeUnits));
  }
}

// Every word a new generic note's document holds, headings included.
const _english = '''
a
and
consult
for
note
see
title
fracture
has
left
mild
no
of
pain
patient
seen
severe
the
today
''';

void main() {
  late MockDatabaseService db;
  late LexiconService lexicon;
  late ClinicalNoteComposerController controller;

  setUp(() async {
    Get.reset();
    db = MockDatabaseService();
    lexicon = Get.put(
      LexiconService(
        bundle: _Bundle({
          LexiconService.englishAsset: _english,
          LexiconService.clinicalAsset: 'femur\nfasciotomy\n',
        }),
      ),
    );
    await lexicon.load();
  });

  tearDown(Get.reset);

  final field = find.byKey(const Key('composer-field-note'));
  final menu = find.byKey(const Key('composer-spelling-menu'));

  // A draft with [content], opened for writing.
  Future<SmartTextEditingController> pumpNote(
    WidgetTester tester,
    String content,
  ) async {
    tester.view.physicalSize = const Size(900, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final entry = ClinicalEntry(
      id: 'n1',
      encounterId: 'e1',
      patientId: 'pt-1',
      type: ClinicalEntryType.genericNote,
      authorId: 'u1',
      authorName: 'Dr A',
      authorRole: 'doctor',
      status: ClinicalNoteStatus.draft,
      createdAt: DateTime.now(),
      genericNote: GenericNoteData(title: 'Consult', content: content),
    );
    controller = ClinicalNoteComposerController(
      database: db,
      note: entry,
      checkpointDelay: Duration.zero,
    )..onInit();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ClinicalNoteComposer(
            controller: controller,
            sections: composerSectionsFor(entry),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return tester.widget<TextField>(field).controller!
        as SmartTextEditingController;
  }

  EditableTextState editable(WidgetTester tester) => tester.state(
    find.descendant(of: field, matching: find.byType(EditableText)),
  );

  // The runs of text drawn with the wavy underline.
  List<String> underlined(WidgetTester tester) {
    final out = <String>[];
    editable(tester).renderEditable.text!.visitChildren((span) {
      if (span is TextSpan &&
          span.text != null &&
          span.style?.decorationStyle == TextDecorationStyle.wavy) {
        out.add(span.text!);
      }
      return true;
    });
    return out;
  }

  // Taps the field inside the first [word] in the note, [into] letters in.
  Future<void> tapAt(WidgetTester tester, String word, {int into = 2}) async {
    final state = editable(tester);
    final offset = state.textEditingValue.text.indexOf(word) + into;
    final render = state.renderEditable;
    final caret = render.getLocalRectForCaret(TextPosition(offset: offset));
    await tester.tapAt(render.localToGlobal(caret.center));
    await tester.pump();
    await tester.pump();
  }

  testWidgets('a misspelled word is underlined, and only that', (tester) async {
    final text = await pumpNote(tester, 'the patient has a fractur of the femurr');
    expect(text.spellCheckEnabled, isTrue);
    expect(underlined(tester), ['fractur', 'femurr']);
  });

  testWidgets('a formulary drug, a SmartList and code are never underlined', (
    tester,
  ) async {
    lexicon.setLiveTerms('drugs', ['Quoxin 10 mg']);
    await pumpNote(tester, 'Quoxin for {mild|sevvere} pain, see `zzqy`');
    expect(underlined(tester), isEmpty);
  });

  testWidgets('markdown styling survives alongside the underline', (tester) async {
    await pumpNote(tester, 'the **patient** has a fractur');
    expect(underlined(tester), ['fractur']);
    var bold = false;
    editable(tester).renderEditable.text!.visitChildren((span) {
      if (span is TextSpan && span.text == 'patient') {
        bold = span.style?.fontWeight == FontWeight.w700 ||
            (span.style?.fontWeight?.value ?? 400) >= 600;
      }
      return true;
    });
    expect(bold, isTrue);
  });

  testWidgets('the word being typed is not underlined until it is left', (
    tester,
  ) async {
    final text = await pumpNote(tester, 'the patient has a');
    await tester.enterText(field, 'the patient has a fractur');
    await tester.pump();
    expect(underlined(tester), isEmpty);
    // Nor counted: the toolbar agrees with what is drawn.
    expect(text.shownMisspellings, isEmpty);
    expect(
      find.descendant(
        of: find.byKey(const Key('smart-tools-spelling-menu-note')),
        matching: find.text('1'),
      ),
      findsNothing,
    );

    // Moving the caret away is leaving the word.
    text.selection = const TextSelection.collapsed(offset: 0);
    await tester.pump();
    expect(underlined(tester), ['fractur']);
    expect(text.shownMisspellings.map((m) => m.word), ['fractur']);
  });

  testWidgets('tapping a flagged word offers corrections, cased like it', (
    tester,
  ) async {
    final text = await pumpNote(tester, 'Fractur of the femur');
    await tapAt(tester, 'Fractur');
    expect(menu, findsOneWidget);
    expect(find.descendant(of: menu, matching: find.text('Spelling')), findsOneWidget);

    await tester.tap(find.text('Fracture'));
    await tester.pump();
    expect(text.text, contains('Fracture of the femur'));
    expect(menu, findsNothing);
    expect(underlined(tester), isEmpty);
  });

  testWidgets('F7 steps to the next misspelling, and Enter corrects it', (
    tester,
  ) async {
    final text = await pumpNote(tester, 'the fractur of the femurr');
    await tester.tap(field);
    await tester.pump();
    text.selection = const TextSelection.collapsed(offset: 0);
    await tester.pump();

    await tester.sendKeyEvent(LogicalKeyboardKey.f7);
    await tester.pump();
    expect(text.selection.textInside(text.text), 'fractur');
    expect(menu, findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.f7);
    await tester.pump();
    expect(text.selection.textInside(text.text), 'femurr');

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(text.text, endsWith('the fractur of the femur'));
  });

  testWidgets('Escape closes the menu and leaves the word', (tester) async {
    final text = await pumpNote(tester, 'the fractur');
    await tapAt(tester, 'fractur');
    expect(menu, findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(menu, findsNothing);
    expect(text.text, endsWith('the fractur'));
  });

  testWidgets('"Ignore in this note" clears the word everywhere in it', (
    tester,
  ) async {
    final text = await pumpNote(tester, 'fractur and fractur');
    await tapAt(tester, 'fractur');
    await tester.tap(find.text('Ignore in this note'));
    await tester.pump();
    expect(controller.ignoredWords, {'fractur'});
    expect(text.misspellings, isEmpty);
    expect(underlined(tester), isEmpty);
    expect(text.text, endsWith('fractur and fractur'));
  });

  testWidgets('typing into the word closes its menu', (tester) async {
    final text = await pumpNote(tester, 'the fractur');
    await tapAt(tester, 'fractur');
    expect(menu, findsOneWidget);
    await tester.enterText(field, text.text.replaceFirst('fractur', 'fracture'));
    await tester.pump();
    expect(menu, findsNothing);
  });

  testWidgets('the toolbar counts misspellings and turns spellcheck off', (
    tester,
  ) async {
    final text = await pumpNote(tester, 'the fractur of the femurr');
    final button = find.byKey(const Key('smart-tools-spelling-menu-note'));
    expect(button, findsOneWidget);
    expect(find.descendant(of: button, matching: find.text('2')), findsOneWidget);

    await tester.tap(button);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('smart-tools-spelling-toggle')));
    await tester.pumpAndSettle();
    expect(text.spellCheckEnabled, isFalse);
    expect(underlined(tester), isEmpty);
  });

  testWidgets("the toolbar's Next works without a keyboard", (tester) async {
    final text = await pumpNote(tester, 'the fractur');
    await tester.tap(find.byKey(const Key('smart-tools-spelling-menu-note')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('smart-tools-spelling-next')));
    await tester.pumpAndSettle();
    expect(text.selection.textInside(text.text), 'fractur');
    expect(menu, findsOneWidget);
  });

  testWidgets('words the lexicon learns later stop being flagged', (
    tester,
  ) async {
    await pumpNote(tester, 'the quoxin');
    expect(underlined(tester), ['quoxin']);
    lexicon.setLiveTerms('drugs', ['Quoxin']);
    await tester.pump();
    expect(underlined(tester), isEmpty);
  });

  group('the controller on its own', () {
    SmartTextEditingController speller(String text) =>
        SmartTextEditingController(text: text)..setSpelling(lexicon.checker);

    test('nextMisspelling walks forward and wraps round', () {
      final c = speller('fractur and femurr');
      expect(c.nextMisspelling(-1)!.word, 'fractur');
      expect(c.nextMisspelling(0)!.word, 'femurr');
      expect(c.nextMisspelling(15)!.word, 'fractur');
    });

    test('misspellingAt finds the word the caret is in or at the end of', () {
      final c = speller('the fractur');
      expect(c.misspellingAt(4)!.word, 'fractur');
      expect(c.misspellingAt(11)!.word, 'fractur');
      expect(c.misspellingAt(1), isNull);
    });

    test('replaceWord refuses a word that has moved', () {
      final c = speller('the fractur');
      final m = c.misspellingAt(5)!;
      c.text = 'now the fractur';
      expect(c.replaceWord(m.range, m.word, 'fracture'), isFalse);
      expect(c.text, 'now the fractur');
    });

    test('replaceWord puts the caret after the correction', () {
      final c = speller('the fractur today');
      final m = c.misspellingAt(5)!;
      expect(c.replaceWord(m.range, m.word, 'fracture'), isTrue);
      expect(c.text, 'the fracture today');
      expect(c.selection, const TextSelection.collapsed(offset: 12));
    });

    test('ignored words and a null checker flag nothing', () {
      final c = speller('the fractur');
      c.setSpelling(lexicon.checker, ignored: {'fractur'});
      expect(c.misspellings, isEmpty);
      c.setSpelling(null);
      expect(c.spellCheckEnabled, isFalse);
      expect(c.misspellings, isEmpty);
    });

    test('a long ward-round note is checked quickly, and again from memo', () {
      final line = 'the patient has a fractur of the left femur and no pain';
      final note = List.generate(200, (i) => '$line $i').join('\n');
      expect(note.length, greaterThan(10000));
      final c = speller(note);
      final watch = Stopwatch()..start();
      expect(c.misspellings, hasLength(200));
      final first = watch.elapsedMilliseconds;
      watch.reset();
      for (var i = 0; i < 20; i++) {
        c.misspellings;
      }
      // Budgets are generous for the VM; the point is the second pass is
      // lookups, not work.
      expect(first, lessThan(500));
      expect(watch.elapsedMilliseconds, lessThan(500));
    });
  });

  testWidgets('without word lists there is no spellcheck and no button', (
    tester,
  ) async {
    Get.reset();
    Get.put(LexiconService(bundle: _Bundle(const {})));
    final text = await pumpNote(tester, 'the fractur');
    expect(text.spellCheckEnabled, isFalse);
    expect(underlined(tester), isEmpty);
    expect(find.byKey(const Key('smart-tools-spelling-menu-note')), findsNothing);
  });
}
