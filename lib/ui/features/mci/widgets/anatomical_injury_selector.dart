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
  late List<AnatomicalInjury> _injuries;

  /// The zone being picked for, if any.
  BodyRegion? _selectedZone;

  /// Whether the list is showing instead of the figures. A peer to the map,
  /// not a fallback: naming a region is often quicker than aiming at one,
  /// and it is the only mode that works one-handed.
  bool _listMode = false;

  List<AnatomicalInjury>? _lastEmitted;

  /// Widest the figure is drawn; beyond this it dominates the layout without
  /// adding precision.
  static const double _maxFigureWidth = 320;

  /// Narrowest useful figure. Taps resolve to the nearest region, so there is
  /// no hard minimum the way there was with fixed tiles, but below this the
  /// anatomy stops being readable.
  static const double _minFigureWidth = 180;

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
      _selectedZone = null;
    });
  }

  void _emit() {
    final snapshot = List<AnatomicalInjury>.unmodifiable(_injuries);
    _lastEmitted = snapshot;
    widget.onChanged(snapshot);
  }

  Map<String, List<AnatomicalInjury>> _byZone(bool isPosterior) {
    final map = <String, List<AnatomicalInjury>>{};
    for (final injury in _injuries) {
      final zone = injury.zone;
      if (zone == null || zone.isPosterior != isPosterior) continue;
      map.putIfAbsent(zone.code, () => []).add(injury);
    }
    return map;
  }

  void _onMapTap(Offset localPosition, bool isPosterior, double scale) {
    final zone = BodyMapPainter.zoneAt(localPosition / scale, isPosterior);
    if (zone == null) return;
    setState(() {
      _selectedZone = _selectedZone?.code == zone.code ? null : zone;
    });
  }

  void _addInjury(BodyRegion zone, String finding) {
    setState(() {
      _injuries.add(AnatomicalInjury.at(zone, finding: finding));
    });
    _emit();
  }

  void _removeInjury(int index) {
    setState(() => _injuries.removeAt(index));
    _emit();
  }

  // ---- figures -------------------------------------------------------------

  Widget _buildMap(bool isPosterior, double width) {
    final logical = BodyMapPainter.sizeOf(isPosterior);
    final scale = width / logical.width;
    final height = logical.height * scale;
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
                textScaler: MediaQuery.textScalerOf(context),
                isPosterior: isPosterior,
                injuriesByZone: _byZone(isPosterior),
                selectedZone: _selectedZone?.isPosterior == isPosterior
                    ? _selectedZone?.code
                    : null,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildFigures() {
    return LayoutBuilder(builder: (context, constraints) {
      const gap = MciTheme.touchSpacing * 2;
      final pairedSlot = (constraints.maxWidth - gap) / 2;
      final isNarrow = pairedSlot < _minFigureWidth;
      final slotWidth = isNarrow ? constraints.maxWidth : pairedSlot;
      final figureWidth =
          math.max(math.min(slotWidth, _maxFigureWidth), 1.0);
      final maps = [
        SizedBox(
            width: slotWidth,
            child: Center(child: _buildMap(false, figureWidth))),
        SizedBox(
            width: slotWidth,
            child: Center(child: _buildMap(true, figureWidth))),
      ];
      if (isNarrow) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [maps[0], const SizedBox(height: gap), maps[1]],
        );
      }
      return Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [maps[0], const SizedBox(width: gap), maps[1]],
      );
    });
  }

  // ---- list mode -----------------------------------------------------------

  Widget _buildRegionList() {
    Widget section(String title, BodyView view) {
      final zones = BodyRegions.coarse.where((z) => z.view == view).toList()
        ..sort((a, b) => a.displayName.compareTo(b.displayName));
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              fontWeight: FontWeight.w900,
              fontSize: 12,
              letterSpacing: 0.8,
              color: Colors.blueGrey.shade800,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: MciTheme.touchSpacing,
            runSpacing: MciTheme.touchSpacing,
            children: zones.map((zone) {
              final injured = _injuries.any((i) => i.zone?.code == zone.code);
              final selected = _selectedZone?.code == zone.code;
              return OutlinedButton(
                // Five of the eight zone names appear on both figures
                // ('Right Arm' and so on); the section heading tells them
                // apart on screen, and the key does everywhere else.
                key: ValueKey(zone.code),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(
                      MciTheme.minTouchTarget, MciTheme.minTouchTarget),
                  padding: const EdgeInsets.symmetric(
                      horizontal: 16, vertical: 14),
                  backgroundColor: injured
                      ? Colors.red.shade50
                      : (selected ? Colors.blue.shade50 : null),
                  side: BorderSide(
                    width: selected || injured ? 2.5 : 1.5,
                    color: injured
                        ? Colors.red.shade700
                        : (selected
                            ? Colors.blue.shade700
                            : Colors.blueGrey.shade300),
                  ),
                  textStyle: const TextStyle(
                      fontSize: 15, fontWeight: FontWeight.w700),
                ),
                onPressed: () => setState(
                    () => _selectedZone = selected ? null : zone),
                child: Text(zone.displayName),
              );
            }).toList(),
          ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        section('FRONT (Anterior)', BodyView.anterior),
        const SizedBox(height: 16),
        section('BACK (Posterior)', BodyView.posterior),
      ],
    );
  }

  // ---- findings and recorded injuries -------------------------------------

  Widget _buildFindingPicker(BodyRegion zone) {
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
            'Select Finding for: ${zone.qualifiedName}',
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
                onPressed: () => _addInjury(zone, finding),
                child: Text('+ $finding'),
              );
            }).toList(),
          ),
        ],
      ),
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
              style:
                  const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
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
    final selected = _selectedZone;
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
                  Icon(Icons.accessibility_new_rounded, color: Colors.blueGrey),
                  SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      'Anatomical Injury Mapper',
                      style:
                          TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
              TextButton.icon(
                style: TextButton.styleFrom(
                  minimumSize: const Size(0, MciTheme.minTouchTarget),
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                ),
                icon: Icon(_listMode
                    ? Icons.accessibility_new_rounded
                    : Icons.format_list_bulleted_rounded),
                label: Text(_listMode ? 'Use body map' : 'Use region list'),
                onPressed: () => setState(() => _listMode = !_listMode),
              ),
            ],
          ),
          Text(
            _listMode
                ? 'Pick a region, then a finding'
                : 'Tap a region on the body, then pick a finding',
            style: TextStyle(fontSize: 11, color: Colors.blueGrey.shade600),
          ),
          const SizedBox(height: 12),

          if (_listMode) _buildRegionList() else _buildFigures(),

          if (selected != null) ...[
            const SizedBox(height: 12),
            _buildFindingPicker(selected),
          ],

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
