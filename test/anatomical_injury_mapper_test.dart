import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/mci_intake.dart';
import 'package:icrc_fieldhospital/ui/features/mci/widgets/anatomical_injury_selector.dart';
import 'package:icrc_fieldhospital/ui/features/mci/widgets/body_map_painter.dart';
import 'package:icrc_fieldhospital/ui/features/mci/widgets/mci_theme.dart';

/// A point inside the arm region on the viewer's left of the figure.
const _viewerLeftArm = Offset(34, 160);

/// A point inside the arm region on the viewer's right of the figure.
const _viewerRightArm = Offset(166, 160);

BodyMapPainter _painter({
  bool isPosterior = false,
  Map<String, List<AnatomicalInjury>> injuries = const {},
  String? selected,
}) =>
    BodyMapPainter(
      isPosterior: isPosterior,
      injuriesByRegion: injuries,
      selectedRegion: selected,
    );

AnatomicalInjury _injury(String region) =>
    AnatomicalInjury(bodyRegion: region, finding: 'Gunshot (GSW)');

/// The CustomPaint holding the anterior figure.
final _anteriorFigure = find.byWidgetPredicate((w) =>
    w is CustomPaint &&
    w.painter is BodyMapPainter &&
    !(w.painter! as BodyMapPainter).isPosterior);

/// The selector is a tall widget; give it a surface where the finding
/// buttons below the figures are actually on screen and hit-testable.
void _useTallSurface(WidgetTester tester) {
  tester.view.physicalSize = const Size(1000, 2400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}

/// Taps the centre of the chest region on the anterior figure.
Future<void> _tapChest(WidgetTester tester) async {
  final paint = tester.widget<CustomPaint>(_anteriorFigure);
  final scale = paint.size.width / BodyMapPainter.logicalSize.width;
  const chestCentre = Offset(100, 125);
  await tester.tapAt(
    tester.getTopLeft(_anteriorFigure) + chestCentre * scale,
  );
  await tester.pump();
}

void main() {
  group('body map laterality', () {
    test('anterior view puts the patient\'s right on the viewer\'s left', () {
      expect(BodyMapPainter.regionAt(_viewerLeftArm, false), 'Right Arm');
      expect(BodyMapPainter.regionAt(_viewerRightArm, false), 'Left Arm');
    });

    test('posterior view mirrors the anterior view', () {
      // Standing behind the patient, their left limb is on the viewer's left.
      expect(BodyMapPainter.regionAt(_viewerLeftArm, true), 'Left Post. Arm');
      expect(BodyMapPainter.regionAt(_viewerRightArm, true), 'Right Post. Arm');
    });

    test('a limb keeps its side when the same point is tapped on both views',
        () {
      // The same screen position must NOT report the same anatomical side,
      // otherwise the back view is silently documenting the wrong limb.
      final front = BodyMapPainter.regionAt(_viewerLeftArm, false)!;
      final back = BodyMapPainter.regionAt(_viewerLeftArm, true)!;
      expect(front.startsWith('Right'), isTrue);
      expect(back.startsWith('Left'), isTrue);
    });

    test('midline regions stay centred on both views', () {
      const midline = Offset(100, 120);
      expect(BodyMapPainter.regionAt(midline, false), 'Chest');
      expect(BodyMapPainter.regionAt(midline, true), 'Upper Back');
    });
  });

  group('touch targets', () {
    test('the geometry meets the target within the size we will draw', () {
      // The selector caps the figure at 320dp wide. A region small enough to
      // push the required width past that cap can never be made hittable by
      // scaling, so the geometry itself has to change.
      const renderCap = 320.0;
      expect(
        BodyMapPainter.figureWidthForTouchTarget(MciTheme.minTouchTarget),
        lessThanOrEqualTo(renderCap),
        reason: 'some region is too small to reach ${MciTheme.minTouchTarget}dp '
            'at any figure width we are willing to render',
      );
    });

    test('regions tile without gaps, so no tap falls in a dead zone', () {
      // The old rounded-rect regions left ~10 logical units of nothing
      // between each arm and the torso, where a tap did nothing at all.
      for (final posterior in [false, true]) {
        final painter = _painter(isPosterior: posterior);
        final regions = painter.regions();
        final bounds = regions
            .map((r) => r.tile)
            .reduce((a, b) => a.expandToInclude(b));
        // Sample the figure's whole bounding box on a fine grid; every point
        // inside it must belong to some region.
        for (var x = bounds.left + 1; x < bounds.right; x += 4) {
          for (var y = bounds.top + 1; y < bounds.bottom; y += 4) {
            final hit = BodyMapPainter.regionAt(Offset(x, y), posterior);
            if (hit == null) {
              // Only the corners beside the head and below the arms are
              // legitimately empty — they are off the body.
              final insideSomeColumn = regions.any((r) =>
                  x >= r.tile.left &&
                  x <= r.tile.right &&
                  y >= r.tile.top &&
                  y <= r.tile.bottom);
              expect(insideSomeColumn, isFalse,
                  reason: 'dead zone at ($x, $y)');
            }
          }
        }
      }
    });

    testWidgets('every rendered region meets the target in both axes',
        (tester) async {
      _useTallSurface(tester);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: SizedBox(
              width: 720,
              child: AnatomicalInjurySelector(onChanged: (_) {}),
            ),
          ),
        ),
      ));

      // Measured from what was actually laid out, which the selector caps —
      // so a region too small to reach the target fails here rather than
      // silently inflating the figure.
      final paint = tester.widget<CustomPaint>(_anteriorFigure);
      final scale = paint.size.width / BodyMapPainter.logicalSize.width;

      for (final posterior in [false, true]) {
        for (final region in _painter(isPosterior: posterior).regions()) {
          expect(
            region.tile.width * scale,
            greaterThanOrEqualTo(MciTheme.minTouchTarget),
            reason: '${region.name} is too narrow to hit with gloves on',
          );
          expect(
            region.tile.height * scale,
            greaterThanOrEqualTo(MciTheme.minTouchTarget),
            reason: '${region.name} is too short to hit with gloves on',
          );
        }
      }
    });

    testWidgets('finding buttons meet the minimum target', (tester) async {
      _useTallSurface(tester);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: AnatomicalInjurySelector(onChanged: (_) {}),
          ),
        ),
      ));
      await _tapChest(tester);

      final button = find.widgetWithText(ElevatedButton, '+ Gunshot (GSW)');
      expect(tester.getSize(button).height,
          greaterThanOrEqualTo(MciTheme.minTouchTarget));
    });

    testWidgets('the remove control meets the minimum target', (tester) async {
      _useTallSurface(tester);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: AnatomicalInjurySelector(onChanged: (_) {}),
          ),
        ),
      ));
      await _tapChest(tester);
      await tester.tap(find.text('+ Gunshot (GSW)'));
      await tester.pumpAndSettle();

      final remove = find.widgetWithIcon(IconButton, Icons.close);
      expect(remove, findsOneWidget);
      final size = tester.getSize(remove);
      expect(size.width, greaterThanOrEqualTo(MciTheme.minTouchTarget));
      expect(size.height, greaterThanOrEqualTo(MciTheme.minTouchTarget));
    });
  });

  group('shouldRepaint', () {
    test('repaints when an injury moves between regions in one frame', () {
      final before = _painter(injuries: {
        'Chest': [_injury('Chest')],
      });
      final after = _painter(injuries: {
        'Abdomen': [_injury('Abdomen')],
      });
      // Both maps have length 1, so a length comparison would miss this.
      expect(after.shouldRepaint(before), isTrue);
    });

    test('repaints when a region gains a second injury', () {
      final before = _painter(injuries: {
        'Chest': [_injury('Chest')],
      });
      final after = _painter(injuries: {
        'Chest': [_injury('Chest'), _injury('Chest')],
      });
      expect(after.shouldRepaint(before), isTrue);
    });

    test('repaints when the selection changes', () {
      expect(
        _painter(selected: 'Chest').shouldRepaint(_painter()),
        isTrue,
      );
    });

    test('does not repaint when nothing changed', () {
      final injuries = {
        'Chest': [_injury('Chest')],
      };
      final before = _painter(injuries: injuries, selected: 'Chest');
      final after = _painter(
        injuries: {
          'Chest': [_injury('Chest')],
        },
        selected: 'Chest',
      );
      expect(after.shouldRepaint(before), isFalse);
    });
  });

  group('AnatomicalInjurySelector', () {
    testWidgets('clears its injuries when the parent resets the list',
        (tester) async {
      // Mirrors the intake panel: the parent holds the list, feeds it back in
      // as initialInjuries, and empties it after registering a casualty.
      _useTallSurface(tester);
      List<AnatomicalInjury> parentInjuries = const [];
      late StateSetter setOuterState;

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: StatefulBuilder(builder: (context, setState) {
              setOuterState = setState;
              return AnatomicalInjurySelector(
                initialInjuries: parentInjuries,
                onChanged: (list) => setState(() => parentInjuries = list),
              );
            }),
          ),
        ),
      ));

      // Record an injury on the casualty's chest.
      await _tapChest(tester);
      expect(find.textContaining('Select Finding for: Chest'), findsOneWidget);
      await tester.tap(find.text('+ Gunshot (GSW)'));
      await tester.pump();

      expect(parentInjuries, hasLength(1));
      expect(find.text('Chest: Gunshot (GSW)'), findsOneWidget);

      // The parent registers the casualty and clears the form.
      setOuterState(() => parentInjuries = const []);
      await tester.pump();

      expect(find.text('Chest: Gunshot (GSW)'), findsNothing);
      expect(find.text('Recorded Injuries:'), findsNothing);
    });

    testWidgets('echoing our own list back does not wipe local state',
        (tester) async {
      _useTallSurface(tester);
      List<AnatomicalInjury> parentInjuries = const [];

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: StatefulBuilder(builder: (context, setState) {
              return AnatomicalInjurySelector(
                initialInjuries: parentInjuries,
                onChanged: (list) => setState(() => parentInjuries = list),
              );
            }),
          ),
        ),
      ));

      await _tapChest(tester);
      await tester.tap(find.text('+ Gunshot (GSW)'));
      await tester.pumpAndSettle();

      expect(find.text('Chest: Gunshot (GSW)'), findsOneWidget);
    });

    testWidgets('fits inside the resuscitation dialog without overflowing',
        (tester) async {
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: AlertDialog(
            title: const Text('Anatomical Injury Map'),
            content: SizedBox(
              width: 550,
              child: SingleChildScrollView(
                child: AnatomicalInjurySelector(
                  initialInjuries: [_injury('Chest')],
                  onChanged: (_) {},
                ),
              ),
            ),
            actions: const [Text('Save')],
          ),
        ),
      ));
      await tester.pumpAndSettle();

      // A RenderFlex overflow is reported as a pumped exception.
      expect(tester.takeException(), isNull);
      expect(find.byType(AnatomicalInjurySelector), findsOneWidget);
    });
  });
}
