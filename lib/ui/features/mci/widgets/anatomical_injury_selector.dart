import 'dart:math' as math;

import 'package:flutter/material.dart';
import '../../../../data/models/mci_intake.dart';
import 'body_map_painter.dart';
import 'mci_theme.dart';

class AnatomicalInjurySelector extends StatefulWidget {
  final List<AnatomicalInjury> initialInjuries;
  final ValueChanged<List<AnatomicalInjury>> onChanged;

  const AnatomicalInjurySelector({
    super.key,
    this.initialInjuries = const [],
    required this.onChanged,
  });

  @override
  State<AnatomicalInjurySelector> createState() =>
      _AnatomicalInjurySelectorState();
}

class _AnatomicalInjurySelectorState extends State<AnatomicalInjurySelector> {
  late List<AnatomicalInjury> _injuries;
  String? _selectedRegion;
  bool _selectedIsPosterior = false;

  /// The exact list instance handed to [widget.onChanged] most recently.
  /// The parent stores it and passes it straight back as [initialInjuries],
  /// so identity is what distinguishes that echo from a genuine reset.
  List<AnatomicalInjury>? _lastEmitted;

  /// The figure width below which the limbs are too narrow for a gloved
  /// hand, per [MciTheme.minTouchTarget].
  static final double _minFigureWidth =
      BodyMapPainter.figureWidthForTouchTarget(MciTheme.minTouchTarget);

  /// Widest the figure is drawn; beyond this the pair of maps dominates the
  /// layout without adding precision.
  ///
  /// A hard cap on purpose. Deriving it from [_minFigureWidth] would let a
  /// region too small to hit quietly inflate the whole figure instead of
  /// failing; the geometry is held to this budget by test instead.
  static const double _maxFigureWidth = 320;

  static const List<String> _quickFindings = [
    'Tourniquet Applied',
    'Penetrating Fragment',
    'Gunshot (GSW)',
    'Blast / Burn',
    'Open Fracture',
    'Active Hemorrhage',
    'Amputation',
  ];

  @override
  void initState() {
    super.initState();
    _injuries = List.from(widget.initialInjuries);
  }

  @override
  void didUpdateWidget(covariant AnatomicalInjurySelector oldWidget) {
    super.didUpdateWidget(oldWidget);
    // The intake panel clears its injury list between casualties. Without
    // this the element is reused and the previous patient's injuries stay
    // on screen and in state.
    final incoming = widget.initialInjuries;
    if (identical(incoming, oldWidget.initialInjuries) ||
        identical(incoming, _lastEmitted)) {
      return;
    }
    setState(() {
      _injuries = List.from(incoming);
      _selectedRegion = null;
      _selectedIsPosterior = false;
    });
  }

  void _emit() {
    // Emit a snapshot rather than the mutable internal list, so the parent
    // can never observe it changing underneath them.
    final snapshot = List<AnatomicalInjury>.unmodifiable(_injuries);
    _lastEmitted = snapshot;
    widget.onChanged(snapshot);
  }

  Map<String, List<AnatomicalInjury>> _byRegion(bool isPosterior) {
    final map = <String, List<AnatomicalInjury>>{};
    for (final i in _injuries) {
      if (i.isPosterior != isPosterior) continue;
      map.putIfAbsent(i.bodyRegion, () => []).add(i);
    }
    return map;
  }

  void _onMapTap(Offset localPosition, bool isPosterior, double scaleFactor) {
    final logical = localPosition / scaleFactor;
    final region = BodyMapPainter.regionAt(logical, isPosterior);
    if (region == null) return;
    setState(() {
      if (_selectedRegion == region && _selectedIsPosterior == isPosterior) {
        _selectedRegion = null;
      } else {
        _selectedRegion = region;
        _selectedIsPosterior = isPosterior;
      }
    });
  }

  void _addInjury(String region, String finding, bool isPosterior) {
    setState(() {
      _injuries.add(AnatomicalInjury(
        bodyRegion: region,
        finding: finding,
        isPosterior: isPosterior,
      ));
      _selectedRegion = null;
    });
    _emit();
  }

  void _removeInjury(int index) {
    setState(() => _injuries.removeAt(index));
    _emit();
  }

  Widget _buildMap(bool isPosterior, double width) {
    // One uniform scale for the logical 200x460 figure. The SizedBox below
    // pins the painted size to match, so _onMapTap's inverse is exact even
    // when an ancestor would otherwise squeeze the height.
    final scale = width / BodyMapPainter.logicalSize.width;
    final height = BodyMapPainter.logicalSize.height * scale;
    return Column(
      children: [
        Text(
          isPosterior ? 'BACK (Posterior)' : 'FRONT (Anterior)',
          style: TextStyle(
            fontWeight: FontWeight.w900,
            fontSize: 12,
            letterSpacing: 0.8,
            color: Colors.blueGrey.shade800,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          isPosterior
              ? 'as if standing behind the patient'
              : 'as if facing the patient',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 10,
            fontStyle: FontStyle.italic,
            color: Colors.blueGrey.shade500,
          ),
        ),
        const SizedBox(height: 6),
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: (d) => _onMapTap(d.localPosition, isPosterior, scale),
          child: SizedBox(
            width: width,
            height: height,
            child: CustomPaint(
              size: Size(width, height),
              painter: BodyMapPainter(
                isPosterior: isPosterior,
                injuriesByRegion: _byRegion(isPosterior),
                selectedRegion:
                    (_selectedIsPosterior == isPosterior) ? _selectedRegion : null,
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// A recorded injury, with a remove button a gloved hand can actually hit.
  Widget _buildInjuryTile(int index, AnatomicalInjury injury) {
    return Container(
      constraints: const BoxConstraints(minHeight: MciTheme.minTouchTarget),
      padding: const EdgeInsets.only(left: 12),
      decoration: BoxDecoration(
        color: Colors.red.shade50,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.red.shade200),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.emergency, color: Colors.red, size: 20),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              injury.label,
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
              onPressed: () => _removeInjury(index),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.grey.shade300),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 4,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: const [
                  Icon(Icons.accessibility_new_rounded,
                      color: Colors.blueGrey),
                  SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      'Anatomical Injury Mapper',
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
              Text(
                'Tap a region on the body, then pick a finding',
                style: TextStyle(
                    fontSize: 11, color: Colors.blueGrey.shade600),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // Front and back body maps side by side.
          LayoutBuilder(builder: (context, constraints) {
            // Side by side only while each figure can still be drawn large
            // enough for its narrowest region to meet the glove-sized touch
            // target. Otherwise stack them, which gives each the full width
            // rather than half of it.
            const gap = MciTheme.touchSpacing * 2;
            final pairedSlot = (constraints.maxWidth - gap) / 2;
            final isNarrow = pairedSlot < _minFigureWidth;
            final slotWidth = isNarrow ? constraints.maxWidth : pairedSlot;
            // The figure is 2.3x taller than it is wide, so an uncapped width
            // makes a pair that overflows its dialog or dwarfs the form.
            final figureWidth = math.min(slotWidth, _maxFigureWidth);
            final maps = [
              SizedBox(
                width: slotWidth,
                child: Center(child: _buildMap(false, figureWidth)),
              ),
              SizedBox(
                width: slotWidth,
                child: Center(child: _buildMap(true, figureWidth)),
              ),
            ];
            if (isNarrow) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  maps[0],
                  const SizedBox(height: MciTheme.touchSpacing * 2),
                  maps[1],
                ],
              );
            }
            return Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                maps[0],
                const SizedBox(width: gap),
                maps[1],
              ],
            );
          }),

          // Quick Finding Picker (visible when a region is tapped).
          if (_selectedRegion != null) ...[
            const SizedBox(height: 12),
            Container(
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
                    'Select Finding for: $_selectedRegion '
                    '(${_selectedIsPosterior ? "Back" : "Front"})',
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
                    children: _quickFindings.map((finding) {
                      return ElevatedButton(
                        style: MciTheme.largeButtonStyle(
                          backgroundColor: finding.contains('Tourniquet')
                              ? Colors.purple.shade700
                              : (finding.contains('Hemorrhage')
                                  ? Colors.red.shade800
                                  : Colors.blue.shade800),
                          foregroundColor: Colors.white,
                        ),
                        onPressed: () => _addInjury(
                            _selectedRegion!, finding, _selectedIsPosterior),
                        child: Text('+ $finding'),
                      );
                    }).toList(),
                  ),
                ],
              ),
            ),
          ],

          // List of added injuries.
          if (_injuries.isNotEmpty) ...[
            const SizedBox(height: 12),
            const Divider(),
            const Text(
              'Recorded Injuries:',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: MciTheme.touchSpacing,
              runSpacing: MciTheme.touchSpacing,
              children: _injuries
                  .asMap()
                  .entries
                  .map((e) => _buildInjuryTile(e.key, e.value))
                  .toList(),
            ),
          ],
        ],
      ),
    );
  }
}