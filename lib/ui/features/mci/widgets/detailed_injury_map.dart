import 'package:flutter/material.dart';

import '../../../../data/models/body_region.dart';
import '../../../../data/models/burn_tbsa.dart';
import '../../../../data/models/fluid_calculators.dart';
import '../../../../data/models/mci_intake.dart';
import 'body_map_painter.dart';
import 'injury_geometry.dart';
import 'injury_marks_painter.dart';
import 'mci_theme.dart';

/// What a tap does on the figure.
enum InjuryTool {
  /// Place an exact mark.
  mark,

  /// Shade a burn or raw area.
  shade,
}

/// The detailed injury map — tier 2, for once the patient is stable.
///
/// One figure at a time and as large as it will go, because this is about
/// precision rather than speed. A mark is stored at the exact spot it was
/// placed and named from the fine region underneath it, so there is no
/// minimum touch target to satisfy: you are pointing, not hitting a button.
class DetailedInjuryMap extends StatefulWidget {
  final List<AnatomicalInjury> initialInjuries;
  final ValueChanged<List<AnatomicalInjury>> onChanged;

  /// The patient's age band, which decides whether a Rule of Nines TBSA may
  /// be shown at all. Null means unknown, and the estimate is withheld.
  final MciAgeBand? ageBand;

  const DetailedInjuryMap({
    super.key,
    this.initialInjuries = const [],
    required this.onChanged,
    this.ageBand,
  });

  @override
  State<DetailedInjuryMap> createState() => _DetailedInjuryMapState();
}

class _DetailedInjuryMapState extends State<DetailedInjuryMap> {
  late List<AnatomicalInjury> _injuries;
  List<AnatomicalInjury>? _lastEmitted;

  bool _isPosterior = false;
  InjuryTool _tool = InjuryTool.mark;

  /// The mark or area awaiting a finding.
  Offset? _pendingPoint;
  List<Offset>? _pendingArea;
  String? _pendingRegionCode;

  /// The stroke being drawn, in figure coordinates.
  List<Offset> _stroke = const [];

  static const List<String> _findings = [
    'Gunshot (GSW)',
    'Penetrating Fragment',
    'Blast / Burn',
    'Open Fracture',
    'Laceration',
    'Degloving / Raw Area',
    'Contusion',
    'Amputation',
  ];

  @override
  void initState() {
    super.initState();
    _injuries = List.from(widget.initialInjuries);
  }

  @override
  void didUpdateWidget(covariant DetailedInjuryMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    final incoming = widget.initialInjuries;
    if (identical(incoming, oldWidget.initialInjuries) ||
        identical(incoming, _lastEmitted)) {
      return;
    }
    setState(() {
      _injuries = List.from(incoming);
      _clearPending();
    });
  }

  void _emit() {
    final snapshot = List<AnatomicalInjury>.unmodifiable(_injuries);
    _lastEmitted = snapshot;
    widget.onChanged(snapshot);
  }

  void _clearPending() {
    _pendingPoint = null;
    _pendingArea = null;
    _pendingRegionCode = null;
    _stroke = const [];
  }

  /// Zone-level injuries, which have no mark of their own and are shaded by
  /// the figure underneath.
  Map<String, List<AnatomicalInjury>> _zoneShading() {
    final map = <String, List<AnatomicalInjury>>{};
    for (final injury in _injuries) {
      if (injury.point != null || injury.area != null) continue;
      final zone = injury.zone;
      if (zone == null || zone.isPosterior != _isPosterior) continue;
      map.putIfAbsent(zone.code, () => []).add(injury);
    }
    return map;
  }

  void _onTapUp(Offset logical) {
    if (_tool != InjuryTool.mark) return;
    setState(() {
      _pendingPoint = logical;
      _pendingArea = null;
      _pendingRegionCode =
          InjuryGeometry.regionCodeAt(logical, _isPosterior);
    });
  }

  void _onPanStart(Offset logical) {
    if (_tool != InjuryTool.shade) return;
    setState(() {
      _clearPending();
      _stroke = [logical];
    });
  }

  void _onPanUpdate(Offset logical) {
    if (_tool != InjuryTool.shade || _stroke.isEmpty) return;
    setState(() => _stroke = [..._stroke, logical]);
  }

  void _onPanEnd() {
    if (_tool != InjuryTool.shade || _stroke.length < 3) {
      setState(() => _stroke = const []);
      return;
    }
    final simplified = InjuryGeometry.simplify(_stroke);
    setState(() {
      _pendingArea = simplified;
      _pendingPoint = null;
      _stroke = const [];
      // Name the area by wherever its middle falls; the coverage map records
      // everything it actually touches.
      var cx = 0.0, cy = 0.0;
      for (final p in simplified) {
        cx += p.dx;
        cy += p.dy;
      }
      _pendingRegionCode = InjuryGeometry.regionCodeAt(
        Offset(cx / simplified.length, cy / simplified.length),
        _isPosterior,
      );
    });
  }

  void _record(String finding) {
    final code = _pendingRegionCode;
    final region = BodyRegions.byCode(code);
    if (region == null) return;

    final point = _pendingPoint;
    final areaPoints = _pendingArea;

    final injury = AnatomicalInjury.at(
      region,
      finding: finding,
      point: point == null
          ? null
          : () {
              final n = InjuryGeometry.normalise(point, _isPosterior);
              return InjuryPoint(n.dx, n.dy);
            }(),
      area: areaPoints == null
          ? null
          : InjuryArea(
              outline: [
                for (final p in areaPoints)
                  () {
                    final n = InjuryGeometry.normalise(p, _isPosterior);
                    return InjuryPoint(n.dx, n.dy);
                  }()
              ],
              coverage:
                  InjuryGeometry.coverage(areaPoints, _isPosterior),
            ),
    );

    setState(() {
      _injuries.add(injury);
      _clearPending();
    });
    _emit();
  }

  void _remove(int index) {
    setState(() => _injuries.removeAt(index));
    _emit();
  }

  // ---- figure --------------------------------------------------------------

  Widget _buildFigure(double width) {
    final logical = BodyMapPainter.sizeOf(_isPosterior);
    final scale = width / logical.width;
    final height = logical.height * scale;
    Offset toLogical(Offset local) => local / scale;

    return SizedBox(
      width: width,
      height: height,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapUp: (d) => _onTapUp(toLogical(d.localPosition)),
        onPanStart: (d) => _onPanStart(toLogical(d.localPosition)),
        onPanUpdate: (d) => _onPanUpdate(toLogical(d.localPosition)),
        onPanEnd: (_) => _onPanEnd(),
        child: CustomPaint(
          size: Size(width, height),
          painter: BodyMapPainter(
                    textScaler: MediaQuery.textScalerOf(context),
            isPosterior: _isPosterior,
            injuriesByZone: _zoneShading(),
          ),
          foregroundPainter: InjuryMarksPainter(
                    textScaler: MediaQuery.textScalerOf(context),
            isPosterior: _isPosterior,
            injuries: _injuries,
            draftStroke: _stroke,
            pendingPoint: _pendingPoint,
          ),
        ),
      ),
    );
  }

  // ---- chrome --------------------------------------------------------------

  Widget _buildToolbar() {
    Widget toolButton(InjuryTool tool, IconData icon, String label) {
      final selected = _tool == tool;
      return OutlinedButton.icon(
        key: ValueKey('tool-${tool.name}'),
        style: OutlinedButton.styleFrom(
          minimumSize:
              const Size(MciTheme.minTouchTarget, MciTheme.minTouchTarget),
          padding: const EdgeInsets.symmetric(horizontal: 16),
          backgroundColor: selected ? Colors.blue.shade50 : null,
          side: BorderSide(
            width: selected ? 2.5 : 1.5,
            color: selected ? Colors.blue.shade700 : Colors.blueGrey.shade300,
          ),
        ),
        icon: Icon(icon, size: 20),
        label: Text(label),
        onPressed: () => setState(() {
          _tool = tool;
          _clearPending();
        }),
      );
    }

    return Wrap(
      spacing: MciTheme.touchSpacing,
      runSpacing: MciTheme.touchSpacing,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        toolButton(InjuryTool.mark, Icons.add_location_alt_outlined, 'Mark'),
        toolButton(InjuryTool.shade, Icons.gesture, 'Shade area'),
        OutlinedButton.icon(
          key: const ValueKey('flip-view'),
          style: OutlinedButton.styleFrom(
            minimumSize:
                const Size(MciTheme.minTouchTarget, MciTheme.minTouchTarget),
            padding: const EdgeInsets.symmetric(horizontal: 16),
          ),
          icon: const Icon(Icons.flip, size: 20),
          label: Text(_isPosterior ? 'Show front' : 'Show back'),
          onPressed: () => setState(() {
            _isPosterior = !_isPosterior;
            _clearPending();
          }),
        ),
      ],
    );
  }

  Widget _buildFindingPicker() {
    final region = BodyRegions.byCode(_pendingRegionCode);
    if (region == null) return const SizedBox.shrink();
    final area = _pendingArea;
    final coverage =
        area == null ? const <String, double>{} : InjuryGeometry.coverage(area, _isPosterior);

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Colors.blue.shade50,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Colors.blue.shade300),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            area == null
                ? 'Mark on: ${region.qualifiedName}'
                : 'Area across ${coverage.length} '
                    'region${coverage.length == 1 ? "" : "s"}, '
                    'centred on ${region.qualifiedName}',
            style: TextStyle(
              fontWeight: FontWeight.w800,
              color: Colors.blue.shade900,
              fontSize: 13,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: MciTheme.touchSpacing,
            runSpacing: MciTheme.touchSpacing,
            children: [
              for (final finding in _findings)
                ElevatedButton(
                  style: MciTheme.largeButtonStyle(
                    backgroundColor: Colors.blue.shade800,
                    foregroundColor: Colors.white,
                  ),
                  onPressed: () => _record(finding),
                  child: Text(finding),
                ),
              TextButton(
                key: const ValueKey('cancel-pending'),
                style: TextButton.styleFrom(
                  minimumSize: const Size(0, MciTheme.minTouchTarget),
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                ),
                onPressed: () => setState(_clearPending),
                child: const Text('Cancel'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// Live %TBSA from whatever has been shaded.
  ///
  /// Withheld rather than guessed when the age is unknown or paediatric:
  /// these weights are adult proportions, and on a child they under-estimate
  /// the head and over-estimate the legs, which under-resuscitates.
  Widget _buildTbsaReadout() {
    if (!BurnTbsa.hasShadedArea(_injuries)) return const SizedBox.shrink();
    final band = widget.ageBand;
    final usable = band != null && BurnTbsa.appliesTo(band);
    final percent = BurnTbsa.percentOf(_injuries);

    return Container(
      key: const ValueKey('tbsa-readout'),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: usable ? Colors.deepOrange.shade50 : Colors.amber.shade50,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: usable ? Colors.deepOrange.shade300 : Colors.amber.shade700,
        ),
      ),
      child: Row(
        children: [
          Icon(usable ? Icons.local_fire_department : Icons.warning_amber_rounded,
              size: 20,
              color: usable
                  ? Colors.deepOrange.shade800
                  : Colors.amber.shade900),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  usable
                      ? 'Burn TBSA ${percent.toStringAsFixed(1)}% '
                          '(Rule of Nines, adult)'
                      : band == null
                          ? 'TBSA not estimated: age unknown. The Rule of '
                              'Nines assumes adult proportions.'
                          : 'TBSA not estimated: ${band.displayName} needs a '
                              'Lund-Browder chart, not the Rule of Nines.',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 13,
                    color: usable
                        ? Colors.deepOrange.shade900
                        : Colors.amber.shade900,
                  ),
                ),
                // The Rule of Tens needs no weight, which is what makes it
                // the one worth showing here — nobody has been weighed yet.
                if (usable && percent >= 15) ...[
                  const SizedBox(height: 2),
                  Text(
                    'Start ~${FluidCalc.ruleOfTensMlPerHr(percent).round()}'
                    ' mL/h (Rule of Tens). Titrate to urine output; '
                    'Parkland once a weight is known.',
                    style: TextStyle(
                      fontSize: 12,
                      color: Colors.deepOrange.shade900,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildInjuryList() {
    var markNumber = 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < _injuries.length; i++)
          () {
            final injury = _injuries[i];
            final numbered =
                injury.point != null && injury.isPosterior == _isPosterior
                    ? '${++markNumber}. '
                    : '';
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Container(
                constraints: const BoxConstraints(
                    minHeight: MciTheme.minTouchTarget),
                padding: const EdgeInsets.only(left: 12),
                decoration: BoxDecoration(
                  color: injury.area != null
                      ? Colors.deepOrange.shade50
                      : Colors.red.shade50,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: injury.area != null
                        ? Colors.deepOrange.shade200
                        : Colors.red.shade200,
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      injury.area != null
                          ? Icons.gesture
                          : (injury.point != null
                              ? Icons.add_location_alt_outlined
                              : Icons.emergency),
                      size: 20,
                      color: injury.area != null
                          ? Colors.deepOrange.shade700
                          : Colors.red,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '$numbered${injury.label}',
                        style: const TextStyle(
                            fontWeight: FontWeight.bold, fontSize: 14),
                      ),
                    ),
                    SizedBox(
                      width: MciTheme.minTouchTarget,
                      height: MciTheme.minTouchTarget,
                      child: IconButton(
                        icon: const Icon(Icons.close, size: 22),
                        color: Colors.red.shade900,
                        tooltip: 'Remove ${injury.label}',
                        onPressed: () => _remove(i),
                      ),
                    ),
                  ],
                ),
              ),
            );
          }(),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildToolbar(),
        const SizedBox(height: 8),
        Text(
          _tool == InjuryTool.mark
              ? 'Tap the exact spot. Pinch to zoom for fine detail.'
              : 'Drag around the burn or raw area to shade it.',
          style: TextStyle(fontSize: 12, color: Colors.blueGrey.shade600),
        ),
        const SizedBox(height: 4),
        Text(
          _isPosterior
              ? 'BACK (Posterior) — as if standing behind the patient'
              : 'FRONT (Anterior) — as if facing the patient',
          style: TextStyle(
            fontWeight: FontWeight.w900,
            fontSize: 12,
            letterSpacing: 0.8,
            color: Colors.blueGrey.shade800,
          ),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: LayoutBuilder(builder: (context, constraints) {
            final logical = BodyMapPainter.sizeOf(_isPosterior);
            // Fit to height so the whole body is in view; the operator zooms
            // in for detail rather than scrolling past it.
            final byHeight = constraints.maxHeight * logical.width / logical.height;
            final width = byHeight.clamp(120.0, constraints.maxWidth);
            return Center(
              child: InteractiveViewer(
                maxScale: 6,
                // Panning would fight the shade tool's drag, so movement is
                // by pinch and the figure starts whole in view.
                panEnabled: false,
                child: _buildFigure(width),
              ),
            );
          }),
        ),
        if (_pendingRegionCode != null) ...[
          const SizedBox(height: 10),
          _buildFindingPicker(),
        ],
        if (BurnTbsa.hasShadedArea(_injuries)) ...[
          const SizedBox(height: 10),
          _buildTbsaReadout(),
        ],
        if (_injuries.isNotEmpty) ...[
          const SizedBox(height: 10),
          const Divider(height: 1),
          const SizedBox(height: 8),
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 200),
            child: SingleChildScrollView(child: _buildInjuryList()),
          ),
        ],
      ],
    );
  }
}
