import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/smart_tools/smart_phrase.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/dashboard/widgets/smart_phrases_panel.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/smart_tools/smart_phrase_library.dart';

void main() {
  setUp(Get.reset);

  testWidgets(
    'SmartPhrasesPanel renders modern template-like design and expands phrase details',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1200, 1000));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final mockDb = MockDatabaseService();
      Get.put<DatabaseService>(mockDb);

      await mockDb.addSmartPhrase(
        const SmartPhrase(
          id: 'sp-fast',
          code: 'fast',
          title: 'FAST Ultrasound Protocol',
          content:
              'RUQ: {free fluid|negative}, LUQ: {free fluid|negative}, Pelvis: {free fluid|negative}. Vitals: @VITALS@',
          category: 'Emergency',
          department: 'ER / Resus',
          description: 'Rapid ultrasound exam for trauma assessment',
          isSystem: true,
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: SmartPhrasesPanel(
                database: mockDb,
                initialFilter: SmartPhraseFilter.all,
              ),
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      // Verify Title & Header Action Button
      expect(find.text('SmartPhrases'), findsOneWidget);
      expect(find.byKey(const Key('smart-phrase-new-btn')), findsOneWidget);

      // Verify Search Input & AppTabBar Tabs
      expect(
        find.byKey(const Key('smart-phrase-search-input')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('smart-phrase-filter')), findsOneWidget);

      // Verify Phrase Card
      expect(find.text('.fast'), findsOneWidget);
      expect(find.text('FAST Ultrasound Protocol'), findsOneWidget);
      expect(find.text('HOSPITAL STANDARD'), findsWidgets);
      expect(find.text('Emergency'), findsWidgets);
      expect(find.text('ER / Resus'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('smart-phrases-panel-card-sp-fast')),
          matching: find.text('1 dynamic token'),
        ),
        findsOneWidget,
      );
      expect(find.text('3 picklists'), findsOneWidget);

      // Filter to fast
      await tester.enterText(
        find.byKey(const Key('smart-phrase-search-input')),
        'fast',
      );
      await tester.pumpAndSettle();

      // Tap expand button to inspect content preview
      await tester.tap(find.byTooltip('View template content').first);
      await tester.pumpAndSettle();

      expect(find.text('Phrase Template Preview'), findsOneWidget);
      expect(find.text('Copy Template Text'), findsOneWidget);
      expect(find.text('Detected Dynamic Tokens:'), findsOneWidget);
      expect(find.text('Detected Picklist Placeholders:'), findsOneWidget);
      expect(find.textContaining('@VITALS@'), findsWidgets);

      // Test non-matching Search Filter
      await tester.enterText(
        find.byKey(const Key('smart-phrase-search-input')),
        'nonexistentquery',
      );
      await tester.pumpAndSettle();
      expect(
        find.text('No smartphrases match "nonexistentquery"'),
        findsOneWidget,
      );
    },
  );
}
