import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/app/routes/app_routes.dart';
import 'package:icrc_fieldhospital/ui/design_system/design_system.dart';
import 'package:icrc_fieldhospital/ui/features/dashboard/widgets/settings_sections.dart';

/// The Settings page opens one section at a time, named in its address.
void main() {
  group('SettingsSection', () {
    test('every section is found again by its slug', () {
      for (final s in SettingsSection.values) {
        expect(SettingsSection.fromSlug(s.slug), s);
      }
      expect(SettingsSection.values.map((s) => s.slug).toSet().length, SettingsSection.values.length);
    });

    test('no slug, or one that no longer exists, names no section', () {
      expect(SettingsSection.fromSlug(null), isNull);
      expect(SettingsSection.fromSlug('database'), isNull);
    });

    test("a section's address is the Settings page with it named", () {
      final uri = Uri.parse(SettingsSection.wards.location);
      expect(uri.path, Routes.SETTINGS);
      expect(uri.queryParameters, {'section': 'wards'});
    });

    test('every group lists at least one section', () {
      for (final g in SettingsGroup.values) {
        expect(SettingsSection.values.where((s) => s.group == g), isNotEmpty, reason: g.label);
      }
    });
  });

  group('SettingsSectionNav', () {
    Widget host(double scale, Widget child) => MaterialApp(
          theme: AppTheme.lightTheme,
          builder: (context, routes) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
            child: routes!,
          ),
          home: Scaffold(body: SingleChildScrollView(child: child)),
        );

    testWidgets('lists every section under its group and marks the open one', (tester) async {
      SettingsSection? opened;
      await tester.pumpWidget(host(
        1.0,
        SettingsSectionNav(
          selected: SettingsSection.wards,
          onSelected: (s) => opened = s,
          links: [SettingsLink(label: 'Pharmacy formulary', icon: Icons.medication, onTap: () {})],
        ),
      ));

      for (final g in SettingsGroup.values) {
        expect(find.text(g.label), findsOneWidget);
      }
      for (final s in SettingsSection.values) {
        expect(find.text(s.label), findsOneWidget);
      }
      expect(find.text('Catalogues'), findsOneWidget);
      expect(find.text('Pharmacy formulary'), findsOneWidget);

      expect(
        tester.getSemantics(find.byKey(const Key('settings-nav-wards'))),
        containsSemantics(isSelected: true),
      );

      await tester.tap(find.text('Care prompts'));
      expect(opened, SettingsSection.carePrompts);
    });

    testWidgets('no catalogues heading when none may be opened', (tester) async {
      await tester.pumpWidget(host(1.0, SettingsSectionNav(selected: null, onSelected: (_) {})));
      expect(find.text('Catalogues'), findsNothing);
    });

    for (final scale in const [1.0, 2.0]) {
      testWidgets('lays out on a phone at ${(scale * 100).round()}% text', (tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(host(scale, SettingsSectionNav(selected: SettingsSection.reviewIntervals, chevrons: true, onSelected: (_) {})));
        expect(tester.takeException(), isNull);
        expect(find.text('History review intervals'), findsOneWidget);
      });
    }
  });
}
