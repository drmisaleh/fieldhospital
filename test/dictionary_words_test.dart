import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/clinical_entry.dart';
import 'package:icrc_fieldhospital/data/models/dictionary_word.dart';
import 'package:icrc_fieldhospital/data/models/user_profile.dart';
import 'package:icrc_fieldhospital/data/repositories/auth_repository.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/data/services/lexicon/lexicon_service.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/ui/features/dashboard/widgets/shared_dictionary_panel.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/clinical_note_composer_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/clinical_note_composer.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/smart_tools/smart_text_editing_controller.dart';

/// The signed-in user is whoever [who] says, so the mock database's
/// row-level security can be seen from more than one chair.
class _Auth extends MockAuthService {
  UserProfile? who;

  @override
  UserProfile? get currentUser => who;
}

UserProfile _user(String uid, {String role = 'doctor'}) =>
    UserProfile(uid: uid, name: uid, email: '$uid@x.org', role: role);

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

Future<LexiconService> _lexicon() async {
  final lexicon = LexiconService(
    bundle: _Bundle({
      LexiconService.englishAsset: 'the\nof\nconsult\nnote\ntitle\ngiven\n',
      LexiconService.clinicalAsset: 'femur\n',
    }),
  );
  await lexicon.load();
  return lexicon;
}

void main() {
  late _Auth auth;
  late MockDatabaseService db;

  setUp(() {
    Get.reset();
    auth = Get.put<AuthService>(_Auth()) as _Auth;
    auth.who = _user('u1');
    db = MockDatabaseService();
  });

  tearDown(Get.reset);

  group('the word shape', () {
    test("the database's check and the Dart normaliser agree", () {
      final sql = File(
        'supabase/migrations/20261001100000_dictionary_words.sql',
      ).readAsStringSync();
      final regex = RegExp(r"word ~ '(.*)'").firstMatch(sql)!.group(1)!;
      expect(
        regex.replaceAll("''", "'"),
        DictionaryWord.shape.pattern.replaceAll('(?:', '('),
      );
      expect(
        sql,
        contains('char_length(word) between 1 and ${DictionaryWord.maxLength}'),
      );
    });

    test('normalize keeps one word and refuses anything else', () {
      expect(DictionaryWord.normalize('  Quoxin '), 'Quoxin');
      expect(DictionaryWord.normalize('o\u2019clock'), "o'clock");
      expect(DictionaryWord.normalize('two words'), isNull);
      expect(DictionaryWord.normalize('x5'), isNull);
      expect(DictionaryWord.normalize('ex-fix'), isNull);
      expect(DictionaryWord.normalize(''), isNull);
      expect(DictionaryWord.normalize('a' * 65), isNull);
    });
  });

  group('the mock database, as row-level security has it', () {
    test('a personal word is its owner\'s alone; a shared one is everyone\'s', () async {
      await db.addDictionaryWord('Quoxin');
      await db.addDictionaryWord('Zorbitol', scope: DictionaryScope.shared);
      auth.who = _user('u2');
      final seen = await db.getDictionaryWordsStream().first;
      expect(seen.map((w) => w.word), ['Zorbitol']);
    });

    test('adding a word twice is not an error and keeps one', () async {
      await db.addDictionaryWord('Quoxin');
      await db.addDictionaryWord('quoxin');
      expect(await db.getDictionaryWordsStream().first, hasLength(1));
    });

    test('anything but one word is refused', () {
      expect(() => db.addDictionaryWord('two words'), throwsArgumentError);
    });

    test('popular words need two clinicians, and leave once shared', () async {
      await db.addDictionaryWord('Quoxin');
      await db.addDictionaryWord('Loneword');
      auth.who = _user('u2');
      await db.addDictionaryWord('quoxin');
      final popular = await db.getPopularPersonalWords();
      expect(popular.map((p) => (p.word, p.users)), [('Quoxin', 2)]);

      await db.addDictionaryWord('Quoxin', scope: DictionaryScope.shared);
      expect(await db.getPopularPersonalWords(), isEmpty);
    });

    test('removing a word removes it', () async {
      await db.addDictionaryWord('Quoxin');
      final id = (await db.getDictionaryWordsStream().first).single.id;
      await db.removeDictionaryWord(id);
      expect(await db.getDictionaryWordsStream().first, isEmpty);
    });
  });

  group('the lexicon follows the signed-in user\'s dictionary', () {
    test('personal and shared words are known, and personal ones offered first', () async {
      final lexicon = await _lexicon();
      await db.addDictionaryWord('Quoxin');
      await db.addDictionaryWord('Quoxinol', scope: DictionaryScope.shared);
      lexicon.followDictionary(db, 'u1');
      await Future<void>.delayed(Duration.zero);
      expect(lexicon.lexicon.value.contains('quoxin'), isTrue);
      expect(lexicon.lexicon.value.contains('quoxinol'), isTrue);
      expect(lexicon.lexicon.value.complete('quo').first, 'quoxin');
    });

    test('a new word reaches the lexicon as it is added', () async {
      final lexicon = await _lexicon();
      lexicon.followDictionary(db, 'u1');
      await Future<void>.delayed(Duration.zero);
      await db.addDictionaryWord('Quoxin');
      await Future<void>.delayed(Duration.zero);
      expect(lexicon.lexicon.value.contains('quoxin'), isTrue);
    });

    test('another user drops the last one\'s words, learned ones included', () async {
      final lexicon = await _lexicon();
      await db.addDictionaryWord('Quoxin');
      lexicon.followDictionary(db, 'u1');
      lexicon.learnWord('Zorbitol');
      await Future<void>.delayed(Duration.zero);
      expect(lexicon.lexicon.value.contains('zorbitol'), isTrue);

      auth.who = _user('u2');
      lexicon.followDictionary(db, 'u2');
      await Future<void>.delayed(Duration.zero);
      expect(lexicon.lexicon.value.contains('quoxin'), isFalse);
      expect(lexicon.lexicon.value.contains('zorbitol'), isFalse);
    });

    test('signing out leaves only the bundled lists', () async {
      final lexicon = await _lexicon();
      await db.addDictionaryWord('Quoxin');
      lexicon.followDictionary(db, 'u1');
      await Future<void>.delayed(Duration.zero);
      lexicon.followDictionary(db, null);
      expect(lexicon.lexicon.value.contains('quoxin'), isFalse);
      expect(lexicon.lexicon.value.contains('femur'), isTrue);
    });
  });

  testWidgets('"Add to my dictionary" saves the word and clears it at once', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final lexicon = Get.put(await _lexicon());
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
      genericNote: GenericNoteData(title: 'Consult', content: 'quoxin given'),
    );
    final controller = ClinicalNoteComposerController(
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
    final field = find.byKey(const Key('composer-field-note'));
    final text =
        tester.widget<TextField>(field).controller! as SmartTextEditingController;
    expect(text.misspellings.map((m) => m.word), ['quoxin']);

    final state = tester.state<EditableTextState>(
      find.descendant(of: field, matching: find.byType(EditableText)),
    );
    final at = state.renderEditable.getLocalRectForCaret(
      TextPosition(offset: text.text.indexOf('quoxin') + 2),
    );
    await tester.tapAt(state.renderEditable.localToGlobal(at.center));
    await tester.pump();
    await tester.pump();
    await tester.tap(find.text('Add to my dictionary'));
    await tester.pumpAndSettle();

    expect(text.misspellings, isEmpty);
    expect(lexicon.lexicon.value.contains('quoxin'), isTrue);
    final saved = await db.getDictionaryWordsStream().first;
    expect(saved.map((w) => (w.word, w.scope)), [
      ('quoxin', DictionaryScope.personal),
    ]);
  });

  group('the shared dictionary panel', () {
    Future<void> pumpPanel(WidgetTester tester, {required String role}) async {
      tester.view.physicalSize = const Size(1000, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final controller = Get.put(AuthController(AuthRepository(auth)));
      controller.user.value = _user('u1', role: role);
      // Permissions are refused until the role matrix has loaded.
      await tester.runAsync(controller.loadRolesCache);
      await tester.pump();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: SharedDictionaryPanel(database: db),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('anyone reads the hospital\'s words, without the controls', (
      tester,
    ) async {
      await db.addDictionaryWord('Zorbitol', scope: DictionaryScope.shared);
      await pumpPanel(tester, role: 'doctor');
      expect(find.text('Zorbitol'), findsOneWidget);
      expect(find.byKey(const Key('shared-dictionary-input')), findsNothing);
      expect(find.text('Added by several clinicians'), findsNothing);
    });

    testWidgets('an administrator adds a word for everyone', (tester) async {
      await pumpPanel(tester, role: 'admin');
      expect(find.byKey(const Key('shared-dictionary-input')), findsOneWidget);
      await tester.enterText(
        find.byKey(const Key('shared-dictionary-input')),
        'Quoxin',
      );
      await tester.tap(find.byKey(const Key('shared-dictionary-add')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('shared-dictionary-word-Quoxin')), findsOneWidget);
    });

    testWidgets('an administrator promotes a word several clinicians added', (
      tester,
    ) async {
      await db.addDictionaryWord('Quoxin');
      auth.who = _user('u2');
      await db.addDictionaryWord('quoxin');
      auth.who = _user('u1');
      await pumpPanel(tester, role: 'admin');
      final promote = find.byKey(const Key('shared-dictionary-promote-Quoxin'));
      expect(promote, findsOneWidget);
      expect(find.text('Quoxin · 2'), findsOneWidget);

      await tester.tap(promote);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('shared-dictionary-word-Quoxin')), findsOneWidget);
      expect(promote, findsNothing);
    });
  });
}
