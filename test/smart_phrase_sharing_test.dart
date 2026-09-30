import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/smart_tools/smart_phrase.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/common/widgets/app_tab_bar.dart';
import 'package:icrc_fieldhospital/ui/features/dashboard/widgets/smart_phrases_panel.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/smart_tools/smart_phrase_library.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/smart_tools/smart_phrase_management_dialog.dart';

/// Phrases a clinician owns, shares, copies — and the hospital's, which
/// whoever configures the facility edits
/// (20261003100000_smart_phrases_can_be_shared.sql).
void main() {
  const me = 'user-me';
  const colleague = 'user-colleague';

  SmartPhrase personal(
    String id,
    String code, {
    String by = me,
    bool shared = false,
    String? author,
    DateTime? updatedAt,
  }) => SmartPhrase(
    id: id,
    code: code,
    title: 'Title $code',
    content: 'Content of $code',
    isSystem: false,
    shared: shared,
    createdBy: by,
    authorName: author,
    updatedAt: updatedAt,
  );

  group('SmartPhrase.normalizeCode', () {
    test('lower-cases, drops leading dots and keeps - and _', () {
      expect(SmartPhrase.normalizeCode('  .FAST_abd-2 '), 'fast_abd-2');
      expect(SmartPhrase.normalizeCode('..soap'), 'soap');
    });

    test('refuses spaces, punctuation, empty and over-long codes', () {
      expect(SmartPhrase.normalizeCode('two words'), isNull);
      expect(SmartPhrase.normalizeCode('a.b'), isNull);
      expect(SmartPhrase.normalizeCode('.'), isNull);
      expect(SmartPhrase.normalizeCode('x' * 41), isNull);
      expect(SmartPhrase.normalizeCode('x' * 40), 'x' * 40);
    });

    test('is the shape the database checks', () {
      final sql = File(
        'supabase/migrations/20261003100000_smart_phrases_can_be_shared.sql',
      ).readAsStringSync();
      expect(sql, contains(r"check (code ~ '^[a-z0-9_-]{1,40}$')"));
      expect(SmartPhrase.maxCodeLength, 40);
    });
  });

  group('SmartPhrase ownership and the phrases in use', () {
    test("ownerFor tells mine, the hospital's and a colleague's apart", () {
      expect(SmartPhraseCatalog.soap.ownerFor(me), SmartPhraseOwner.hospital);
      expect(personal('1', 'a').ownerFor(me), SmartPhraseOwner.mine);
      expect(
        personal('2', 'b', by: colleague, shared: true).ownerFor(me),
        SmartPhraseOwner.colleague,
      );
      // Offline, with nobody signed in, a personal phrase is the reader's.
      expect(
        personal('3', 'c', by: colleague).ownerFor(null),
        SmartPhraseOwner.mine,
      );
    });

    test("a code means one phrase: mine, then the hospital's, then shared", () {
      final mySoap = personal('mine-soap', 'soap');
      final theirSoap = personal(
        'their-soap',
        'soap',
        by: colleague,
        shared: true,
      );
      final theirVitals = personal(
        'their-vitals',
        'vitals',
        by: colleague,
        shared: true,
      );
      final theirFast = personal(
        'their-fast',
        'fast',
        by: colleague,
        shared: true,
      );

      final inUse = SmartPhraseCatalog.inUseBy([
        ...SmartPhraseCatalog.defaults,
        theirSoap,
        theirVitals,
        theirFast,
        mySoap,
      ], me);

      final byCode = {for (final p in inUse) p.code: p.id};
      expect(byCode['soap'], 'mine-soap');
      expect(byCode['vitals'], 'sys-vitals');
      expect(byCode['fast'], 'their-fast');
      expect(inUse.first.id, 'mine-soap', reason: 'my own phrases first');
      expect(inUse.last.id, 'their-fast', reason: "colleagues' last");
      expect(inUse.where((p) => p.code == 'soap'), hasLength(1));
    });

    test('two colleagues sharing one code: the newer one', () {
      final older = personal(
        'old',
        'fast',
        by: colleague,
        shared: true,
        updatedAt: DateTime(2026, 1, 1),
      );
      final newer = personal(
        'new',
        'fast',
        by: 'user-third',
        shared: true,
        updatedAt: DateTime(2026, 6, 1),
      );
      expect(SmartPhraseCatalog.inUseBy([older, newer], me).single.id, 'new');
    });
  });

  group('SmartPhrase rows', () {
    test('a client writes the phrase and whether it is shared, never who or '
        'when', () {
      final p = personal(
        'id-1',
        'fast',
        shared: true,
        author: 'Dr A',
      ).copyWith(createdAt: DateTime(2026));
      final update = p.toWriteRow();
      expect(
        update.keys,
        unorderedEquals([
          'code',
          'title',
          'content',
          'category',
          'description',
          'shared',
        ]),
      );
      expect(update['shared'], isTrue);
      expect(p.toWriteRow(inserting: true)['is_system'], isFalse);
    });

    test('a hospital phrase is never written as shared', () {
      final p = SmartPhraseCatalog.soap.copyWith(shared: true);
      expect(p.toWriteRow()['shared'], isFalse);
    });

    test("fromMap reads shared and the author's name", () {
      final p = SmartPhrase.fromMap({
        'id': 'x',
        'code': 'fast',
        'title': 'FAST',
        'content': 'c',
        'is_system': false,
        'shared': true,
        'author_name': 'Dr Colleague',
        'created_by': colleague,
      });
      expect(p.shared, isTrue);
      expect(p.authorName, 'Dr Colleague');
      expect(SmartPhrase.fromMap(p.toMap()).shared, isTrue);
    });
  });

  group("MockDatabaseService keeps the database's rules", () {
    late MockDatabaseService db;
    setUp(() => db = MockDatabaseService());

    test(
      "an edit keeps who wrote it, when, and whether it is the hospital's",
      () async {
        final id = await db.addSmartPhrase(personal('', 'fast'));
        final saved = (await db.getSmartPhrasesOnce()).firstWhere(
          (p) => p.id == id,
        );
        await db.updateSmartPhrase(
          saved.copyWith(
            content: 'changed',
            shared: true,
            isSystem: true,
            createdBy: 'someone-else',
          ),
        );
        final after = (await db.getSmartPhrasesOnce()).firstWhere(
          (p) => p.id == id,
        );
        expect(after.content, 'changed');
        expect(after.shared, isTrue);
        expect(after.isSystem, isFalse);
        expect(after.createdBy, me);
        expect(after.createdAt, saved.createdAt);
      },
    );

    test('one code per author, and one per hospital', () async {
      await db.addSmartPhrase(personal('', 'fast'));
      expect(
        () => db.addSmartPhrase(personal('', 'fast')),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            'You already have a .fast phrase.',
          ),
        ),
      );
      // A colleague may have their own .fast, and anyone their own .soap.
      await db.addSmartPhrase(personal('', 'fast', by: colleague));
      await db.addSmartPhrase(personal('', 'soap'));
      expect(
        () => db.addSmartPhrase(SmartPhraseCatalog.soap.copyWith(id: '')),
        throwsA(isA<StateError>()),
      );
    });
  });

  group('SmartPhraseLibrary', () {
    late MockDatabaseService db;

    setUp(() {
      Get.reset();
      db = MockDatabaseService();
      Get.put<DatabaseService>(db);
    });
    tearDown(Get.reset);

    Future<void> pumpLibrary(
      WidgetTester tester, {
      bool canManageHospital = false,
      SmartPhraseFilter filter = SmartPhraseFilter.all,
    }) async {
      await tester.binding.setSurfaceSize(const Size(1100, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(16),
              child: SmartPhraseLibrary(
                key: ValueKey('$canManageHospital-$filter'),
                currentUserId: me,
                canManageHospital: canManageHospital,
                initialFilter: filter,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> openActions(WidgetTester tester, String id) async {
      final button = find.byKey(Key('smart-phrase-actions-$id'));
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();
    }

    testWidgets("a colleague's shared phrase says whose it is, and copies "
        'into mine', (tester) async {
      await db.addSmartPhrase(
        personal(
          'theirs',
          'fast',
          by: colleague,
          shared: true,
          author: 'Dr Colleague',
        ),
      );
      await pumpLibrary(tester, filter: SmartPhraseFilter.shared);

      expect(find.text('.fast'), findsOneWidget);
      expect(find.text('SHARED BY DR COLLEAGUE'), findsOneWidget);

      await openActions(tester, 'theirs');
      expect(find.text('Edit'), findsNothing);
      expect(find.text('Delete'), findsNothing);
      await tester.tap(find.text('Copy to my phrases'));
      await tester.pumpAndSettle();

      expect(find.text('Copy to My Phrases'), findsOneWidget);
      await tester.enterText(
        find.byKey(const Key('phrase-editor-code-input')),
        'myfast',
      );
      await tester.tap(find.byKey(const Key('phrase-editor-save-btn')));
      await tester.pumpAndSettle();

      final mine = (await db.getSmartPhrasesOnce())
          .where((p) => p.code == 'myfast')
          .single;
      expect(mine.createdBy, me);
      expect(mine.shared, isFalse);
      expect(mine.content, 'Content of fast');
    });

    testWidgets('sharing one of mine from its menu, and taking it back', (
      tester,
    ) async {
      await db.addSmartPhrase(personal('mine', 'wound'));
      await pumpLibrary(tester, filter: SmartPhraseFilter.mine);

      await openActions(tester, 'mine');
      await tester.tap(find.text('Share with everyone'));
      await tester.pumpAndSettle();
      var saved = (await db.getSmartPhrasesOnce()).firstWhere(
        (p) => p.id == 'mine',
      );
      expect(saved.shared, isTrue);
      expect(find.text('MINE · SHARED'), findsOneWidget);

      await openActions(tester, 'mine');
      await tester.tap(find.text('Stop sharing'));
      await tester.pumpAndSettle();
      saved = (await db.getSmartPhrasesOnce()).firstWhere(
        (p) => p.id == 'mine',
      );
      expect(saved.shared, isFalse);
    });

    testWidgets('editing one of mine saves it, and a taken code is refused', (
      tester,
    ) async {
      await db.addSmartPhrase(personal('one', 'wound'));
      await db.addSmartPhrase(personal('two', 'drain'));
      await pumpLibrary(tester, filter: SmartPhraseFilter.mine);

      await openActions(tester, 'one');
      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();
      expect(find.text('Edit SmartPhrase'), findsOneWidget);

      await tester.enterText(
        find.byKey(const Key('phrase-editor-code-input')),
        'drain',
      );
      await tester.tap(find.byKey(const Key('phrase-editor-save-btn')));
      await tester.pumpAndSettle();
      expect(find.text('You already have .drain'), findsOneWidget);

      await tester.enterText(
        find.byKey(const Key('phrase-editor-code-input')),
        'wound2',
      );
      await tester.enterText(
        find.byKey(const Key('phrase-editor-content-input')),
        'Wound clean and dry.',
      );
      await tester.ensureVisible(
        find.byKey(const Key('phrase-editor-share-switch')),
      );
      await tester.tap(find.byKey(const Key('phrase-editor-share-switch')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('phrase-editor-save-btn')));
      await tester.pumpAndSettle();

      final saved = (await db.getSmartPhrasesOnce()).firstWhere(
        (p) => p.id == 'one',
      );
      expect(saved.code, 'wound2');
      expect(saved.content, 'Wound clean and dry.');
      expect(saved.shared, isTrue);
    });

    testWidgets('a clinician cannot edit a hospital phrase, only copy it', (
      tester,
    ) async {
      await pumpLibrary(tester, filter: SmartPhraseFilter.hospital);
      await openActions(tester, 'sys-burn');
      expect(find.text('Copy to my phrases'), findsOneWidget);
      expect(find.text('Edit'), findsNothing);
      expect(find.text('Delete'), findsNothing);
    });

    testWidgets('whoever configures the facility edits a hospital phrase', (
      tester,
    ) async {
      await pumpLibrary(
        tester,
        canManageHospital: true,
        filter: SmartPhraseFilter.hospital,
      );
      await openActions(tester, 'sys-burn');
      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();
      expect(find.text('Edit Hospital Phrase'), findsOneWidget);
      expect(find.byKey(const Key('phrase-editor-share-switch')), findsNothing);

      await tester.enterText(
        find.byKey(const Key('phrase-editor-title-input')),
        'Burn Assessment (revised)',
      );
      await tester.tap(find.byKey(const Key('phrase-editor-save-btn')));
      await tester.pumpAndSettle();

      final burn = (await db.getSmartPhrasesOnce()).firstWhere(
        (p) => p.id == 'sys-burn',
      );
      expect(burn.title, 'Burn Assessment (revised)');
      expect(burn.isSystem, isTrue);
    });

    testWidgets(
      "a manager adds a colleague's shared phrase to the hospital's",
      (tester) async {
        await db.addSmartPhrase(
          personal('theirs', 'fast', by: colleague, shared: true),
        );
        await pumpLibrary(
          tester,
          canManageHospital: true,
          filter: SmartPhraseFilter.shared,
        );

        await openActions(tester, 'theirs');
        await tester.tap(find.text('Add to hospital library'));
        await tester.pumpAndSettle();
        expect(find.text('Add to Hospital Library'), findsOneWidget);
        await tester.tap(find.byKey(const Key('phrase-editor-save-btn')));
        await tester.pumpAndSettle();

        final hospitalFast = (await db.getSmartPhrasesOnce()).where(
          (p) => p.code == 'fast' && p.isSystem,
        );
        expect(hospitalFast, hasLength(1));
      },
    );

    testWidgets("my own .soap says the hospital's is not in my notes", (
      tester,
    ) async {
      await db.addSmartPhrase(personal('mine-soap', 'soap'));
      await pumpLibrary(tester, filter: SmartPhraseFilter.hospital);
      // The list is lazy, so the card is scrolled to rather than assumed
      // built: where .soap sits depends on how many phrases the hospital has.
      await tester.scrollUntilVisible(
        find.byKey(const Key('smart-phrase-card-sys-soap')),
        200,
        scrollable: find.descendant(
          of: find.byType(ListView),
          matching: find.byType(Scrollable),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('smart-phrase-shadowed-sys-soap')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('smart-phrase-shadowed-sys-burn')),
        findsNothing,
      );
    });
  });

  group('Where phrases are managed', () {
    setUp(() {
      Get.reset();
      Get.put<DatabaseService>(MockDatabaseService());
    });
    tearDown(Get.reset);

    testWidgets("the composer's dialog inserts the phrase chosen", (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1100, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      SmartPhrase? chosen;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async {
                  chosen = await SmartPhraseManagementDialog.show(context);
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('smart-phrase-insert-burn')));
      await tester.pumpAndSettle();
      expect(chosen?.code, 'burn');
      expect(find.text('SmartPhrase Library'), findsNothing);
    });

    testWidgets("Settings opens the library at the hospital's phrases", (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1200, 1000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(child: SmartPhrasesPanel()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('SmartPhrases'), findsOneWidget);
      expect(find.text('.burn'), findsOneWidget);
      final filter = tester.widget<AppTabBar<SmartPhraseFilter>>(
        find.byKey(const Key('smart-phrase-filter')),
      );
      expect(filter.selectedValue, SmartPhraseFilter.hospital);
    });
  });
}
