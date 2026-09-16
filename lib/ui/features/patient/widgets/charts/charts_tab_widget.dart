import 'package:flutter/material.dart';

import '../../../../../data/models/clinical_module.dart';
import '../../../../../data/models/clinical_service.dart';
import '../../../../../data/models/patient.dart';
import '../../controllers/patient_controller.dart';
import 'chart_sections.dart';

// ---------------------------------------------------------------------------
// Main Charts Tab Widget
//
// The sections used to be a private enum and two switch statements, which
// meant a module could not add one without editing this file. They come from
// ChartSections now: the core five, then whatever the chart's modules bring.
// ---------------------------------------------------------------------------

class ChartsTabWidget extends StatefulWidget {
  final Patient patient;
  final ClinicalService encounter;
  final bool canEdit;
  final PatientController patientCtrl;

  /// The modules attached to this chart, computed once by the chart and
  /// handed down rather than recomputed here.
  final List<ClinicalModule> modules;

  const ChartsTabWidget({
    super.key,
    required this.patient,
    required this.encounter,
    required this.canEdit,
    required this.patientCtrl,
    this.modules = const [],
  });

  @override
  State<ChartsTabWidget> createState() => _ChartsTabWidgetState();
}

class _ChartsTabWidgetState extends State<ChartsTabWidget> {
  String _activeSectionId = ChartSections.core.first.id;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final sections = ChartSections.forModules(widget.modules);

    // Detaching a module must not leave the tab on a section that no longer
    // exists. Fall back here rather than correcting the field from build -
    // the next tap sets it properly.
    final active = sections.firstWhere(
      (s) => s.id == _activeSectionId,
      orElse: () => sections.first,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSecondaryNav(context, isDark, sections, active),
        Expanded(
          child: active.build(ChartSectionArgs(
            patient: widget.patient,
            encounter: widget.encounter,
            canEdit: widget.canEdit,
            patientCtrl: widget.patientCtrl,
          )),
        ),
      ],
    );
  }

  Widget _buildSecondaryNav(
    BuildContext context,
    bool isDark,
    List<ChartSection> sections,
    ChartSection active,
  ) {
    return Container(
      color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF1F5F9),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(
          children: sections.map((section) {
            return Padding(
              padding: const EdgeInsets.only(right: 8),
              child: _SubTabChip(
                label: section.label,
                icon: section.icon,
                // A module's section carries its module's colour, so it reads
                // as belonging to the specialty rather than to the chart.
                accent: section.module?.definition.accent,
                isActive: section.id == active.id,
                isDark: isDark,
                onTap: () => setState(() => _activeSectionId = section.id),
              ),
            );
          }).toList(),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Sub-tab chip
// ---------------------------------------------------------------------------

class _SubTabChip extends StatelessWidget {
  final String label;
  final IconData icon;
  final Color? accent;
  final bool isActive;
  final bool isDark;
  final VoidCallback onTap;

  const _SubTabChip({
    required this.label,
    required this.icon,
    required this.accent,
    required this.isActive,
    required this.isDark,
    required this.onTap,
  });

  Color get _activeColor => accent ?? const Color(0xFF0EA5E9); // sky-500

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        decoration: BoxDecoration(
          color: isActive
              ? _activeColor.withValues(alpha: isDark ? 0.2 : 0.12)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: isActive
                ? _activeColor
                : (isDark ? Colors.white12 : const Color(0xFFCBD5E1)),
            width: isActive ? 1.5 : 1.0,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 14,
              color: isActive
                  ? _activeColor
                  : (isDark ? Colors.white54 : const Color(0xFF64748B)),
            ),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: isActive ? FontWeight.bold : FontWeight.normal,
                color: isActive
                    ? _activeColor
                    : (isDark ? Colors.white70 : const Color(0xFF475569)),
                letterSpacing: 0.1,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
