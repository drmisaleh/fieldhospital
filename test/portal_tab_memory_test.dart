import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:go_router/go_router.dart';
import 'package:icrc_fieldhospital/ui/features/workspace/controllers/tabs_controller.dart';
import 'package:icrc_fieldhospital/ui/features/workspace/widgets/remembers_portal_view.dart';

/// A portal tab keeps its search box and its place in the list while the
/// clinician is elsewhere, without either going into the URL. Switching tabs
/// rebuilds the portal's screen from scratch, so this memory is the only
/// thing that brings them back.
void main() {
  TabsController controller() => TabsController(
    navigate: (_) {},
    notify: (_, _) {},
    focusSession: (_) {},
    releaseSession: (_) {},
    hasUnsavedWork: (_) => false,
    rememberTabs: false,
  );

  group('the memory lives as long as the portal tab', () {
    test('one memory per portal tab, a line entry apart from its portal', () {
      final tabs = controller();
      expect(tabs.portalMemory('/lab-portal'),
          same(tabs.portalMemory('/lab-portal')));
      expect(tabs.portalMemory('/opd-portal?line=mat'),
          isNot(same(tabs.portalMemory('/opd-portal'))));
    });

    test('closing the tab forgets it', () {
      final tabs = controller();
      tabs.syncLocation('/lab-portal');
      tabs.portalMemory('/lab-portal').search = 'amal';

      tabs.close(tabs.portalTabs.single.id);

      expect(tabs.portalMemory('/lab-portal').search, isEmpty);
    });

    test('an evicted portal forgets it', () {
      final tabs = controller();
      tabs.syncLocation('/opd-portal');
      tabs.portalMemory('/opd-portal').search = 'amal';
      for (final portal in const [
        '/er-portal',
        '/ot-portal',
        '/inpatient-portal',
        '/lab-portal',
        '/radiology-portal',
      ]) {
        tabs.syncLocation(portal);
      }

      expect(tabs.portalTabs.map((t) => t.recordId),
          isNot(contains('/opd-portal')));
      expect(tabs.portalMemory('/opd-portal').search, isEmpty);
    });

    test("a sign-out forgets every portal's, tab or not", () {
      final tabs = controller();
      tabs.syncLocation('/lab-portal');
      tabs.portalMemory('/lab-portal').search = 'amal';
      // Shown without a tab, as when the portal cap is full of pinned tabs.
      tabs.portalMemory('/er-portal').search = 'salem';

      tabs.clearForSignOut();

      expect(tabs.portalMemory('/lab-portal').search, isEmpty);
      expect(tabs.portalMemory('/er-portal').search, isEmpty);
    });

    test('a chart closing leaves the portals alone', () {
      final tabs = controller();
      tabs.syncLocation('/lab-portal');
      tabs.syncLocation('/patients/p1');
      tabs.portalMemory('/lab-portal').search = 'amal';

      tabs.close(tabs.recordTabs.single.id);

      expect(tabs.portalMemory('/lab-portal').search, 'amal');
    });
  });

  group('a portal screen gets its search and place back', () {
    late TabsController tabs;

    setUp(() {
      tabs = Get.put(controller());
    });

    tearDown(Get.reset);

    Future<GoRouter> pump(WidgetTester tester, {required int rows}) async {
      final router = GoRouter(
        initialLocation: '/lab-portal',
        routes: [
          GoRoute(
            path: '/lab-portal',
            builder: (_, _) => _FakePortal(rows: rows),
          ),
          GoRoute(path: '/dashboard', builder: (_, _) => const Text('home')),
        ],
      );
      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await tester.pumpAndSettle();
      return router;
    }

    double offset(WidgetTester tester) => tester
        .state<ScrollableState>(find.byType(Scrollable).last)
        .position
        .pixels;

    testWidgets('across a switch away and back, and not in the URL', (
      tester,
    ) async {
      final router = await pump(tester, rows: 100);

      await tester.enterText(find.byType(TextField), 'amal');
      await tester.drag(find.byType(ListView), const Offset(0, -600));
      await tester.pumpAndSettle();
      final left = offset(tester);
      expect(left, greaterThan(0));

      router.go('/dashboard');
      await tester.pumpAndSettle();
      router.go('/lab-portal');
      await tester.pumpAndSettle();

      expect(find.widgetWithText(TextField, 'amal'), findsOneWidget);
      expect(offset(tester), left);
      expect(
        router.routerDelegate.currentConfiguration.uri.toString(),
        '/lab-portal',
        reason: 'the search is a name, and stays out of the address',
      );
    });

    testWidgets('waits for rows that arrive late rather than losing the place', (
      tester,
    ) async {
      tabs.portalMemory('/lab-portal').setOffset('list', 900);
      await pump(tester, rows: 3);

      // Too short to reach it: clamped, but the place is not overwritten.
      expect(offset(tester), 0);
      expect(tabs.portalMemory('/lab-portal').offset('list'), 900);

      tester.state<_FakePortalState>(find.byType(_FakePortal)).grow(100);
      await tester.pumpAndSettle();

      expect(offset(tester), 900);
    });

    testWidgets('outside a route the screen still works, remembering nothing', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(home: _FakePortal(rows: 5)),
      );
      await tester.enterText(find.byType(TextField), 'amal');
      expect(tabs.portalMemory('/lab-portal').search, isEmpty);
    });
  });
}

class _FakePortal extends StatefulWidget {
  final int rows;
  const _FakePortal({required this.rows});

  @override
  State<_FakePortal> createState() => _FakePortalState();
}

class _FakePortalState extends State<_FakePortal> with RemembersPortalView {
  final _search = TextEditingController();
  late int _rows = widget.rows;
  bool _restored = false;

  void grow(int rows) => setState(() => _rows = rows);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_restored) return;
    _restored = true;
    _search.text = portalMemory.search;
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Column(
      children: [
        TextField(
          controller: _search,
          onChanged: (value) => portalMemory.search = value,
        ),
        Expanded(
          child: ListView.builder(
            controller: rememberedScroll('list'),
            itemCount: _rows,
            itemExtent: 50,
            itemBuilder: (_, i) => Text('row $i'),
          ),
        ),
      ],
    ),
  );
}
