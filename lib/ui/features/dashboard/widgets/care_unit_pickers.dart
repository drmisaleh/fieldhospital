import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/models/care_unit_routing.dart';
import '../../../../data/models/er_room.dart';
import '../../../../data/models/patient.dart';
import '../../../../data/models/service_line.dart';
import '../../../../data/models/ward.dart';
import 'package:icrc_fieldhospital/ui/design_system/design_system.dart';

// Registration pickers for the care units CareUnitRouter chooses between.
// They only present choices; the caller decides what to offer and what to
// pre-select.

TextStyle _labelStyle(bool isDark) => TextStyle(
      fontSize: 12,
      fontWeight: FontWeight.bold,
      color: isDark ? Colors.grey[300] : const Color(0xFF475569),
    );

const _hintStyle = TextStyle(fontSize: 11, color: Colors.grey);

Widget _dot(Color color) => Container(
      width: 8,
      height: 8,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    );

/// General, or one of the service lines [patient] may join.
class ServiceLinePicker extends StatefulWidget {
  final List<ServiceLine> lines;
  final Patient patient;
  final String? value;
  final ValueChanged<String?> onChanged;

  /// Starts collapsed to a one-line summary with a Change button.
  ///
  /// Most patients are general, and asking which team owns them is not the
  /// first question worth asking at the desk. The line still decides which ER
  /// rooms and clinics are offered below, so it stays on the form - it is
  /// just no longer the thing the eye lands on. Already-chosen lines start
  /// expanded, so a choice is never hidden.
  final bool collapsible;

  const ServiceLinePicker({
    super.key,
    required this.lines,
    required this.patient,
    required this.value,
    required this.onChanged,
    this.collapsible = false,
  });

  @override
  State<ServiceLinePicker> createState() => _ServiceLinePickerState();
}

class _ServiceLinePickerState extends State<ServiceLinePicker> {
  late bool _expanded = !widget.collapsible || widget.value != null;

  List<ServiceLine> get lines => widget.lines;
  Patient get patient => widget.patient;
  String? get value => widget.value;
  ValueChanged<String?> get onChanged => widget.onChanged;

  @override
  void didUpdateWidget(covariant ServiceLinePicker oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A line arriving from elsewhere - a re-suggestion, or a different
    // patient being picked - should not stay hidden behind the summary.
    if (widget.value != null && !_expanded) {
      _expanded = true;
    }
  }

  ServiceLine? get _chosen {
    for (final line in lines) {
      if (line.id == value) return line;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    if (!_expanded) {
      final chosen = _chosen;
      final color = chosen?.displayColor ?? const Color(0xFF64748B);
      return Row(
        children: [
          Text('Service Line', style: _labelStyle(isDark)),
          const SizedBox(width: 8),
          if (chosen != null) _dot(color),
          if (chosen != null) const SizedBox(width: 6),
          Text(
            chosen?.name ?? 'General',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: isDark ? Colors.grey[300] : const Color(0xFF475569),
            ),
          ),
          TextButton(
            onPressed: () => setState(() => _expanded = true),
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: const Text('Change', style: TextStyle(fontSize: 12)),
          ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Service Line', style: _labelStyle(isDark)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            ChoiceChip(
              label: const Text('General'),
              selected: value == null,
              onSelected: (_) => onChanged(null),
            ),
            for (final line in lines)
              Builder(builder: (context) {
                final color = line.displayColor ?? const Color(0xFF0D9488);
                return ChoiceChip(
                  avatar: _dot(color),
                  label: Text(
                    line.suggests(patient) ? line.name : '${line.name} (outside usual age)',
                  ),
                  selected: value == line.id,
                  color: AppChip.fill(context, selected: color.withValues(alpha: 0.2)),
                  side: BorderSide(color: value == line.id ? color : color.withValues(alpha: 0.4)),
                  onSelected: (_) => onChanged(line.id),
                );
              }),
          ],
        ),
        const SizedBox(height: 4),
        const Text(
          "A service line sends the patient to its own clinics, ER rooms and wards first.",
          style: _hintStyle,
        ),
      ],
    );
  }
}

/// The ER room the patient waits in, with each room's live occupancy.
class ErRoomPicker extends StatelessWidget {
  final List<ErRoom> rooms;
  final Map<String, int> occupancy;
  final String? value;
  final ValueChanged<ErRoom?> onChanged;

  const ErRoomPicker({
    super.key,
    required this.rooms,
    required this.occupancy,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('ER Room', style: _labelStyle(isDark)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final room in rooms)
              Builder(builder: (context) {
                final color = room.displayColor ?? const Color(0xFF64748B);
                final taken = occupancy[room.id] ?? 0;
                final full = room.capacity > 0 && taken >= room.capacity;
                return Tooltip(
                  message: full ? '${room.name} is full' : room.name,
                  child: ChoiceChip(
                    avatar: full
                        ? const Icon(LucideIcons.triangleAlert, size: 14, color: Colors.redAccent)
                        : _dot(color),
                    label: Text(
                      room.capacity > 0 ? '${room.name}  $taken/${room.capacity}' : room.name,
                      style: TextStyle(color: full ? Colors.redAccent : null),
                    ),
                    selected: value == room.id,
                    color: AppChip.fill(context, selected: color.withValues(alpha: 0.2)),
                    side: BorderSide(color: value == room.id ? color : color.withValues(alpha: 0.4)),
                    onSelected: (_) => onChanged(room),
                  ),
                );
              }),
            ChoiceChip(
              label: const Text('Not assigned'),
              selected: value == null,
              onSelected: (_) => onChanged(null),
            ),
          ],
        ),
        const SizedBox(height: 4),
        const Text(
          'Suggested from the service line and triage; change it if the patient is placed elsewhere.',
          style: _hintStyle,
        ),
      ],
    );
  }
}

/// The ward to admit or transfer to, grouped the way CareUnitRouter ranks
/// them: the patient's own wards, their overflow, then the rest. Warns when
/// the choice is full, or puts a service-line patient outside the line's
/// wards (an outlier).
class WardPicker extends StatelessWidget {
  final List<WardOption> options;
  final String? value;
  final ValueChanged<Ward?> onChanged;
  final String label;

  /// The patient's service line, when they are on one.
  final String? lineName;

  const WardPicker({
    super.key,
    required this.options,
    required this.value,
    required this.onChanged,
    required this.label,
    this.lineName,
  });

  static String _heading(WardFit fit, String? lineName) => switch (fit) {
        WardFit.primary => lineName != null ? '$lineName wards' : 'General wards',
        WardFit.overflow => 'Overflow wards',
        WardFit.other => 'Other wards',
      };

  @override
  Widget build(BuildContext context) {
    WardOption? selected;
    for (final o in options) {
      if (o.ward.id == value) selected = o;
    }

    final items = <DropdownMenuItem<String>>[];
    for (final fit in WardFit.values) {
      final group = options.where((o) => o.fit == fit).toList();
      if (group.isEmpty) continue;
      items.add(DropdownMenuItem<String>(
        value: '__${fit.name}',
        enabled: false,
        child: Text(
          _heading(fit, lineName).toUpperCase(),
          style: const TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.bold,
            color: Colors.grey,
            letterSpacing: 0.5,
          ),
        ),
      ));
      for (final o in group) {
        final cap = o.ward.capacity;
        items.add(DropdownMenuItem<String>(
          value: o.ward.id,
          child: Row(
            children: [
              Expanded(
                child: Text('${o.ward.name} (${o.ward.code})', overflow: TextOverflow.ellipsis),
              ),
              const SizedBox(width: 8),
              Text(
                cap > 0 ? '${o.isFull ? 'FULL ' : ''}${o.occupied}/$cap' : '${o.occupied} in',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: o.isFull ? Colors.redAccent : Colors.green.shade700,
                ),
              ),
            ],
          ),
        ));
      }
    }

    final warnings = <String>[
      if (selected != null && selected.isFull)
        '${selected.ward.name} is full (${selected.occupied}/${selected.ward.capacity}); '
            'this patient goes over its beds.',
      if (selected != null && lineName != null && selected.fit != WardFit.primary)
        'Outside the $lineName wards: the patient stays $lineName\'s and shows as an outlier, '
            'while the bed counts against ${selected.ward.name}.',
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        DropdownButtonFormField<String>(
          // initialValue is read once; a new key shows a changed selection.
          key: ValueKey('ward-picker-${selected?.ward.id}'),
          initialValue: selected?.ward.id,
          isExpanded: true,
          decoration: InputDecoration(
            labelText: label,
            prefixIcon: const Icon(LucideIcons.hotel, size: 18),
            border: const OutlineInputBorder(),
            isDense: true,
            helperText: options.isEmpty ? 'No active ward admits this patient.' : null,
          ),
          items: items,
          onChanged: (id) {
            for (final o in options) {
              if (o.ward.id == id) return onChanged(o.ward);
            }
            onChanged(null);
          },
        ),
        for (final warning in warnings)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(LucideIcons.triangleAlert, size: 14, color: Colors.amber.shade800),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(warning, style: TextStyle(fontSize: 11, color: Colors.amber.shade900)),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
