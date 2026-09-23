// The gallery. Three claims are load-bearing:
//
//  - a widget the user has no permission for is absent, not greyed — offering
//    something the server will refuse teaches a clinician to distrust the screen;
//  - nothing is offered at all while the permission matrix is still loading,
//    because can() denies then and a half-loaded gallery is a misleading one;
//  - no widget body is built inside the dialog. A dialog sits under the root
//    navigator, above the shell, so a body there has no PatientScope ancestor.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/surface_layout.dart';
import 'package:icrc_fieldhospital/ui/features/workspace/widget_surface/controllers/surface_layout_controller.dart';
import 'package:icrc_fieldhospital/ui/features/workspace/widget_surface/controllers/surface_layout_store.dart';
import 'package:icrc_fieldhospital/ui/features/workspace/widget_surface/models/surface_widget.dart';
import 'package:icrc_fieldhospital/ui/features/workspace/widget_surface/widgets/surface_gallery_dialog.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// Stands in for a real widget body, so a test can prove none is built.
class GalleryFakeBody extends StatelessWidget {
  const GalleryFakeBody({super.key});
  @override
  Widget build(BuildContext context) => const SizedBox(height: 30);
}

class _Args {
  final bool dischargeHappened;
  const _Args({this.dischargeHappened = false});
}

class _Registry extends SurfaceRegistry<_Args> {
  @override
  String get surfaceKey => 'gallery_surface';

  @override
  String get displayName => 'Gallery surface';

  @override
  late final List<SurfaceWidget<_Args>> widgets = [
    _w('placed', 'Already placed'),
    _w('spare', 'Spare'),
    _w('nurse_pick', 'Nurse pick', suitsRoles: const {'nurse'}),
    _w('gated', 'Gated', permission: 'secret_permission'),
    _w('repeatable', 'Notes', repeatable: true),
    _w('discharge', 'Discharge',
        visibleWhen: (a) => a.dischargeHappened),
  ];

  @override
  SurfaceWidget<_Args>? byId(String id) =>
      widgets.where((w) => w.id == id).firstOrNull;

  @override
  Map<String, List<SurfacePlacement>> get roleDefaults => const {};

  @override
  List<SurfacePlacement> get universalDefault => const [
        SurfacePlacement(widgetId: 'placed', colSpan: 12, rowSpan: 1),
      ];
}

SurfaceWidget<_Args> _w(
  String id,
  String title, {
  String? permission,
  Set<String>? suitsRoles,
  bool repeatable = false,
  bool Function(_Args)? visibleWhen,
}) =>
    SurfaceWidget<_Args>(
      id: id,
      title: title,
      subtitle: 'What $title contains',
      icon: LucideIcons.square,
      permission: permission,
      suitsRoles: suitsRoles,
      repeatable: repeatable,
      visibleWhen: visibleWhen,
      build: (_, __) => const GalleryFakeBody(),
    );

class _Store implements SurfaceLayoutStore {
  final List<SurfaceLayout> writes = [];
  @override
  bool get hasPendingWrites => false;
  @override
  Future<void> flush() async {}
  @override
  void clearAll() {}
  @override
  Object? errorFor(String surfaceKey) => null;
  @override
  bool isPrimed(String surfaceKey) => true;
  @override
  Future<void> prime(String surfaceKey) async {}
  @override
  SurfaceLayout? read(String surfaceKey) => null;
  @override
  Future<void> reset(String surfaceKey) async {}
  @override
  void write(SurfaceLayout layout) => writes.add(layout);
}

void main() {
  late _Store store;
  late _Registry registry;
  late SurfaceLayoutController controller;
  final real = SurfaceLayoutStore.instance;

  setUp(() {
    Get.reset();
    store = _Store();
    SurfaceLayoutStore.instance = store;
    registry = _Registry();
    controller =
        Get.put(SurfaceLayoutController(registry), tag: registry.surfaceKey);
    controller.enterEdit();
  });

  tearDown(() {
    SurfaceLayoutStore.instance = real;
    Get.reset();
  });

  Future<void> openGallery(
    WidgetTester tester, {
    String? role = 'nurse',
    _Args args = const _Args(),
  }) async {
    await tester.binding.setSurfaceSize(const Size(900, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showSurfaceGallery<_Args>(
              context: context,
              registry: registry,
              controller: controller,
              args: args,
              currentRoleId: role,
            ),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  List<String> ids() =>
      controller.layout.value.placements.map((p) => p.widgetId).toList();

  testWidgets('a widget the user has no permission for is absent entirely',
      (tester) async {
    // No AuthController is registered, so can() cannot be satisfied — the same
    // position the app is in before the permission matrix loads.
    await openGallery(tester);

    expect(find.byKey(const ValueKey('surface_gallery_gated')), findsNothing,
        reason: 'omitted, not greyed: a control the server will refuse is worse '
            'than no control');
    expect(find.byKey(const ValueKey('surface_gallery_spare')), findsOneWidget);
  });

  testWidgets('no body is built inside the dialog', (tester) async {
    // The §5.4 guard, for the gallery rather than the drag chip: a dialog is
    // under the root navigator, above the shell, with no PatientScope.
    await openGallery(tester);

    expect(find.byType(GalleryFakeBody), findsNothing);
  });

  testWidgets('a widget already on the surface says so and offers no Add',
      (tester) async {
    await openGallery(tester);

    expect(find.text('Already on this view'), findsOneWidget);
    expect(find.byKey(const ValueKey('surface_gallery_add_placed')), findsNothing);
  });

  testWidgets('a repeatable widget can always be added again', (tester) async {
    controller.add('repeatable');
    await openGallery(tester);

    expect(find.byKey(const ValueKey('surface_gallery_add_repeatable')),
        findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('adding appends the widget and closes the dialog', (tester) async {
    await openGallery(tester);

    await tester.tap(find.byKey(const ValueKey('surface_gallery_add_spare')));
    await tester.pumpAndSettle();
    // Let the add-highlight timer expire; it outlives pumpAndSettle because it
    // is a plain Timer rather than an animation.
    await tester.pump(const Duration(seconds: 2));

    expect(ids(), ['placed', 'spare']);
    expect(find.byKey(const ValueKey('surface_gallery_search')), findsNothing,
        reason: 'the point of adding was to get back and see where it landed');
  });

  testWidgets('adding something back clears it from the removed list',
      (tester) async {
    controller.add('spare');
    final at = ids().indexOf('spare');
    controller.remove(at);
    expect(controller.layout.value.removedIds, contains('spare'));

    await openGallery(tester);
    await tester.tap(find.byKey(const ValueKey('surface_gallery_add_spare')));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 2));

    expect(controller.layout.value.removedIds, isNot(contains('spare')),
        reason: 'otherwise reconciliation would keep taking it back off');
  });

  testWidgets('a widget with nothing in it yet is still addable',
      (tester) async {
    // Arranging for a discharge that has not happened is a reasonable thing to
    // do, so this is a note on the row rather than a refusal.
    await openGallery(tester);

    expect(find.text('Nothing to show yet — it will appear when there is'),
        findsOneWidget);
    expect(find.byKey(const ValueKey('surface_gallery_add_discharge')),
        findsOneWidget);
  });

  testWidgets('a widget suited to the user\'s role is marked and comes first',
      (tester) async {
    await openGallery(tester, role: 'nurse');

    expect(find.text('Recommended for you'), findsOneWidget);
    final pick = tester.getTopLeft(
        find.byKey(const ValueKey('surface_gallery_nurse_pick')));
    final spare =
        tester.getTopLeft(find.byKey(const ValueKey('surface_gallery_spare')));
    expect(pick.dy, lessThan(spare.dy));
  });

  testWidgets('another role sees the same widget without the recommendation',
      (tester) async {
    await openGallery(tester, role: 'surgeon');

    expect(find.text('Recommended for you'), findsNothing);
    expect(find.byKey(const ValueKey('surface_gallery_nurse_pick')),
        findsOneWidget,
        reason: 'suitsRoles orders the list; it does not gate it');
  });

  testWidgets('search narrows the list by title and by description',
      (tester) async {
    await openGallery(tester);

    await tester.enterText(
        find.byKey(const ValueKey('surface_gallery_search')), 'Notes');
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('surface_gallery_repeatable')),
        findsOneWidget);
    expect(find.byKey(const ValueKey('surface_gallery_spare')), findsNothing);
  });

  testWidgets('a search that matches nothing says so', (tester) async {
    await openGallery(tester);

    await tester.enterText(
        find.byKey(const ValueKey('surface_gallery_search')), 'zzzz');
    await tester.pumpAndSettle();

    expect(find.textContaining('No widget matches'), findsOneWidget);
  });

  testWidgets('a freshly added widget is highlighted, then released',
      (tester) async {
    // A card appended to the bottom of a surface several screens tall is one the
    // clinician does not find. A highlight that never goes away is one that stops
    // meaning anything, so both halves are asserted.
    controller.add('spare');
    expect(controller.highlightedPlacementKey.value, 'spare');

    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    await tester.pump(const Duration(seconds: 2));

    expect(controller.highlightedPlacementKey.value, isNull);
  });
}
