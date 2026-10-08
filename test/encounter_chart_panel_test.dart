import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:icrc_fieldhospital/app/routes/app_links.dart';
import 'package:icrc_fieldhospital/app/theme/app_theme.dart';
import 'package:icrc_fieldhospital/data/models/clinical_module.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/encounter/encounter_chart_panel.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/encounter/encounter_chart_tab_body.dart';

/// A board with something typed on it, to tell a kept board from a rebuilt
/// one.
class _Board extends StatelessWidget {
  final TextEditingController controller;

  const _Board(this.controller);

  @override
  Widget build(BuildContext context) => Material(
    child: TextField(key: const Key('board-field'), controller: controller),
  );
}

Widget _app(Widget child, {double width = 1200}) => MaterialApp(
  theme: AppTheme.lightTheme,
  home: Scaffold(
    body: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: width, height: 700, child: child),
    ),
  ),
);

void main() {
  group('the board and its panel', () {
    late TextEditingController typed;
    setUp(() => typed = TextEditingController());
    tearDown(() => typed.dispose());

    // Room for the widest layout; each test sizes the box it is given.
    void wideView(WidgetTester tester) {
      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
    }

    const panel = ColoredBox(
      key: Key('panel'),
      color: Colors.transparent,
      child: SizedBox.expand(),
    );

    testWidgets('no panel: the board alone', (tester) async {
      wideView(tester);
      await tester.pumpWidget(_app(EncounterPanelLayout(board: _Board(typed))));
      expect(find.byKey(const Key('board-field')), findsOneWidget);
      expect(find.byKey(const Key('panel')), findsNothing);
    });

    testWidgets('wide: the panel sits beside the board and takes more room', (
      tester,
    ) async {
      wideView(tester);
      await tester.pumpWidget(
        _app(EncounterPanelLayout(board: _Board(typed), panel: panel)),
      );
      final board = tester.getRect(find.byKey(const Key('board-field')));
      final side = tester.getRect(find.byKey(const Key('panel')));
      expect(board.right, lessThanOrEqualTo(side.left));
      expect(side.width, greaterThan(board.width));
    });

    testWidgets('narrow: the panel covers the board', (tester) async {
      wideView(tester);
      await tester.pumpWidget(
        _app(
          EncounterPanelLayout(board: _Board(typed), panel: panel),
          width: AppBreakpoints.split - 1,
        ),
      );
      expect(find.byKey(const Key('board-field')), findsNothing);
      expect(
        tester.getSize(find.byKey(const Key('panel'))).width,
        AppBreakpoints.split - 1,
      );
    });

    testWidgets(
      'what was typed on the board survives the panel opening and closing, '
      'at either width',
      (tester) async {
        wideView(tester);
        await tester.pumpWidget(
          _app(EncounterPanelLayout(board: _Board(typed))),
        );
        await tester.enterText(find.byKey(const Key('board-field')), 'GCS 14');
        final before = tester.state(find.byType(EditableText));

        // Beside it, then over it, then gone: the same field throughout.
        await tester.pumpWidget(
          _app(EncounterPanelLayout(board: _Board(typed), panel: panel)),
        );
        expect(tester.state(find.byType(EditableText)), same(before));

        await tester.pumpWidget(
          _app(
            EncounterPanelLayout(board: _Board(typed), panel: panel),
            width: AppBreakpoints.split - 1,
          ),
        );
        expect(
          tester.state(find.byType(EditableText, skipOffstage: false)),
          same(before),
        );

        await tester.pumpWidget(
          _app(EncounterPanelLayout(board: _Board(typed))),
        );
        expect(tester.state(find.byType(EditableText)), same(before));
        expect(find.text('GCS 14'), findsOneWidget);
      },
    );
  });

  group('the panel lives in the location', () {
    late GoRouter router;

    GoRouter routerAt(String initial) => GoRouter(
      initialLocation: initial,
      routes: [
        for (final path in [
          '/encounters/:encounterId',
          '/encounters/:encounterId/:tab',
        ])
          GoRoute(
            path: path,
            builder: (context, state) => Scaffold(
              body: Column(
                children: [
                  EncounterPanelMenu(
                    encounterId: 'e1',
                    current: ChartTab.fromSlug(state.pathParameters['tab']),
                    builder: (context, toggle) => TextButton(
                      key: const Key('menu'),
                      onPressed: toggle,
                      child: const Text('Chart'),
                    ),
                  ),
                  TextButton(
                    key: const Key('close'),
                    onPressed: () => openEncounterPanel(context, 'e1', null),
                    child: const Text('Close'),
                  ),
                ],
              ),
            ),
          ),
      ],
    );

    Future<void> pump(WidgetTester tester, String initial) async {
      router = routerAt(initial);
      addTearDown(router.dispose);
      await tester.pumpWidget(
        MaterialApp.router(theme: AppTheme.lightTheme, routerConfig: router),
      );
      await tester.pumpAndSettle();
    }

    String location() =>
        router.routerDelegate.currentConfiguration.uri.toString();

    testWidgets('the menu offers every tab but the Overview', (tester) async {
      await pump(tester, '/encounters/e1');
      await tester.tap(find.byKey(const Key('menu')));
      await tester.pumpAndSettle();
      for (final t in encounterPanelTabs) {
        expect(find.text(t.label), findsOneWidget, reason: t.slug);
      }
      expect(find.text('Overview'), findsNothing);
    });

    testWidgets('picking a tab opens it, keeping where the visit came from', (
      tester,
    ) async {
      await pump(tester, '/encounters/e1?parentEncounterId=e0');
      await tester.tap(find.byKey(const Key('menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Medications'));
      await tester.pumpAndSettle();
      expect(location(), '/encounters/e1/medications?parentEncounterId=e0');
    });

    testWidgets('closing returns to the board alone', (tester) async {
      await pump(tester, '/encounters/e1/orders?parentEncounterId=e0');
      await tester.tap(find.byKey(const Key('close')));
      await tester.pumpAndSettle();
      expect(location(), '/encounters/e1?parentEncounterId=e0');
    });
  });

  group('a tab has one name wherever it is offered', () {
    test('the chart\'s own tabs', () {
      expect(const ChartTab(EncounterTab.orders).label, 'Orders & Plan');
      expect(
        const ChartTab(EncounterTab.disposition).label,
        'Disposition / Referral',
      );
    });

    test('a module\'s page is called what the module is', () {
      final tab = ChartTab.forModule(ClinicalModule.maternity);
      expect(tab.label, ClinicalModule.maternity.definition.displayName);
      expect(tab.icon, ClinicalModule.maternity.definition.icon);
    });
  });

  test('a link to a tab can ask for the full chart and keeps asking', () {
    expect(
      AppLinks.encounterChartTab(
        'e1',
        const ChartTab(EncounterTab.notes),
        view: 'full',
      ),
      '/encounters/e1/notes?view=full',
    );
    expect(AppLinks.encounter('e1', view: 'full'), '/encounters/e1?view=full');
  });
}
