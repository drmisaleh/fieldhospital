import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../../../data/models/clinical_service.dart';
import '../../../../../data/models/patient.dart';
import '../../controllers/patient_controller.dart';
import 'quick_look_widget.dart';
import 'vitals_chart_widget.dart';
import 'anthropometric_chart_widget.dart';
import 'fluid_balance_widget.dart';
import 'blood_glucose_chart_widget.dart';

// ---------------------------------------------------------------------------
// Sub-tab index
// ---------------------------------------------------------------------------
enum _ChartSubTab {
  quickLook,
  vitals,
  anthropometric,
  fluidBalance,
  bloodGlucose;

  String get label {
    switch (this) {
      case _ChartSubTab.quickLook:
        return 'Quick Look';
      case _ChartSubTab.vitals:
        return 'Vitals';
      case _ChartSubTab.anthropometric:
        return 'Anthropometric';
      case _ChartSubTab.fluidBalance:
        return 'Fluid Balance';
      case _ChartSubTab.bloodGlucose:
        return 'Blood Glucose';
    }
  }

  IconData get icon {
    switch (this) {
      case _ChartSubTab.quickLook:
        return LucideIcons.zap;
      case _ChartSubTab.vitals:
        return LucideIcons.activity;
      case _ChartSubTab.anthropometric:
        return LucideIcons.scale;
      case _ChartSubTab.fluidBalance:
        return LucideIcons.droplets;
      case _ChartSubTab.bloodGlucose:
        return LucideIcons.testTube;
    }
  }
}

// ---------------------------------------------------------------------------
// Main Charts Tab Widget
// ---------------------------------------------------------------------------

class ChartsTabWidget extends StatefulWidget {
  final Patient patient;
  final ClinicalService encounter;
  final bool canEdit;
  final PatientController patientCtrl;

  const ChartsTabWidget({
    super.key,
    required this.patient,
    required this.encounter,
    required this.canEdit,
    required this.patientCtrl,
  });

  @override
  State<ChartsTabWidget> createState() => _ChartsTabWidgetState();
}

class _ChartsTabWidgetState extends State<ChartsTabWidget> {
  _ChartSubTab _activeTab = _ChartSubTab.quickLook;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Secondary nav bar — horizontally scrollable
        _buildSecondaryNav(context, isDark),

        // Active sub-section
        Expanded(
          child: _buildActiveSection(context),
        ),
      ],
    );
  }

  Widget _buildSecondaryNav(BuildContext context, bool isDark) {
    return Container(
      color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF1F5F9),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(
          children: _ChartSubTab.values.map((tab) {
            final isActive = _activeTab == tab;
            return Padding(
              padding: const EdgeInsets.only(right: 8),
              child: _SubTabChip(
                tab: tab,
                isActive: isActive,
                isDark: isDark,
                onTap: () => setState(() => _activeTab = tab),
              ),
            );
          }).toList(),
        ),
      ),
    );
  }

  Widget _buildActiveSection(BuildContext context) {
    switch (_activeTab) {
      case _ChartSubTab.quickLook:
        return QuickLookWidget(
          patient: widget.patient,
          encounter: widget.encounter,
          patientCtrl: widget.patientCtrl,
        );
      case _ChartSubTab.vitals:
        return VitalsChartWidget(
          patient: widget.patient,
          encounter: widget.encounter,
          canEdit: widget.canEdit,
          patientCtrl: widget.patientCtrl,
        );
      case _ChartSubTab.anthropometric:
        return AnthropometricChartWidget(
          patient: widget.patient,
          encounter: widget.encounter,
          canEdit: widget.canEdit,
          patientCtrl: widget.patientCtrl,
        );
      case _ChartSubTab.fluidBalance:
        return FluidBalanceWidget(
          patient: widget.patient,
          encounter: widget.encounter,
          canEdit: widget.canEdit,
          patientCtrl: widget.patientCtrl,
        );
      case _ChartSubTab.bloodGlucose:
        return BloodGlucoseChartWidget(
          patient: widget.patient,
          encounter: widget.encounter,
          patientCtrl: widget.patientCtrl,
        );
    }
  }
}

// ---------------------------------------------------------------------------
// Sub-tab chip
// ---------------------------------------------------------------------------

class _SubTabChip extends StatelessWidget {
  final _ChartSubTab tab;
  final bool isActive;
  final bool isDark;
  final VoidCallback onTap;

  const _SubTabChip({
    required this.tab,
    required this.isActive,
    required this.isDark,
    required this.onTap,
  });

  Color get _activeColor => const Color(0xFF0EA5E9); // sky-500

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
              tab.icon,
              size: 14,
              color: isActive
                  ? _activeColor
                  : (isDark ? Colors.white54 : const Color(0xFF64748B)),
            ),
            const SizedBox(width: 6),
            Text(
              tab.label,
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
