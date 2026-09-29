import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/smart_tools/smart_phrase.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/smart_tools/smart_phrase_management_dialog.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/smart_tools/smart_tools_action_bar.dart';

void main() {
  group('SmartPhrase Database Persistence (MockDatabaseService)', () {
    late MockDatabaseService db;

    setUp(() {
      Get.reset();
      db = MockDatabaseService();
      Get.put<DatabaseService>(db);
    });

    tearDown(() => Get.reset());

    test('retrieves default catalog phrases on initialization', () async {
      final phrases = await db.getSmartPhrasesOnce();
      expect(phrases.isNotEmpty, isTrue);
      expect(phrases.any((p) => p.code == 'vitals'), isTrue);
      expect(phrases.any((p) => p.code == 'soap'), isTrue);
      expect(phrases.any((p) => p.code == 'burn'), isTrue);
    });

    test('adds custom clinician smart phrase and updates stream', () async {
      final initialPhrases = await db.getSmartPhrasesOnce();
      final initialCount = initialPhrases.length;

      final custom = SmartPhrase(
        id: '',
        code: 'wound_clean',
        title: 'Wound Debridement & Irrigation',
        content: 'Wound irrigated with 500ml saline. Dressing applied.',
        category: 'Surgical',
        isSystem: false,
        createdBy: 'doc_123',
      );

      final newId = await db.addSmartPhrase(custom);
      expect(newId.isNotEmpty, isTrue);

      final updated = await db.getSmartPhrasesOnce();
      expect(updated.length, equals(initialCount + 1));
      final saved = updated.firstWhere((p) => p.id == newId);
      expect(saved.code, equals('wound_clean'));
      expect(saved.title, equals('Wound Debridement & Irrigation'));
      expect(saved.isSystem, isFalse);
      expect(saved.createdBy, equals('doc_123'));
      expect(saved.createdAt, isNotNull);
    });

    test('updates existing phrase content and updatedAt timestamp', () async {
      final phrase = SmartPhrase(
        id: 'phrase_to_edit',
        code: 'abx',
        title: 'Antibiotic Protocol',
        content: 'Ceftriaxone 1g IV daily.',
        category: 'Pharmacy',
        isSystem: false,
      );

      await db.addSmartPhrase(phrase);

      final modified = phrase.copyWith(
        title: 'Updated Antibiotic Protocol',
        content: 'Ceftriaxone 2g IV daily.',
      );

      await db.updateSmartPhrase(modified);

      final all = await db.getSmartPhrasesOnce();
      final found = all.firstWhere((p) => p.id == 'phrase_to_edit');
      expect(found.title, equals('Updated Antibiotic Protocol'));
      expect(found.content, equals('Ceftriaxone 2g IV daily.'));
      expect(found.updatedAt, isNotNull);
    });

    test('deletes custom phrase from store', () async {
      final phrase = SmartPhrase(
        id: 'del_123',
        code: 'to_delete',
        title: 'Temporary Note',
        content: 'Delete me soon.',
        category: 'General',
        isSystem: false,
      );

      await db.addSmartPhrase(phrase);
      var all = await db.getSmartPhrasesOnce();
      expect(all.any((p) => p.id == 'del_123'), isTrue);

      await db.deleteSmartPhrase('del_123');
      all = await db.getSmartPhrasesOnce();
      expect(all.any((p) => p.id == 'del_123'), isFalse);
    });
  });

  group('SmartPhraseManagementDialog Widget Tests', () {
    late MockDatabaseService db;

    setUp(() {
      Get.reset();
      db = MockDatabaseService();
      Get.put<DatabaseService>(db);
    });

    tearDown(() => Get.reset());

    Widget createTestApp(Widget child) {
      return MaterialApp(
        home: Scaffold(
          body: child,
        ),
      );
    }

    testWidgets('displays phrase list with search and filter controls',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1000, 800));
      await tester.pumpWidget(createTestApp(
        const SmartPhraseManagementDialog(),
      ));
      await tester.pumpAndSettle();

      expect(find.text('SmartPhrase Library'), findsOneWidget);
      expect(find.byKey(const Key('smart-phrase-search-input')), findsOneWidget);
      expect(find.byKey(const Key('smart-phrase-new-btn')), findsOneWidget);
      // In code order: the first of the hospital's phrases is on screen.
      expect(find.text('.burn'), findsOneWidget);

      // Search for specific phrase
      await tester.enterText(
        find.byKey(const Key('smart-phrase-search-input')),
        'burn',
      );
      await tester.pumpAndSettle();

      expect(find.text('.burn'), findsOneWidget);
      expect(find.text('.soap'), findsNothing);
    });

    testWidgets('creates custom smart phrase with token chip insertion',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1000, 800));
      await tester.pumpWidget(createTestApp(
        const SmartPhraseManagementDialog(),
      ));
      await tester.pumpAndSettle();

      // Tap "+ New Phrase"
      await tester.tap(find.byKey(const Key('smart-phrase-new-btn')));
      await tester.pumpAndSettle();

      expect(find.text('New SmartPhrase'), findsOneWidget);

      // Enter code and title
      await tester.enterText(
        find.byKey(const Key('phrase-editor-code-input')),
        'neuro_check',
      );
      await tester.enterText(
        find.byKey(const Key('phrase-editor-title-input')),
        'Neurological Exam',
      );

      // Click helper token chip @VITALS@
      await tester.tap(find.text('@VITALS@'));
      await tester.pumpAndSettle();

      // Enter additional content
      final contentField = find.byKey(const Key('phrase-editor-content-input'));
      final currentContent = tester.widget<TextFormField>(contentField).controller!.text;
      expect(currentContent, contains('@VITALS@'));

      // Tap save
      await tester.tap(find.byKey(const Key('phrase-editor-save-btn')));
      await tester.pumpAndSettle();

      // Dialog closed and phrase saved in db
      final allPhrases = await db.getSmartPhrasesOnce();
      expect(allPhrases.any((p) => p.code == 'neuro_check'), isTrue);
    });
  });

  group('SmartToolsActionBar Management Integration', () {
    testWidgets('renders custom phrases and Manage Phrases menu item',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 600));

      final customPhrases = [
        const SmartPhrase(
          id: 'custom_1',
          code: 'fast',
          title: 'FAST Exam',
          content: 'FAST Exam negative.',
          isSystem: false,
        ),
      ];

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SmartToolsActionBar(
            sectionKey: 'test',
            unresolvedCount: 0,
            availablePhrases: customPhrases,
            onJumpNextSmartList: () {},
            onSelectPhrase: (_) {},
            onInsertToken: (_) {},
          ),
        ),
      ));
      await tester.pumpAndSettle();

      // Open .Phrases menu
      final phrasesBtn = find.byKey(const Key('smart-tools-phrases-menu-test'));
      expect(phrasesBtn, findsOneWidget);
      await tester.tap(phrasesBtn);
      await tester.pumpAndSettle();

      expect(find.text('.fast'), findsOneWidget);
      expect(find.text('Manage Phrases...'), findsOneWidget);
    });
  });
}
