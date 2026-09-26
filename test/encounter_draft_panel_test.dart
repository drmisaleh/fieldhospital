import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/clinical_entry.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/data/services/device_settings.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/encounter_draft_workspace.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/encounter/notes/encounter_draft_panel.dart';

/// The floating composer: what shows in each state, that it can be dragged
/// and resized without leaving the body, and that moving it between the
/// docked pane and the panel keeps what was typed.

ClinicalEntry draft({String id = 'n1'}) => ClinicalEntry(
  id: id,
  encounterId: 'e1',
  patientId: 'p1',
  type: ClinicalEntryType.genericNote,
  authorId: 'u1',
  authorName: 'Dr A',
  authorRole: 'Resident',
  status: ClinicalNoteStatus.draft,
  createdAt: DateTime(2026, 9, 25, 9),
  genericNote: GenericNoteData(title: 'Note', content: ''),
);

void main() {
  late MockDatabaseService db;
  late EncounterDraftWorkspace ws;

  final panel = find.byKey(const Key('draft-panel'));
  final header = find.byKey(const Key('draft-panel-header'));
  final pill = find.byKey(const Key('draft-panel-pill'));
  final field = find.byType(TextField);

  setUp(() {
    Get.reset();
    db = MockDatabaseService();
    ws = EncounterDraftWorkspace(
      encounterId: 'e1',
      db: db,
      checkpointDelay: Duration.zero,
    )..onInit();
  });

  tearDown(() {
    ws.onClose();
    Get.reset();
  });

  /// The mock server answers after 100 ms and the double-tap recogniser
  /// waits 300 ms; neither may still be pending when the tree is torn down.
  Future<void> drain(WidgetTester tester) =>
      tester.pump(const Duration(milliseconds: 400));

  /// The chart body: something underneath, and the panel over it. The
  /// docked pane stands in for the Notes tab so re-parenting can be
  /// exercised.
  Future<void> pump(
    WidgetTester tester, {
    Size size = const Size(1200, 800),
    bool canDock = true,
    VoidCallback? onDock,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Stack(
            fit: StackFit.expand,
            children: [
              Obx(
                () => ws.hasDraft && ws.dock.value == DraftDock.docked
                    ? Padding(
                        key: const Key('docked-pane'),
                        padding: const EdgeInsets.all(24),
                        child: buildDraftComposer(ws),
                      )
                    : const ColoredBox(key: Key('chart'), color: Colors.white),
              ),
              EncounterDraftPanel(
                workspace: ws,
                canDock: canDock,
                onDock: onDock,
              ),
            ],
          ),
        ),
      ),
    );
  }

  group('1. what shows in each state', () {
    testWidgets('nothing without a draft, nothing while docked', (
      tester,
    ) async {
      await pump(tester);
      expect(panel, findsNothing);
      await ws.open(draft());
      await tester.pump();
      expect(panel, findsNothing);
      expect(find.byKey(const Key('docked-pane')), findsOneWidget);
      await drain(tester);
    });

    testWidgets('undocked shows the panel with the composer in it', (
      tester,
    ) async {
      await pump(tester);
      await ws.open(draft());
      ws.undock();
      await tester.pump();
      expect(panel, findsOneWidget);
      expect(find.descendant(of: panel, matching: field), findsOneWidget);
      expect(find.byKey(const Key('docked-pane')), findsNothing);
      expect(find.byKey(const Key('draft-panel-title')), findsOneWidget);
      await drain(tester);
    });

    testWidgets('minimized is a pill, restored is a panel', (tester) async {
      await pump(tester);
      await ws.open(draft());
      ws.undock();
      await tester.pump();
      await tester.tap(find.byKey(const Key('draft-panel-minimize')));
      await tester.pump();
      expect(pill, findsOneWidget);
      expect(panel, findsNothing);
      expect(field, findsNothing);

      await tester.tap(pill);
      await tester.pump();
      expect(panel, findsOneWidget);
      await drain(tester);
    });

    testWidgets('maximized fills the body; the button restores', (
      tester,
    ) async {
      await pump(tester);
      await ws.open(draft());
      ws.undock();
      await tester.pump();
      final before = tester.getRect(panel);

      await tester.tap(find.byKey(const Key('draft-panel-maximize')));
      await tester.pump();
      final body = tester.getRect(find.byType(Stack).first);
      expect(tester.getRect(panel), body);

      await tester.tap(find.byKey(const Key('draft-panel-maximize')));
      await tester.pump();
      expect(tester.getRect(panel), before);
      await drain(tester);
    });

    testWidgets('hidden shows nothing; show brings it back', (tester) async {
      await pump(tester);
      await ws.open(draft());
      ws.undock();
      await tester.pump();
      await tester.tap(find.byKey(const Key('draft-panel-hide')));
      await tester.pump();
      expect(panel, findsNothing);
      expect(pill, findsNothing);
      expect(ws.dock.value, DraftDock.hidden);

      ws.show();
      await tester.pump();
      expect(panel, findsOneWidget);
      await drain(tester);
    });

    testWidgets('dock returns it to the pane and tells the host', (
      tester,
    ) async {
      var docked = 0;
      await pump(tester, onDock: () => docked++);
      await ws.open(draft());
      ws.undock();
      await tester.pump();
      await tester.tap(find.byKey(const Key('draft-panel-dock')));
      await tester.pump();
      expect(ws.dock.value, DraftDock.docked);
      expect(docked, 1);
      expect(find.byKey(const Key('docked-pane')), findsOneWidget);
      await drain(tester);
    });

    testWidgets('no dock button where there is no Notes tab', (tester) async {
      await pump(tester, canDock: false);
      await ws.open(draft());
      ws.undock();
      await tester.pump();
      expect(find.byKey(const Key('draft-panel-dock')), findsNothing);
      await drain(tester);
    });

    testWidgets('a short body gets the whole panel and no size controls', (
      tester,
    ) async {
      await pump(tester, size: const Size(400, 480));
      await ws.open(draft());
      ws.undock();
      await tester.pump();
      final body = tester.getRect(find.byType(Stack).first);
      expect(tester.getRect(panel), body);
      expect(find.byKey(const Key('draft-panel-minimize')), findsNothing);
      expect(find.byKey(const Key('draft-panel-maximize')), findsNothing);
      await drain(tester);
    });
  });

  group('2. the composer moves with its typing', () {
    testWidgets('typed docked, still there floating, and back', (tester) async {
      await pump(tester);
      await ws.open(draft());
      await tester.pump();
      await tester.enterText(field, 'written in the tab');
      await tester.pump();

      ws.undock();
      await tester.pump();
      expect(find.descendant(of: panel, matching: field), findsOneWidget);
      expect(
        tester.widget<TextField>(field).controller!.text,
        contains('written in the tab'),
      );

      await tester.enterText(field, 'written in the tab, then floating');
      await tester.pump();
      ws.dockBack();
      await tester.pump();
      expect(find.byKey(const Key('docked-pane')), findsOneWidget);
      expect(
        tester.widget<TextField>(field).controller!.text,
        contains('then floating'),
      );
      // Let the checkpoints the moves fired reach the mock server.
      await tester.pump(const Duration(milliseconds: 200));
      await drain(tester);
    });
  });

  group('3. drag and resize stay inside the body', () {
    testWidgets('the header moves it', (tester) async {
      await pump(tester);
      await ws.open(draft());
      ws.undock();
      await tester.pump();
      final before = tester.getRect(panel);

      // The default column is nearly full height; only a few pixels of
      // downward travel fit before the body's bottom edge clamps it.
      await tester.drag(header, const Offset(-200, 5));
      await tester.pump();
      final after = tester.getRect(panel);
      expect(after.left, closeTo(before.left - 200, 0.5));
      expect(after.top, closeTo(before.top + 5, 0.5));
      expect(after.size, before.size);
      await drain(tester);
    });

    testWidgets('letting go of the header remembers the frame', (tester) async {
      final settings = Get.put(DeviceSettings());
      await pump(tester);
      await ws.open(draft());
      ws.undock();
      await tester.pump();
      await tester.drag(header, const Offset(-200, 5));
      await tester.pump();
      expect(settings.draftFrame.value, tester.getRect(panel));
      await drain(tester);
    });

    testWidgets('past the edge is clamped', (tester) async {
      await pump(tester);
      await ws.open(draft());
      ws.undock();
      await tester.pump();
      await tester.drag(header, const Offset(-5000, -5000));
      await tester.pump();
      final body = tester.getRect(find.byType(Stack).first);
      expect(tester.getRect(panel).topLeft, body.topLeft);
      await drain(tester);
    });

    testWidgets('a corner grows it; an edge shrinks it', (tester) async {
      await pump(tester);
      await ws.open(draft());
      ws.undock();
      await tester.pump();
      final before = tester.getRect(panel);

      await tester.drag(
        find.byKey(const Key('draft-panel-resize-left')),
        const Offset(-120, 0),
      );
      await tester.pump();
      expect(tester.getRect(panel).width, closeTo(before.width + 120, 0.5));
      expect(tester.getRect(panel).right, closeTo(before.right, 0.5));

      await tester.drag(
        find.byKey(const Key('draft-panel-resize-topLeft')),
        const Offset(5000, 5000),
      );
      await tester.pump();
      expect(
        tester.getRect(panel).width,
        EncounterDraftWorkspace.minPanelWidth,
      );
      expect(
        tester.getRect(panel).height,
        EncounterDraftWorkspace.minPanelHeight,
      );
      await drain(tester);
    });

    testWidgets('a narrow body resizes from the top only and cannot move', (
      tester,
    ) async {
      await pump(tester, size: const Size(400, 700));
      await ws.open(draft());
      ws.undock();
      await tester.pump();
      expect(find.byKey(const Key('draft-panel-resize-top')), findsOneWidget);
      expect(find.byKey(const Key('draft-panel-resize-left')), findsNothing);

      final before = tester.getRect(panel);
      await tester.drag(header, const Offset(100, -100));
      await tester.pump();
      expect(tester.getRect(panel), before);

      await tester.drag(
        find.byKey(const Key('draft-panel-resize-top')),
        const Offset(0, -100),
      );
      await tester.pump();
      expect(tester.getRect(panel).height, closeTo(before.height + 100, 0.5));
      expect(tester.getRect(panel).width, 400);
      await drain(tester);
    });

    testWidgets('maximize then restore returns to where it was dragged', (
      tester,
    ) async {
      await pump(tester);
      await ws.open(draft());
      ws.undock();
      await tester.pump();
      await tester.drag(header, const Offset(-250, 60));
      await tester.pump();
      final placed = tester.getRect(panel);

      await tester.tap(find.byKey(const Key('draft-panel-maximize')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('draft-panel-maximize')));
      await tester.pump();
      expect(tester.getRect(panel), placed);
      await drain(tester);
    });
  });

  group('5. the host: over the whole view, or a column beside it', () {
    final side = find.byKey(const Key('draft-side-panel'));
    final divider = find.byKey(const Key('draft-side-divider'));

    Future<void> pumpHost(
      WidgetTester tester, {
      Size size = const Size(1400, 800),
      bool canDock = true,
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: EncounterDraftHost(
            workspace: ws,
            canDock: canDock,
            // Stands in for the encounter view's Scaffold: an app bar and a
            // body, so "over the whole view" can be checked against the bar.
            child: Scaffold(
              appBar: AppBar(
                key: const Key('chart-app-bar'),
                title: const Text('Encounter'),
              ),
              body: const ColoredBox(key: Key('chart'), color: Colors.white),
            ),
          ),
        ),
      );
    }

    testWidgets('floating, the panel can cover the app bar', (tester) async {
      await pumpHost(tester);
      await ws.open(draft());
      ws.undock();
      await tester.pump();
      expect(
        tester.getRect(panel).top,
        lessThan(tester.getRect(find.byKey(const Key('chart-app-bar'))).bottom),
      );
      await tester.drag(header, const Offset(0, -5000));
      await tester.pump();
      expect(tester.getRect(panel).top, 0);
      await drain(tester);
    });

    testWidgets('pinned to the side, the chart gives up the width', (
      tester,
    ) async {
      await pumpHost(tester);
      await ws.open(draft());
      ws.undock();
      await tester.pump();
      await tester.tap(find.byKey(const Key('draft-panel-pin-side')));
      await tester.pump();

      expect(ws.dock.value, DraftDock.side);
      expect(panel, findsNothing);
      expect(side, findsOneWidget);
      final sideRect = tester.getRect(side);
      expect(sideRect.width, ws.sideWidth.value);
      expect(sideRect.right, 1400);
      final chartRect = tester.getRect(find.byType(Scaffold));
      expect(chartRect.right, lessThanOrEqualTo(sideRect.left));
      expect(find.descendant(of: side, matching: field), findsOneWidget);
      await drain(tester);
    });

    testWidgets('the divider resizes the column, within limits', (
      tester,
    ) async {
      await pumpHost(tester);
      await ws.open(draft());
      ws.pinSide();
      await tester.pump();
      final before = tester.getRect(side).width;

      await tester.drag(divider, const Offset(-100, 0));
      await tester.pump();
      expect(tester.getRect(side).width, closeTo(before + 100, 0.5));

      await tester.drag(divider, const Offset(5000, 0));
      await tester.pump();
      expect(tester.getRect(side).width, EncounterDraftWorkspace.minPanelWidth);

      await tester.drag(divider, const Offset(-5000, 0));
      await tester.pump();
      expect(
        tester.getRect(find.byType(Scaffold)).width,
        greaterThanOrEqualTo(EncounterDraftHost.minChartWidth),
      );
      await drain(tester);
    });

    testWidgets('float pops it out; hide and show return to the side', (
      tester,
    ) async {
      await pumpHost(tester);
      await ws.open(draft());
      ws.pinSide();
      await tester.pump();
      await tester.tap(find.byKey(const Key('draft-panel-float')));
      await tester.pump();
      expect(ws.dock.value, DraftDock.floating);
      expect(panel, findsOneWidget);
      expect(side, findsNothing);

      ws.pinSide();
      await tester.pump();
      await tester.tap(find.byKey(const Key('draft-panel-hide')));
      await tester.pump();
      expect(side, findsNothing);
      ws.show();
      await tester.pump();
      expect(ws.dock.value, DraftDock.side);
      expect(side, findsOneWidget);
      await drain(tester);
    });

    testWidgets('a focus request puts the cursor in the side column', (
      tester,
    ) async {
      await pumpHost(tester);
      await ws.open(draft());
      ws.pinSide();
      await tester.pump();
      expect(tester.widget<TextField>(field).focusNode?.hasFocus, isFalse);

      ws.focusComposer();
      await tester.pump();
      expect(tester.widget<TextField>(field).focusNode?.hasFocus, isTrue);
      await drain(tester);
    });

    testWidgets('typing survives the move to the side and back', (
      tester,
    ) async {
      await pumpHost(tester);
      await ws.open(draft());
      ws.undock();
      await tester.pump();
      await tester.enterText(field, 'floating words');
      await tester.pump();
      ws.pinSide();
      await tester.pump();
      expect(
        tester.widget<TextField>(field).controller!.text,
        contains('floating words'),
      );
      ws.undock();
      await tester.pump();
      expect(
        tester.widget<TextField>(field).controller!.text,
        contains('floating words'),
      );
      await drain(tester);
    });

    testWidgets('too narrow for a column, the side dock shows as a panel', (
      tester,
    ) async {
      await pumpHost(tester, size: const Size(700, 800));
      await ws.open(draft());
      ws.pinSide();
      await tester.pump();
      expect(side, findsNothing);
      expect(panel, findsOneWidget);
      expect(find.byKey(const Key('draft-panel-pin-side')), findsNothing);
      await drain(tester);
    });
  });

  group('4. focus', () {
    testWidgets('touching the panel focuses it', (tester) async {
      await pump(tester);
      await ws.open(draft());
      ws.undock();
      await tester.pump();
      expect(ws.focused.value, isFalse);

      await tester.tap(field);
      await tester.pump();
      expect(ws.focused.value, isTrue);
      await drain(tester);
    });
  });
}
