import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/ui/features/common/command_palette/command_palette.dart';

void main() {
  group('CommandItem matching tests', () {
    test('matches title and keywords case-insensitively', () {
      final item = CommandItem(
        id: 'test_vital',
        title: 'Record Vital Signs',
        subtitle: 'Add BP, Pulse, SpO2',
        icon: Icons.favorite,
        category: CommandCategory.contextual,
        keywords: const ['bp', 'pulse', 'temp'],
        onExecute: () {},
      );

      expect(item.matches(''), isTrue);
      expect(item.matches('vital'), isTrue);
      expect(item.matches('RECORD'), isTrue);
      expect(item.matches('pulse'), isTrue);
      expect(item.matches('bp'), isTrue);
      expect(item.matches('radiology'), isFalse);
    });
  });

  group('CommandPaletteConfig feature toggle tests', () {
    test('enabling and disabling updates isEnabled state', () {
      CommandPaletteConfig.setEnabled(true);
      expect(CommandPaletteConfig.isEnabled.value, isTrue);

      CommandPaletteConfig.setEnabled(false);
      expect(CommandPaletteConfig.isEnabled.value, isFalse);

      CommandPaletteConfig.setEnabled(true);
    });
  });

  group('CommandRegistryService provider registration tests', () {
    test('registers and unregisters contextual command providers', () {
      final registry = CommandRegistryService.to;

      registry.registerProvider('custom_view_key', (context) {
        return [
          CommandItem(
            id: 'custom_action',
            title: 'Custom Screen Action',
            icon: Icons.star,
            category: CommandCategory.contextual,
            onExecute: () {},
          ),
        ];
      });

      // We can verify that provider map is populated and can be unregistered
      registry.unregisterProvider('custom_view_key');
    });
  });

  group('CommandPaletteTriggerButton tests', () {
    testWidgets('renders minimalist pill trigger with minimal: true', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: CommandPaletteTriggerButton(minimal: true),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(CommandPaletteTriggerButton), findsOneWidget);
      expect(find.byType(Tooltip), findsWidgets);
      expect(find.byIcon(Icons.search), findsNothing); // Uses LucideIcons.search
      // Does not render bulky placeholder in minimal mode
      expect(find.text('Search or command...'), findsNothing);
    });

    testWidgets('renders full-sized trigger by default with placeholder', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: CommandPaletteTriggerButton(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(CommandPaletteTriggerButton), findsOneWidget);
      expect(find.text('Search or command...'), findsOneWidget);
    });

    testWidgets('respects showHeaderButton toggle', (tester) async {
      CommandPaletteConfig.setShowHeaderButton(false);
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: CommandPaletteTriggerButton(minimal: true),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(InkWell), findsNothing);

      CommandPaletteConfig.setShowHeaderButton(true);
      await tester.pumpAndSettle();
      expect(find.byType(InkWell), findsOneWidget);
    });
  });
}
