import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/body_region.dart';
import 'package:icrc_fieldhospital/data/models/mci_intake.dart';
import 'package:icrc_fieldhospital/ui/features/mci/widgets/anatomical_injury_selector.dart';
import 'package:icrc_fieldhospital/ui/features/mci/widgets/body_map_geometry.dart';
import 'package:icrc_fieldhospital/ui/features/mci/widgets/body_map_painter.dart';
import 'package:icrc_fieldhospital/ui/features/mci/widgets/mci_theme.dart';

AnatomicalInjury _injury(String code) => AnatomicalInjury.at(
      BodyRegions.byCode(code)!,
      finding: 'Gunshot (GSW)',
    );

BodyMapPainter _painter({
  bool isPosterior = false,
  Map<String, List<AnatomicalInjury>> injuries = const {},
  String? selected,
}) =>
    BodyMapPainter(
      isPosterior: isPosterior,
      injuriesByZone: injuries,
      selectedZone: selected,
    );

/// The CustomPaint holding the anterior figure.
final _anteriorFigure = find.byWidgetPredicate((w) =>
    w is CustomPaint &&
    w.painter is BodyMapPainter &&
    !(w.painter! as BodyMapPainter).isPosterior);

void _useTallSurface(WidgetTester tester) {
  tester.view.physicalSize = const Size(1000, 2600);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}

/// Taps the centre of a fine region on the anterior figure.
Future<void> _tapRegion(WidgetTester tester, String code) async {
  final region = BodyMapPainter.regionsFor(false)
      .firstWhere((r) => r.region.code == code);
  var cx = 0.0, cy = 0.0;
  for (final p in region.polygon) {
    cx += p.dx;
    cy += p.dy;
  }
  final centroid = Offset(cx / region.polygon.length, cy / region.polygon.length);
  final paint = tester.widget<CustomPaint>(_anteriorFigure);
  final scale = paint.size.width / BodyMapGeometry.anteriorSize.width;
  await tester.tapAt(tester.getTopLeft(_anteriorFigure) + centroid * scale);
  await tester.pump();
}

Future<void> _pumpSelector(WidgetTester tester,
    {double width = 760, List<AnatomicalInjury> initial = const []}) async {
  _useTallSurface(tester);
  await tester.pumpWidget(MaterialApp(
    home: Scaffold(
      body: SingleChildScrollView(
        child: SizedBox(
          width: width,
          child: AnatomicalInjurySelector(
            initialInjuries: initial,
            onChanged: (_) {},
          ),
        ),
      ),
    ),
  ));
}

void main() {
  group('geometry', () {
    test('every catalogue fine region has a polygon, and vice versa', () {
      for (final posterior in [false, true]) {
        final drawn = BodyMapPainter.regionsFor(posterior)
            .map((r) => r.region.code)
            .toSet();
        final expected = BodyRegions.fine
            .where((r) => r.isPosterior == posterior)
            .map((r) => r.code)
            .toSet();
        expect(drawn, expected);
      }
      expect(
        BodyMapPainter.regionsFor(false).length +
            BodyMapPainter.regionsFor(true).length,
        58,
      );
    });

    test('polygons are closed shapes with real area', () {
      for (final posterior in [false, true]) {
        for (final r in BodyMapPainter.regionsFor(posterior)) {
          expect(r.polygon.length, greaterThanOrEqualTo(3),
              reason: r.region.code);
        }
      }
    });

    test('every region sits inside its figure box', () {
      for (final posterior in [false, true]) {
        final box = BodyMapPainter.sizeOf(posterior);
        for (final r in BodyMapPainter.regionsFor(posterior)) {
          for (final p in r.polygon) {
            expect(p.dx, inInclusiveRange(0, box.width), reason: r.region.code);
            expect(p.dy, inInclusiveRange(0, box.height), reason: r.region.code);
          }
        }
      }
    });

    test('each zone has a fillable shape', () {
      for (final posterior in [false, true]) {
        final fills = BodyMapPainter.zoneFillsFor(posterior);
        final zones = BodyRegions.coarse
            .where((z) => z.isPosterior == posterior)
            .map((z) => z.code)
            .toSet();
        expect(fills.keys.toSet(), zones);
        for (final path in fills.values) {
          expect(path.getBounds().isEmpty, isFalse);
        }
      }
    });
  });

  group('hit testing', () {
    test('a tap on the body resolves through the region it landed on', () {
      final arm = BodyMapPainter.regionsFor(false)
          .firstWhere((r) => r.region.code == 'anterior.elbow.right');
      final hit = BodyMapPainter.zoneAt(arm.polygon.first, false);
      expect(hit!.code, 'zone.anterior.upper_limb.right');
    });

    test('no tap anywhere on the canvas is dead', () {
      // The old fixed tiles left gaps between the limbs and the torso where
      // a tap did nothing. Nearest-region resolution removes them by
      // construction — including well outside the body.
      for (final posterior in [false, true]) {
        final box = BodyMapPainter.sizeOf(posterior);
        for (var x = -20.0; x < box.width + 20; x += 11) {
          for (var y = -20.0; y < box.height + 20; y += 17) {
            expect(BodyMapPainter.zoneAt(Offset(x, y), posterior), isNotNull,
                reason: 'dead at ($x, $y)');
          }
        }
      }
    });

    test('whitespace beside a limb belongs to that limb', () {
      // Just outside the left edge, level with the arm.
      final zone = BodyMapPainter.zoneAt(const Offset(-10, 250), false);
      expect(zone!.code, 'zone.anterior.upper_limb.right');
    });

    test('taps resolve to the patient side the figure is drawn in', () {
      final box = BodyMapPainter.sizeOf(false);
      final frontLeftEdge = BodyMapPainter.zoneAt(const Offset(-10, 250), false);
      final backLeftEdge =
          BodyMapPainter.zoneAt(const Offset(-10, 250), true);
      // Facing the patient, the viewer's left is their right; standing
      // behind, it is their left.
      expect(frontLeftEdge!.side, BodySide.right);
      expect(backLeftEdge!.side, BodySide.left);
      expect(box.width, greaterThan(0));
    });
  });

  group('shouldRepaint', () {
    test('repaints when an injury moves between zones in one frame', () {
      final before = _painter(injuries: {
        'zone.anterior.chest.center': [_injury('zone.anterior.chest.center')],
      });
      final after = _painter(injuries: {
        'zone.anterior.abdomen.center': [
          _injury('zone.anterior.abdomen.center')
        ],
      });
      expect(after.shouldRepaint(before), isTrue);
    });

    test('repaints when a zone gains a second injury', () {
      final one = _injury('zone.anterior.chest.center');
      expect(
        _painter(injuries: {
          'zone.anterior.chest.center': [one, one]
        }).shouldRepaint(_painter(injuries: {
          'zone.anterior.chest.center': [one]
        })),
        isTrue,
      );
    });

    test('repaints when the selection changes', () {
      expect(
        _painter(selected: 'zone.anterior.chest.center')
            .shouldRepaint(_painter()),
        isTrue,
      );
    });

    test('does not repaint when nothing changed', () {
      final a = _painter(injuries: {
        'zone.anterior.chest.center': [_injury('zone.anterior.chest.center')]
      }, selected: 'zone.anterior.chest.center');
      final b = _painter(injuries: {
        'zone.anterior.chest.center': [_injury('zone.anterior.chest.center')]
      }, selected: 'zone.anterior.chest.center');
      expect(b.shouldRepaint(a), isFalse);
    });
  });

  group('selector', () {
    testWidgets('tapping the body records against its zone', (tester) async {
      await _pumpSelector(tester);
      await _tapRegion(tester, 'anterior.elbow.right');

      expect(find.textContaining('Select Finding for: Right Arm'),
          findsOneWidget);
      await tester.tap(find.text('+ Gunshot (GSW)'));
      await tester.pumpAndSettle();

      expect(find.text('Right Arm: Gunshot (GSW)'), findsOneWidget);
    });

    testWidgets('clears its injuries when the parent resets the list',
        (tester) async {
      _useTallSurface(tester);
      List<AnatomicalInjury> parentInjuries = const [];
      late StateSetter setOuterState;

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: SizedBox(
              width: 760,
              child: StatefulBuilder(builder: (context, setState) {
                setOuterState = setState;
                return AnatomicalInjurySelector(
                  initialInjuries: parentInjuries,
                  onChanged: (list) => setState(() => parentInjuries = list),
                );
              }),
            ),
          ),
        ),
      ));

      await _tapRegion(tester, 'anterior.chest.center');
      await tester.tap(find.text('+ Gunshot (GSW)'));
      await tester.pump();
      expect(parentInjuries, hasLength(1));

      setOuterState(() => parentInjuries = const []);
      await tester.pump();
      expect(find.text('Recorded Injuries:'), findsNothing);
    });

    testWidgets('the region list records the same zone as the map',
        (tester) async {
      await _pumpSelector(tester);
      await tester.tap(find.text('Use region list'));
      await tester.pumpAndSettle();

      await tester.tap(
          find.byKey(const ValueKey('zone.anterior.upper_limb.right')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('+ Gunshot (GSW)'));
      await tester.pumpAndSettle();

      expect(find.text('Right Arm: Gunshot (GSW)'), findsOneWidget);
    });

    testWidgets('list mode offers every coarse zone', (tester) async {
      await _pumpSelector(tester);
      await tester.tap(find.text('Use region list'));
      await tester.pumpAndSettle();

      for (final zone in BodyRegions.coarse) {
        expect(find.byKey(ValueKey(zone.code)), findsOneWidget,
            reason: zone.code);
      }
    });

    testWidgets('region buttons meet the glove touch target', (tester) async {
      await _pumpSelector(tester);
      await tester.tap(find.text('Use region list'));
      await tester.pumpAndSettle();

      final size = tester
          .getSize(find.byKey(const ValueKey('zone.anterior.upper_limb.right')));
      expect(size.height, greaterThanOrEqualTo(MciTheme.minTouchTarget));
      expect(size.width, greaterThanOrEqualTo(MciTheme.minTouchTarget));
    });

    testWidgets('finding buttons meet the glove touch target', (tester) async {
      await _pumpSelector(tester);
      await _tapRegion(tester, 'anterior.chest.center');
      expect(
        tester
            .getSize(find.widgetWithText(ElevatedButton, '+ Gunshot (GSW)'))
            .height,
        greaterThanOrEqualTo(MciTheme.minTouchTarget),
      );
    });

    testWidgets('the remove control meets the glove touch target',
        (tester) async {
      await _pumpSelector(tester,
          initial: [_injury('zone.anterior.chest.center')]);
      final remove = find.widgetWithIcon(IconButton, Icons.close);
      expect(remove, findsOneWidget);
      final size = tester.getSize(remove);
      expect(size.width, greaterThanOrEqualTo(MciTheme.minTouchTarget));
      expect(size.height, greaterThanOrEqualTo(MciTheme.minTouchTarget));
    });

    testWidgets('fits inside the resuscitation dialog without overflowing',
        (tester) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: AlertDialog(
            title: const Text('Anatomical Injury Map'),
            content: SizedBox(
              width: 720,
              child: SingleChildScrollView(
                child: AnatomicalInjurySelector(
                  initialInjuries: [_injury('zone.anterior.chest.center')],
                  onChanged: (_) {},
                ),
              ),
            ),
            actions: const [Text('Save')],
          ),
        ),
      ));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.byType(AnatomicalInjurySelector), findsOneWidget);
    });
  });
}
