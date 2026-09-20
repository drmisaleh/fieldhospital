import 'dart:math' as math;

import 'package:flutter/material.dart';
import '../../../../data/models/body_region.dart';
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
  final GlobalKey _mapsKey = GlobalKey();
  final GlobalKey _pickerKey = GlobalKey();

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

    if (_selectedRegion != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_pickerKey.currentContext != null) {
          Scrollable.ensureVisible(
            _pickerKey.currentContext!,
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeInOut,
          );
        }
      });
    }
  }

  void _addInjury(String region, String finding, bool isPosterior) {
    setState(() {
      _injuries.add(AnatomicalInjury(
        bodyRegion: region,
        regionCode: BodyRegions.fromLegacyName(region)?.code,
        finding: finding,
        isPosterior: isPosterior,
      ));
      _selectedRegion = null;
    });
    _emit();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_mapsKey.currentContext != null) {
        Scrollable.ensureVisible(
          _mapsKey.currentContext!,
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeInOut,
        );
      }
    });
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
      mainAxisSize: MainAxisSize.min,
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

  Widget _buildFindingPickerCard({required bool isSideBySide}) {
    final hasSelection = _selectedRegion != null;

    return Container(
      key: _pickerKey,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: hasSelection ? const Color(0xFFEFF6FF) : const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: hasSelection ? const Color(0xFF3B82F6) : Colors.grey.shade300,
          width: hasSelection ? 2.0 : 1.0,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(
                hasSelection ? Icons.gps_fixed : Icons.touch_app_outlined,
                color: hasSelection ? const Color(0xFF1D4ED8) : Colors.blueGrey,
                size: 18,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  hasSelection
                      ? 'Select Finding for: $_selectedRegion (${_selectedIsPosterior ? "Back" : "Front"})'
                      : 'Tap a region on the body to pick a finding',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    color: hasSelection ? const Color(0xFF1E3A8A) : Colors.blueGrey.shade700,
                    fontSize: 13,
                  ),
                ),
              ),
              if (hasSelection)
                IconButton(
                  icon: const Icon(Icons.close, size: 18),
                  tooltip: 'Deselect',
                  color: const Color(0xFF1D4ED8),
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                  onPressed: () => setState(() => _selectedRegion = null),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: MciTheme.touchSpacing,
            runSpacing: MciTheme.touchSpacing,
            children: _quickFindings.map((finding) {
              final isTourniquet = finding.contains('Tourniquet');
              final isHemorrhage = finding.contains('Hemorrhage');
              final isAmputation = finding.contains('Amputation');
              final isGsw = finding.contains('Gunshot');
              final isBlast = finding.contains('Blast');

              Color btnColor;
              if (isTourniquet) {
                btnColor = const Color(0xFF7E22CE);
              } else if (isHemorrhage || isAmputation) {
                btnColor = const Color(0xFFB91C1C);
              } else if (isGsw) {
                btnColor = const Color(0xFFC2410C);
              } else if (isBlast) {
                btnColor = const Color(0xFFD97706);
              } else {
                btnColor = const Color(0xFF1D4ED8);
              }

              return ElevatedButton(
                style: MciTheme.largeButtonStyle(
                  backgroundColor: hasSelection ? btnColor : Colors.grey.shade400,
                  foregroundColor: Colors.white,
                ),
                onPressed: hasSelection
                    ? () => _addInjury(_selectedRegion!, finding, _selectedIsPosterior)
                    : () {
                        ScaffoldMessenger.of(context).hideCurrentSnackBar();
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('Please tap a body region on the figure first.'),
                            duration: Duration(seconds: 2),
                          ),
                        );
                      },
                child: Text('+ $finding'),
              );
            }).toList(),
          ),

          if (isSideBySide && _injuries.isNotEmpty) ...[
            const SizedBox(height: 14),
            const Divider(),
            const SizedBox(height: 6),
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

          LayoutBuilder(builder: (context, constraints) {
            final isWide = constraints.maxWidth >= 800;

            if (isWide) {
              // ── SIDE-BY-SIDE LAYOUT (>= 800) ───────────────────────────────
              // Maps on the left, finding picker & recorded injuries on the right.
              // Both are visible simultaneously at the same vertical position
              // so the user never has to scroll up or down between selections.
              const gap = MciTheme.touchSpacing * 2;
              final leftWidth = math.min(480.0, constraints.maxWidth * 0.48);
              final pairedSlot = (leftWidth - gap) / 2;
              final figureWidth = math.min(pairedSlot, 230.0);

              final mapsWidget = SizedBox(
                key: _mapsKey,
                width: leftWidth,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: pairedSlot,
                      child: Center(child: _buildMap(false, figureWidth)),
                    ),
                    SizedBox(width: gap),
                    SizedBox(
                      width: pairedSlot,
                      child: Center(child: _buildMap(true, figureWidth)),
                    ),
                  ],
                ),
              );

              final rightWidget = Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(left: 16),
                  child: _buildFindingPickerCard(isSideBySide: true),
                ),
              );

              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  mapsWidget,
                  rightWidget,
                ],
              );
            }

            // ── STACKED LAYOUT (< 800) ───────────────────────────────────────
            // Front and back body maps side by side (or stacked if narrow).
            const gap = MciTheme.touchSpacing * 2;
            final pairedSlot = (constraints.maxWidth - gap) / 2;
            final isNarrow = pairedSlot < _minFigureWidth;
            final slotWidth = isNarrow ? constraints.maxWidth : pairedSlot;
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

            return Column(
              key: _mapsKey,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (isNarrow)
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      maps[0],
                      const SizedBox(height: MciTheme.touchSpacing * 2),
                      maps[1],
                    ],
                  )
                else
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      maps[0],
                      const SizedBox(width: gap),
                      maps[1],
                    ],
                  ),

                // Quick Finding Picker (visible when a region is tapped).
                if (_selectedRegion != null) ...[
                  const SizedBox(height: 12),
                  _buildFindingPickerCard(isSideBySide: false),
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
            );
          }),
        ],
      ),
    );
  }
}