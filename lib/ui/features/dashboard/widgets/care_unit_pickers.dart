import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/models/er_room.dart';
import '../../../../data/models/patient.dart';
import '../../../../data/models/service_line.dart';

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
class ServiceLinePicker extends StatelessWidget {
  final List<ServiceLine> lines;
  final Patient patient;
  final String? value;
  final ValueChanged<String?> onChanged;

  const ServiceLinePicker({
    super.key,
    required this.lines,
    required this.patient,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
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
                  selectedColor: color.withValues(alpha: 0.2),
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
                    selectedColor: color.withValues(alpha: 0.2),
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
