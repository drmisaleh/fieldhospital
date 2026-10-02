import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../../data/models/clinical_module.dart';
import 'package:icrc_fieldhospital/ui/design_system/design_system.dart';

// The shared furniture of a pathway tab. Both tabs show the same three
// states, so the shape lives here once rather than twice:
//
//   1. no open pathway  -> an invitation to start one from this visit
//   2. one open pathway -> the lens: phase, milestones, measurements
//   3. more than one    -> a selector, then the lens
//
// Visual language copied from the maternity tab so the three read as siblings,
// but the module's own accent replaces maternity's pink.

class PathwayPanel extends StatelessWidget {
  final Widget child;
  const PathwayPanel({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
      ),
      child: child,
    );
  }
}

class PathwayHeading extends StatelessWidget {
  final IconData icon;
  final Color accent;
  final String title;
  final String? subtitle;
  final List<Widget> trailing;

  const PathwayHeading({
    super.key,
    required this.icon,
    required this.accent,
    required this.title,
    this.subtitle,
    this.trailing = const [],
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: accent.withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(icon, color: accent, size: 22),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title,
                  style: const TextStyle(
                      fontSize: 17, fontWeight: FontWeight.bold)),
              if (subtitle != null) ...[
                const SizedBox(height: 2),
                Text(subtitle!,
                    style: const TextStyle(fontSize: 12, color: Colors.grey)),
              ],
            ],
          ),
        ),
        Wrap(spacing: 8, runSpacing: 8, children: trailing),
      ],
    );
  }
}

class PathwayChip extends StatelessWidget {
  final String label;
  final Color color;
  final IconData? icon;

  const PathwayChip(this.label,
      {super.key, this.color = const Color(0xFF64748B), this.icon});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.5)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 12, color: color),
            const SizedBox(width: 4),
          ],
          Text(label,
              style: TextStyle(
                  fontSize: 11, fontWeight: FontWeight.w600, color: color)),
        ],
      ),
    );
  }
}

class PathwayFact extends StatelessWidget {
  final String label;
  final String value;
  final Color? color;

  const PathwayFact(this.label, this.value, {super.key, this.color});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 28, bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label.toUpperCase(),
              style: const TextStyle(
                  fontSize: 10,
                  color: Colors.grey,
                  letterSpacing: 0.6,
                  fontWeight: FontWeight.w600)),
          const SizedBox(height: 2),
          Text(value,
              style: TextStyle(
                  fontSize: 15, fontWeight: FontWeight.bold, color: color)),
        ],
      ),
    );
  }
}

/// One step on the pathway, with the visit it happened at.
class PathwayMilestone {
  final String label;
  final DateTime? on;
  final String? detail;
  final bool done;

  const PathwayMilestone({
    required this.label,
    this.on,
    this.detail,
    this.done = false,
  });
}

/// The milestones of a pathway, aggregated across every encounter it has been
/// seen at. This is the thing an encounter-scoped record cannot show: what
/// happened to this patient months before today's visit.
class PathwayTimeline extends StatelessWidget {
  final List<PathwayMilestone> milestones;
  final Color accent;
  final String Function(DateTime) format;

  const PathwayTimeline({
    super.key,
    required this.milestones,
    required this.accent,
    required this.format,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < milestones.length; i++)
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Column(
                  children: [
                    Container(
                      width: 12,
                      height: 12,
                      margin: const EdgeInsets.only(top: 3),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: milestones[i].done
                            ? accent
                            : Colors.transparent,
                        border: Border.all(
                          color: milestones[i].done
                              ? accent
                              : (isDark
                                  ? const Color(0xFF475569)
                                  : const Color(0xFFCBD5E1)),
                          width: 1.5,
                        ),
                      ),
                    ),
                    if (i < milestones.length - 1)
                      Expanded(
                        child: Container(
                          width: 1.5,
                          margin: const EdgeInsets.symmetric(vertical: 2),
                          color: isDark
                              ? const Color(0xFF334155)
                              : const Color(0xFFE2E8F0),
                        ),
                      ),
                  ],
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(
                        bottom: i < milestones.length - 1 ? 14 : 0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          milestones[i].label,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: milestones[i].done
                                ? FontWeight.w600
                                : FontWeight.normal,
                            color: milestones[i].done
                                ? null
                                : Colors.grey,
                          ),
                        ),
                        if (milestones[i].on != null || milestones[i].detail != null)
                          Text(
                            [
                              if (milestones[i].on != null)
                                format(milestones[i].on!),
                              if (milestones[i].detail != null)
                                milestones[i].detail!,
                            ].join(' · '),
                            style: const TextStyle(
                                fontSize: 11, color: Colors.grey),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// Shown when the patient has no open pathway of this kind. The module was
/// attached to this chart, so the clinician meant something by it - offer the
/// one action that makes the tab useful rather than an empty page.
class PathwayEmptyState extends StatelessWidget {
  final ClinicalModule module;
  final String explanation;
  final String actionLabel;
  final VoidCallback? onStart;

  const PathwayEmptyState({
    super.key,
    required this.module,
    required this.explanation,
    required this.actionLabel,
    this.onStart,
  });

  @override
  Widget build(BuildContext context) {
    final def = module.definition;
    return PathwayPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          PathwayHeading(
            icon: def.icon,
            accent: def.accent,
            title: def.displayName,
            subtitle: explanation,
          ),
          const SizedBox(height: 16),
          if (onStart != null)
            FilledButton.icon(
              onPressed: onStart,
              icon: const Icon(LucideIcons.plus, size: 16),
              label: Text(actionLabel),
              style: FilledButton.styleFrom(backgroundColor: def.accent),
            )
          else
            const Text(
              'You do not have permission to start one.',
              style: TextStyle(fontSize: 12, color: Colors.grey),
            ),
        ],
      ),
    );
  }
}

/// Shown above the lens when the patient has more than one open pathway - a
/// bilateral amputee, or a patient carrying a second stoma.
class PathwaySelector<T> extends StatelessWidget {
  final List<T> pathways;
  final T selected;
  final String Function(T) label;
  final Color accent;
  final ValueChanged<T> onSelected;

  const PathwaySelector({
    super.key,
    required this.pathways,
    required this.selected,
    required this.label,
    required this.accent,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    if (pathways.length < 2) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final p in pathways)
            ChoiceChip(
              label: Text(label(p)),
              selected: p == selected,
              color: AppChip.fill(context, selected: accent.withValues(alpha: 0.18)),
              side: BorderSide(
                color: p == selected
                    ? accent
                    : accent.withValues(alpha: 0.35),
              ),
              onSelected: (_) => onSelected(p),
            ),
        ],
      ),
    );
  }
}
