import 'package:flutter/material.dart';
import '../../../../data/models/mci_intake.dart';
import 'body_map_painter.dart';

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
    widget.onChanged(_injuries);
  }

  void _removeInjury(int index) {
    setState(() => _injuries.removeAt(index));
    widget.onChanged(_injuries);
  }

  Widget _buildMap(bool isPosterior) {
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
        const SizedBox(height: 6),
        LayoutBuilder(builder: (context, constraints) {
          // Scale the logical 200x460 figure to the available width.
          final scale = constraints.maxWidth / BodyMapPainter.logicalSize.width;
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: (d) => _onMapTap(d.localPosition, isPosterior, scale),
            child: CustomPaint(
              size: Size(
                constraints.maxWidth,
                BodyMapPainter.logicalSize.height * scale,
              ),
              painter: BodyMapPainter(
                isPosterior: isPosterior,
                injuriesByRegion: _byRegion(isPosterior),
                selectedRegion:
                    (_selectedIsPosterior == isPosterior) ? _selectedRegion : null,
              ),
            ),
          );
        }),
      ],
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
            final isNarrow = constraints.maxWidth < 420;
            final mapWidth = isNarrow
                ? constraints.maxWidth
                : (constraints.maxWidth - 24) / 2;
            final maps = [
              SizedBox(width: mapWidth, child: _buildMap(false)),
              SizedBox(width: mapWidth, child: _buildMap(true)),
            ];
            if (isNarrow) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  maps[0],
                  const SizedBox(height: 16),
                  maps[1],
                ],
              );
            }
            return Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                maps[0],
                const SizedBox(width: 24),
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
                    spacing: 8,
                    runSpacing: 8,
                    children: _quickFindings.map((finding) {
                      return ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor:
                              finding.contains('Tourniquet')
                                  ? Colors.purple.shade700
                                  : (finding.contains('Hemorrhage')
                                      ? Colors.red.shade800
                                      : Colors.blue.shade800),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 10),
                          textStyle: const TextStyle(
                              fontWeight: FontWeight.bold, fontSize: 13),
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
              spacing: 8,
              runSpacing: 6,
              children: _injuries.asMap().entries.map((entry) {
                final idx = entry.key;
                final injury = entry.value;
                return Chip(
                  avatar:
                      const Icon(Icons.emergency, color: Colors.red, size: 16),
                  label: Text(
                    injury.toString(),
                    style: const TextStyle(
                        fontWeight: FontWeight.bold, fontSize: 12),
                  ),
                  deleteIcon: const Icon(Icons.close, size: 16),
                  onDeleted: () => _removeInjury(idx),
                  backgroundColor: Colors.red.shade50,
                  side: BorderSide(color: Colors.red.shade200),
                );
              }).toList(),
            ),
          ],
        ],
      ),
    );
  }
}