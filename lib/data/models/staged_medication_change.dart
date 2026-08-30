import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'medication_models.dart';

enum StagedMedicationChangeType {
  add,
  adjust,
  hold,
  resume,
  stop;

  String get displayName {
    switch (this) {
      case StagedMedicationChangeType.add:
        return 'ADD';
      case StagedMedicationChangeType.adjust:
        return 'ADJUST';
      case StagedMedicationChangeType.hold:
        return 'HOLD';
      case StagedMedicationChangeType.resume:
        return 'RESUME';
      case StagedMedicationChangeType.stop:
        return 'STOP';
    }
  }

  Color get color {
    switch (this) {
      case StagedMedicationChangeType.add:
        return const Color(0xFF059669); // Emerald Green
      case StagedMedicationChangeType.adjust:
        return const Color(0xFF2563EB); // Royal Blue
      case StagedMedicationChangeType.hold:
        return const Color(0xFFD97706); // Amber
      case StagedMedicationChangeType.resume:
        return const Color(0xFF10B981); // Teal
      case StagedMedicationChangeType.stop:
        return const Color(0xFFDC2626); // Red
    }
  }

  IconData get icon {
    switch (this) {
      case StagedMedicationChangeType.add:
        return LucideIcons.plusCircle;
      case StagedMedicationChangeType.adjust:
        return LucideIcons.sliders;
      case StagedMedicationChangeType.hold:
        return LucideIcons.pause;
      case StagedMedicationChangeType.resume:
        return LucideIcons.play;
      case StagedMedicationChangeType.stop:
        return LucideIcons.circleStop;
    }
  }
}

class StagedMedicationChange {
  final String id;
  final StagedMedicationChangeType changeType;
  final MedicationOrder? newOrder;
  final MedicationOrder? originalOrder;
  final String? reason;
  final String? instructions;
  final Map<String, Map<String, String>>? changes;
  final DateTime effectiveDate;
  final String clinicianName;
  final String? clinicianId;

  StagedMedicationChange({
    required this.id,
    required this.changeType,
    this.newOrder,
    this.originalOrder,
    this.reason,
    this.instructions,
    this.changes,
    DateTime? effectiveDate,
    required this.clinicianName,
    this.clinicianId,
  }) : effectiveDate = effectiveDate ?? DateTime.now();

  String get medicationName {
    return newOrder?.medicationName ?? originalOrder?.medicationName ?? 'Medication';
  }

  String get summaryDescription {
    switch (changeType) {
      case StagedMedicationChangeType.add:
        if (newOrder != null) {
          if (newOrder!.schedule.kind == ScheduleKind.prn) {
            final ind = newOrder!.schedule.prnIndication ?? newOrder!.indication ?? "As Needed";
            return '${newOrder!.dose} ${newOrder!.unit} ${newOrder!.route} PRN ($ind)';
          }
          if (newOrder!.schedule.kind == ScheduleKind.continuous) {
            final rate = newOrder!.currentInfusionRate ?? newOrder!.infusionRate ?? newOrder!.schedule.infusionRate ?? 'Continuous';
            final carrier = (newOrder!.carrierFluid != null && newOrder!.carrierFluid!.isNotEmpty) ? ' in ${newOrder!.carrierFluid}' : '';
            return '${newOrder!.dose} ${newOrder!.unit}$carrier ${newOrder!.route} Continuous @ $rate';
          }
          return '${newOrder!.dose} ${newOrder!.unit} ${newOrder!.route} ${newOrder!.frequency}'.trim();
        }
        return 'New order';
      case StagedMedicationChangeType.adjust:
        if (newOrder != null && originalOrder != null) {
          final diffParts = <String>[];
          if (originalOrder!.dose != newOrder!.dose || originalOrder!.unit != newOrder!.unit) {
            diffParts.add('Dose: ${originalOrder!.dose} ${originalOrder!.unit} → ${newOrder!.dose} ${newOrder!.unit}');
          }
          if (originalOrder!.route != newOrder!.route) {
            diffParts.add('Route: ${originalOrder!.route} → ${newOrder!.route}');
          }
          if (originalOrder!.frequency != newOrder!.frequency) {
            diffParts.add('Freq: ${originalOrder!.frequency} → ${newOrder!.frequency}');
          }
          if (originalOrder!.indication != newOrder!.indication && newOrder!.indication != null) {
            diffParts.add('Indication: ${originalOrder!.indication ?? "None"} → ${newOrder!.indication}');
          }
          if (originalOrder!.minimumIntervalMinutes != newOrder!.minimumIntervalMinutes) {
            diffParts.add('Interval: ${originalOrder!.minimumIntervalMinutes ?? 0}m → ${newOrder!.minimumIntervalMinutes ?? 0}m');
          }
          if (originalOrder!.maxDailyDose != newOrder!.maxDailyDose) {
            diffParts.add('Max 24h: ${originalOrder!.maxDailyDose ?? "None"} → ${newOrder!.maxDailyDose ?? "None"}');
          }
          if (diffParts.isNotEmpty) {
            return diffParts.join(' • ');
          }
          return 'Regimen: ${newOrder!.formattedRegimen}';
        }
        return newOrder?.formattedRegimen ?? 'Modified regimen';
      case StagedMedicationChangeType.hold:
        return 'Place order on temporary hold${reason != null && reason!.isNotEmpty ? ": $reason" : ""}';
      case StagedMedicationChangeType.resume:
        return 'Resume medication administration schedule${instructions != null && instructions!.isNotEmpty ? ": $instructions" : ""}';
      case StagedMedicationChangeType.stop:
        return 'Discontinue medication course${reason != null && reason!.isNotEmpty ? ": $reason" : ""}';
    }
  }
}
