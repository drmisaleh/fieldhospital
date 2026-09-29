import 'package:flutter/material.dart';

import '../../../../app/theme/app_theme.dart';
import '../../../../data/models/standing_order_schedule.dart';

/// Says, under a frequency field, how the ward will be asked to carry the
/// order out: "Due every 2 h" or "Not scheduled - in force until
/// discontinued". A frequency the app cannot read ("now and then") is never
/// due, and would otherwise look scheduled to whoever wrote it.
///
/// [fallback] is read when [controller] is empty, as a nursing instruction
/// without a frequency is read from its wording.
class StandingFrequencyHint extends StatelessWidget {
  final TextEditingController controller;
  final TextEditingController? fallback;

  const StandingFrequencyHint({super.key, required this.controller, this.fallback});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([controller, ?fallback]),
      builder: (context, _) {
        final own = controller.text.trim();
        final interval = parseStandingFrequency(own.isNotEmpty ? own : fallback?.text);
        final muted = AppSurfaces.of(context).mutedText;
        return Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            interval == null
                ? own.isEmpty
                    ? 'Not scheduled - in force until discontinued'
                    : 'Not a frequency the ward is reminded of - try q2h, q4h, BD'
                : 'Due every ${describeInterval(interval)}',
            key: const Key('standing-frequency-hint'),
            style: TextStyle(fontSize: 12, color: muted),
          ),
        );
      },
    );
  }
}
