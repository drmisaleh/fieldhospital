import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/body_region.dart';
import 'package:icrc_fieldhospital/data/models/mci_intake.dart';
import 'package:icrc_fieldhospital/ui/features/mci/widgets/body_map_painter.dart';
import 'package:icrc_fieldhospital/ui/features/mci/widgets/detailed_injury_map.dart';
import 'package:icrc_fieldhospital/ui/features/mci/widgets/injury_geometry.dart';
import 'package:icrc_fieldhospital/ui/features/mci/widgets/mci_theme.dart';

/// The centroid of a fine region, in figure coordinates.
Offset _centroidOf(String code, bool isPosterior) {
  final region = BodyMapPainter.regionsFor(isPosterior)
      .firstWhere((r) => r.region.code == code);
  var cx = 0.0, cy = 0.0;
  for (final p in region.polygon) {
    cx += p.dx;
    cy += p.dy;
  }
  return Offset(cx / region.polygon.length, cy / region.polygon.length);
}

/// A square of [size] figure units centred on a region.
List<Offset> _squareOver(String code, bool isPosterior, double size) {
  final c = _centroidOf(code, isPosterior);
  final h = size / 2;
  return [
    c.translate(-h, -h),
    c.translate(h, -h),
    c.translate(h, h),
    c.translate(-h, h),
  ];
}

Future<void> _pumpMap(WidgetTester tester,
    {List<AnatomicalInjury> initial = const [],
    MciAgeBand? ageBand,
    ValueChanged<List<AnatomicalInjury>>? onChanged}) async {
  tester.view.physicalSize = const Size(900, 1400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    home: Scaffold(
      body: SizedBox(
        width: 780,
        height: 1200,
        child: DetailedInjuryMap(
          initialInjuries: initial,
          ageBand: ageBand,
          onChanged: onChanged ?? (_) {},
        ),
      ),
    ),
  ));
  await tester.pumpAndSettle();
}

/// Taps the figure at a region's centroid.
Future<void> _tapAtRegion(WidgetTester tester, String code) async {
  final figure = find.byType(CustomPaint).evaluate().map((e) => e.widget).toList();
  final painted = figure.whereType<CustomPaint>().firstWhere(
      (p) => p.painter is BodyMapPainter);
  final scale =
      painted.size.width / BodyMapPainter.sizeOf(false).width;
  final finder = find.byWidgetPredicate(
      (w) => w is CustomPaint && w.painter is BodyMapPainter);
  await tester.tapAt(
      tester.getTopLeft(finder) + _centroidOf(code, false) * scale);
  await tester.pumpAndSettle();
}

void main() {
  group('simplify', () {
    test('drops points that carry no shape', () {
      // A straight run sampled by the framerate collapses to its ends.
      final line = [for (var i = 0; i <= 40; i++) Offset(i.toDouble(), 0)];
      expect(InjuryGeometry.simplify(line), hasLength(2));
    });

    test('keeps the corners of a real outline', () {
      final square = [
        const Offset(0, 0),
        const Offset(50, 0),
        const Offset(50, 50),
        const Offset(0, 50),
        const Offset(0, 0),
      ];
      final dense = <Offset>[];
      for (var i = 0; i < square.length - 1; i++) {
        for (var t = 0; t < 10; t++) {
          dense.add(Offset.lerp(square[i], square[i + 1], t / 10)!);
        }
      }
      dense.add(square.last);
      final simplified = InjuryGeometry.simplify(dense);
      expect(simplified.length, lessThan(dense.length ~/ 3));
      expect(simplified.length, greaterThanOrEqualTo(4));
    });

    test('leaves a stroke too short to simplify alone', () {
      final two = [const Offset(0, 0), const Offset(5, 5)];
      expect(InjuryGeometry.simplify(two), two);
    });
  });

  group('coverage', () {
    test('a small mark covers a fraction of its region, not the whole', () {
      final area = _squareOver('anterior.chest.center', false, 12);
      final coverage = InjuryGeometry.coverage(area, false);
      final chest = coverage['anterior.chest.center'];
      expect(chest, isNotNull);
      expect(chest, greaterThan(0));
      expect(chest, lessThan(0.5));
    });

    test('an area spanning two regions contributes to both', () {
      // A band wide enough to cross from the chest into the abdomen.
      final chest = _centroidOf('anterior.chest.center', false);
      final abdomen = _centroidOf('anterior.abdomen.center', false);
      final mid = Offset.lerp(chest, abdomen, 0.5)!;
      final area = [
        mid.translate(-30, -40),
        mid.translate(30, -40),
        mid.translate(30, 40),
        mid.translate(-30, 40),
      ];
      final coverage = InjuryGeometry.coverage(area, false);
      expect(coverage.keys,
          containsAll(['anterior.chest.center', 'anterior.abdomen.center']));
      for (final v in coverage.values) {
        expect(v, inExclusiveRange(0, 1.0001));
      }
    });

    test('every fraction is between zero and one', () {
      final area = _squareOver('anterior.thigh.right', false, 60);
      for (final entry in InjuryGeometry.coverage(area, false).entries) {
        expect(entry.value, greaterThan(0), reason: entry.key);
        expect(entry.value, lessThanOrEqualTo(1.0), reason: entry.key);
      }
    });

    test('an area covering a whole region reports close to all of it', () {
      final region = BodyMapPainter.regionsFor(false)
          .firstWhere((r) => r.region.code == 'anterior.hand.left');
      // A box comfortably larger than the hand.
      final b = region.polygon;
      var minX = b.first.dx, minY = b.first.dy, maxX = b.first.dx, maxY = b.first.dy;
      for (final p in b) {
        minX = p.dx < minX ? p.dx : minX;
        minY = p.dy < minY ? p.dy : minY;
        maxX = p.dx > maxX ? p.dx : maxX;
        maxY = p.dy > maxY ? p.dy : maxY;
      }
      final area = [
        Offset(minX - 5, minY - 5),
        Offset(maxX + 5, minY - 5),
        Offset(maxX + 5, maxY + 5),
        Offset(minX - 5, maxY + 5),
      ];
      expect(InjuryGeometry.coverage(area, false)['anterior.hand.left'],
          closeTo(1.0, 0.001));
    });

    test('a degenerate stroke covers nothing', () {
      expect(InjuryGeometry.coverage(const [], false), isEmpty);
      expect(
          InjuryGeometry.coverage(
              [const Offset(1, 1), const Offset(2, 2)], false),
          isEmpty);
    });
  });

  group('normalised coordinates', () {
    test('round trip through normalise and back', () {
      const p = Offset(42.5, 310.25);
      for (final posterior in [false, true]) {
        final n = InjuryGeometry.normalise(p, posterior);
        expect(n.dx, inInclusiveRange(0, 1));
        expect(n.dy, inInclusiveRange(0, 1));
        final back = InjuryGeometry.denormalise(n, posterior);
        expect(back.dx, closeTo(p.dx, 0.0001));
        expect(back.dy, closeTo(p.dy, 0.0001));
      }
    });

    test('the two figures have their own boxes', () {
      // A mark is stored against the view it was placed on, so the boxes may
      // differ without a stored point drifting.
      final front = BodyMapPainter.sizeOf(false);
      final back = BodyMapPainter.sizeOf(true);
      expect(front.width, greaterThan(0));
      expect(back.width, greaterThan(0));
    });
  });

  group('DetailedInjuryMap', () {
    testWidgets('a mark records the fine region under it, with its point',
        (tester) async {
      List<AnatomicalInjury> recorded = const [];
      await _pumpMap(tester, onChanged: (l) => recorded = l);

      await _tapAtRegion(tester, 'anterior.elbow.right');
      expect(find.textContaining('Mark on: Right Elbow'), findsOneWidget);

      await tester.tap(find.widgetWithText(ElevatedButton, 'Gunshot (GSW)'));
      await tester.pumpAndSettle();

      expect(recorded, hasLength(1));
      final injury = recorded.single;
      expect(injury.regionCode, 'anterior.elbow.right');
      expect(injury.point, isNotNull);
      expect(injury.point!.x, inInclusiveRange(0, 1));
      expect(injury.point!.y, inInclusiveRange(0, 1));
      // Precision is the point of tier 2: it records the fine region, while
      // rapid intake would only have said 'Right Arm'.
      expect(injury.zone!.code, 'zone.anterior.upper_limb.right');
    });

    testWidgets('cancel discards a pending mark', (tester) async {
      List<AnatomicalInjury> recorded = const [];
      await _pumpMap(tester, onChanged: (l) => recorded = l);

      await _tapAtRegion(tester, 'anterior.chest.center');
      expect(find.textContaining('Mark on:'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('cancel-pending')));
      await tester.pumpAndSettle();

      expect(find.textContaining('Mark on:'), findsNothing);
      expect(recorded, isEmpty);
    });

    testWidgets('flipping the view swaps the figure', (tester) async {
      await _pumpMap(tester);
      expect(find.textContaining('FRONT (Anterior)'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('flip-view')));
      await tester.pumpAndSettle();

      expect(find.textContaining('BACK (Posterior)'), findsOneWidget);
      final painter = tester
          .widgetList<CustomPaint>(find.byWidgetPredicate(
              (w) => w is CustomPaint && w.painter is BodyMapPainter))
          .first
          .painter as BodyMapPainter;
      expect(painter.isPosterior, isTrue);
    });

    testWidgets('switching tools clears anything pending', (tester) async {
      await _pumpMap(tester);
      await _tapAtRegion(tester, 'anterior.chest.center');
      expect(find.textContaining('Mark on:'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('tool-shade')));
      await tester.pumpAndSettle();

      expect(find.textContaining('Mark on:'), findsNothing);
    });

    testWidgets('a tap does not place a mark while shading', (tester) async {
      await _pumpMap(tester);
      await tester.tap(find.byKey(const ValueKey('tool-shade')));
      await tester.pumpAndSettle();

      await _tapAtRegion(tester, 'anterior.chest.center');
      expect(find.textContaining('Mark on:'), findsNothing);
    });

    testWidgets('shading records an area with its coverage', (tester) async {
      List<AnatomicalInjury> recorded = const [];
      await _pumpMap(tester, onChanged: (l) => recorded = l);

      await tester.tap(find.byKey(const ValueKey('tool-shade')));
      await tester.pumpAndSettle();

      final finder = find.byWidgetPredicate(
          (w) => w is CustomPaint && w.painter is BodyMapPainter);
      final painted = tester.widget<CustomPaint>(finder);
      final scale = painted.size.width / BodyMapPainter.sizeOf(false).width;
      final origin = tester.getTopLeft(finder);
      final centre = _centroidOf('anterior.chest.center', false);

      // Drag a loop around the middle of the chest.
      final gesture =
          await tester.startGesture(origin + centre.translate(-25, -25) * scale);
      for (final p in [
        centre.translate(25, -25),
        centre.translate(25, 25),
        centre.translate(-25, 25),
        centre.translate(-25, -25),
      ]) {
        await gesture.moveTo(origin + p * scale);
        await tester.pump();
      }
      await gesture.up();
      await tester.pumpAndSettle();

      expect(find.textContaining('Area across'), findsOneWidget);
      await tester.tap(find.widgetWithText(ElevatedButton, 'Blast / Burn'));
      await tester.pumpAndSettle();

      expect(recorded, hasLength(1));
      final area = recorded.single.area;
      expect(area, isNotNull);
      expect(area!.outline.length, greaterThanOrEqualTo(3));
      // Normalised, so the mark survives the figure being rescaled.
      for (final p in area.outline) {
        expect(p.x, inInclusiveRange(0, 1));
        expect(p.y, inInclusiveRange(0, 1));
      }
      expect(area.coverage, isNotEmpty);
      expect(area.coverage['anterior.chest.center'], greaterThan(0));
      for (final v in area.coverage.values) {
        expect(v, lessThanOrEqualTo(1.0));
      }
    });

    testWidgets('a stroke too small to be an area records nothing',
        (tester) async {
      List<AnatomicalInjury> recorded = const [];
      await _pumpMap(tester, onChanged: (l) => recorded = l);
      await tester.tap(find.byKey(const ValueKey('tool-shade')));
      await tester.pumpAndSettle();

      final finder = find.byWidgetPredicate(
          (w) => w is CustomPaint && w.painter is BodyMapPainter);
      final origin = tester.getTopLeft(finder);
      final gesture = await tester.startGesture(origin + const Offset(120, 200));
      await gesture.moveTo(origin + const Offset(122, 202));
      await gesture.up();
      await tester.pumpAndSettle();

      expect(find.textContaining('Area across'), findsNothing);
      expect(recorded, isEmpty);
    });

    testWidgets('an existing injury can be removed', (tester) async {
      List<AnatomicalInjury> recorded = const [];
      await _pumpMap(
        tester,
        initial: [
          AnatomicalInjury.at(
            BodyRegions.byCode('anterior.chest.center')!,
            finding: 'Gunshot (GSW)',
            point: const InjuryPoint(0.5, 0.3),
          ),
        ],
        onChanged: (l) => recorded = l,
      );

      final remove = find.widgetWithIcon(IconButton, Icons.close);
      expect(remove, findsOneWidget);
      expect(tester.getSize(remove).height,
          greaterThanOrEqualTo(MciTheme.minTouchTarget));

      await tester.tap(remove);
      await tester.pumpAndSettle();
      expect(recorded, isEmpty);
    });

    testWidgets('tool buttons meet the touch target', (tester) async {
      await _pumpMap(tester);
      for (final key in ['tool-mark', 'tool-shade', 'flip-view']) {
        final size = tester.getSize(find.byKey(ValueKey(key)));
        expect(size.height, greaterThanOrEqualTo(MciTheme.minTouchTarget),
            reason: key);
      }
    });
  });

  group('TBSA readout', () {
    AnatomicalInjury burn(double coverage) => AnatomicalInjury.at(
          BodyRegions.byCode('anterior.chest.center')!,
          finding: 'Blast / Burn',
          area: InjuryArea(
            outline: const [
              InjuryPoint(0.3, 0.2),
              InjuryPoint(0.6, 0.2),
              InjuryPoint(0.6, 0.35),
            ],
            coverage: {'anterior.chest.center': coverage},
          ),
        );

    testWidgets('shows a percentage for an adult', (tester) async {
      await _pumpMap(tester,
          initial: [burn(1.0)], ageBand: MciAgeBand.adult);
      expect(find.textContaining('Burn TBSA 9.0%'), findsOneWidget);
    });

    testWidgets('offers a starting rate that needs no weight', (tester) async {
      // A whole anterior chest and abdomen: 18%, over the 15% threshold.
      final wide = AnatomicalInjury.at(
        BodyRegions.byCode('anterior.chest.center')!,
        finding: 'Blast / Burn',
        area: const InjuryArea(
          outline: [
            InjuryPoint(0.3, 0.2),
            InjuryPoint(0.6, 0.2),
            InjuryPoint(0.6, 0.45),
          ],
          coverage: {
            'anterior.chest.center': 1.0,
            'anterior.abdomen.center': 1.0,
          },
        ),
      );
      await _pumpMap(tester, initial: [wide], ageBand: MciAgeBand.adult);
      expect(find.textContaining('Burn TBSA 18.0%'), findsOneWidget);
      expect(find.textContaining('Start ~180 mL/h'), findsOneWidget);
      expect(find.textContaining('Titrate to urine output'), findsOneWidget);
    });

    testWidgets('no starting rate below the resuscitation threshold',
        (tester) async {
      await _pumpMap(tester,
          initial: [burn(1.0)], ageBand: MciAgeBand.adult); // 9%
      expect(find.textContaining('Burn TBSA 9.0%'), findsOneWidget);
      expect(find.textContaining('Rule of Tens'), findsNothing);
    });

    testWidgets('withholds the estimate for a child', (tester) async {
      // Adult proportions under-resuscitate a child; this must not quietly
      // print a number.
      await _pumpMap(tester,
          initial: [burn(1.0)], ageBand: MciAgeBand.child);
      expect(find.textContaining('Burn TBSA'), findsNothing);
      expect(find.textContaining('Lund-Browder'), findsOneWidget);
    });

    testWidgets('withholds the estimate when the age is unknown',
        (tester) async {
      await _pumpMap(tester, initial: [burn(1.0)]);
      expect(find.textContaining('Burn TBSA'), findsNothing);
      expect(find.textContaining('age unknown'), findsOneWidget);
    });

    testWidgets('shows nothing at all until something is shaded',
        (tester) async {
      await _pumpMap(tester, ageBand: MciAgeBand.adult, initial: [
        AnatomicalInjury.at(
          BodyRegions.byCode('anterior.chest.center')!,
          finding: 'Gunshot (GSW)',
          point: const InjuryPoint(0.5, 0.3),
        ),
      ]);
      expect(find.byKey(const ValueKey('tbsa-readout')), findsNothing);
    });
  });

  group('persistence', () {
    test('a marked injury survives the wire format', () {
      final injury = AnatomicalInjury.at(
        BodyRegions.byCode('posterior.thigh.left')!,
        finding: 'Blast / Burn',
        point: const InjuryPoint(0.3125, 0.6875),
        area: const InjuryArea(
          outline: [
            InjuryPoint(0.30, 0.66),
            InjuryPoint(0.34, 0.66),
            InjuryPoint(0.34, 0.71),
          ],
          coverage: {'posterior.thigh.left': 0.42},
        ),
      );
      final back = AnatomicalInjury.fromMap(
          jsonDecode(jsonEncode(injury.toMap())) as Map<String, dynamic>);
      expect(back, injury);
      expect(back.isPosterior, isTrue);
      expect(back.area!.coverage['posterior.thigh.left'], 0.42);
    });
  });
}
