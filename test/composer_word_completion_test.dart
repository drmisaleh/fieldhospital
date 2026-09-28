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

// Every word a new generic note holds, and a few ordinary ones that must
// never be offered.
const _english = '''
consult
given
note
of
patient
pattern
the
title
''';

// Made up, so no built-in catalog (the allergen seed knows Amoxil) offers
// anything first.
const _clinical = '''
quoxicillin
quoxiclav
fasciotomy
haemorrhage
haemorrhagic
''';

void main() {
  late ClinicalNoteComposerController controller;

  setUp(() async {
    Get.reset();
    final lexicon = Get.put(
      LexiconService(
        bundle: _Bundle({
          LexiconService.englishAsset: _english,
          LexiconService.clinicalAsset: _clinical,
        }),
      ),
    );
    await lexicon.load();
  });

  tearDown(Get.reset);

  final field = find.byKey(const Key('composer-field-note'));
  final wordMenu = find.byKey(const Key('composer-word-menu'));

  Future<SmartTextEditingController> pumpNote(
    WidgetTester tester, [
    String content = 'given',
  ]) async {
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
      database: MockDatabaseService(),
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
    await tester.tap(field);
    await tester.pump();
    return tester.widget<TextField>(field).controller!
        as SmartTextEditingController;
  }

  Future<void> typeAtEnd(WidgetTester tester, String suffix) async {
    final text = tester.widget<TextField>(field).controller!;
    await tester.enterText(field, '${text.text}$suffix');
    await tester.pump();
  }

  // The words on offer, top to bottom. Rows draw the typed part
  // highlighted, so they are RichText; chips and headers are other text.
  final candidates = _clinical.trim().split('\n').toSet();
  List<String> offered(WidgetTester tester) => [
    for (final t in tester.widgetList<RichText>(
      find.descendant(of: wordMenu, matching: find.byType(RichText)),
    ))
      if (candidates.contains(t.text.toPlainText())) t.text.toPlainText(),
  ];

  Finder row(String word) => find.descendant(
    of: wordMenu,
    matching: find.byWidgetPredicate(
      (w) => w is RichText && w.text.toPlainText() == word,
    ),
  );

  testWidgets('a clinical prefix offers the word, and Tab puts it in', (
    tester,
  ) async {
    final text = await pumpNote(tester);
    await typeAtEnd(tester, ' quox');
    expect(wordMenu, findsOneWidget);
    expect(find.descendant(of: wordMenu, matching: find.text('Words')), findsOneWidget);
    expect(offered(tester), containsAll(['quoxiclav', 'quoxicillin']));
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(text.text, endsWith('given quoxiclav'));
    expect(text.selection, TextSelection.collapsed(offset: text.text.length));
    expect(wordMenu, findsNothing);
  });

  testWidgets('the arrows choose, and the menu follows what is typed', (
    tester,
  ) async {
    final text = await pumpNote(tester);
    await typeAtEnd(tester, ' quox');
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(text.text, endsWith('given quoxicillin'));
  });

  testWidgets('Enter never takes a word', (tester) async {
    final text = await pumpNote(tester);
    await typeAtEnd(tester, ' quox');
    expect(wordMenu, findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(text.text, endsWith('given quox'));

    // The new line Enter types closes the menu.
    await typeAtEnd(tester, '\n');
    expect(wordMenu, findsNothing);
  });

  testWidgets('a tap on a row puts the word in, for a tablet', (tester) async {
    final text = await pumpNote(tester);
    await typeAtEnd(tester, ' fasc');
    await tester.tap(row('fasciotomy'));
    await tester.pump();
    expect(text.text, endsWith('given fasciotomy'));
  });

  testWidgets('the word is cased like the prefix', (tester) async {
    final text = await pumpNote(tester);
    await typeAtEnd(tester, '\nQuox');
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(text.text, endsWith('\nQuoxiclav'));
  });

  testWidgets('ordinary English and short prefixes offer nothing', (tester) async {
    await pumpNote(tester);
    await typeAtEnd(tester, ' pat');
    expect(wordMenu, findsNothing);
    await typeAtEnd(tester, ' am');
    expect(wordMenu, findsNothing);
  });

  testWidgets('triggers, tokens, code and identifiers are left alone', (
    tester,
  ) async {
    await pumpNote(tester);
    for (final typed in [' .quox', ' @quox', ' `quox', ' max_quox', ' 2quox']) {
      await typeAtEnd(tester, typed);
      expect(wordMenu, findsNothing, reason: typed);
      await typeAtEnd(tester, '\n');
    }
  });

  testWidgets('the phrase menu still wins after a dot', (tester) async {
    await pumpNote(tester);
    await typeAtEnd(tester, ' .quo');
    expect(wordMenu, findsNothing);
  });

  testWidgets('Escape turns the word away until the next one', (tester) async {
    await pumpNote(tester);
    await typeAtEnd(tester, ' quox');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(wordMenu, findsNothing);

    await typeAtEnd(tester, 'i');
    expect(wordMenu, findsNothing);

    await typeAtEnd(tester, ' fasc');
    expect(wordMenu, findsOneWidget);
  });

  testWidgets('a word just taken is not offered a longer one', (tester) async {
    final text = await pumpNote(tester);
    await typeAtEnd(tester, ' haemorr');
    expect(offered(tester).first, 'haemorrhage');
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(text.text, endsWith('haemorrhage'));
    // haemorrhagic would be on offer for "haemorrhage"; it is not asked for.
    expect(wordMenu, findsNothing);
  });

  testWidgets('clicking at the end of a word is not asking for one', (
    tester,
  ) async {
    final text = await pumpNote(tester, 'given quox');
    text.selection = TextSelection.collapsed(offset: text.text.length);
    await tester.pump();
    expect(wordMenu, findsNothing);
  });

  testWidgets('the toolbar turns word suggestions off', (tester) async {
    await pumpNote(tester);
    await tester.tap(find.byKey(const Key('smart-tools-spelling-menu-note')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('smart-tools-completion-toggle')));
    await tester.pumpAndSettle();
    await tester.tap(field);
    await tester.pump();
    await typeAtEnd(tester, ' quox');
    expect(wordMenu, findsNothing);
  });

  group('activeWordPrefix', () {
    DotTriggerMatch? prefixOf(String text, [int? caret]) {
      final c = SmartTextEditingController(text: text);
      c.selection = TextSelection.collapsed(offset: caret ?? text.length);
      return c.activeWordPrefix();
    }

    test('is the word of three letters or more ending at the caret', () {
      final p = prefixOf('the amox')!;
      expect((p.start, p.end, p.query, p.isWord), (4, 8, 'amox', true));
      expect(prefixOf('the am'), isNull);
    });

    test('is nothing in the middle of a word', () {
      expect(prefixOf('amoxicillin', 4), isNull);
    });

    test('is nothing inside a SmartList or code', () {
      expect(prefixOf('{amox|b}', 5), isNull);
      expect(prefixOf('`amox`', 5), isNull);
    });

    test('is nothing after a sigil, a digit or an underscore', () {
      for (final t in ['.amox', '@amox', '#amox', 'x_amox', '5amox', "o'amox"]) {
        expect(prefixOf(t), isNull, reason: t);
      }
    });

    test('is a word inside markdown emphasis', () {
      expect(prefixOf('**amox')!.query, 'amox');
    });
  });
}
