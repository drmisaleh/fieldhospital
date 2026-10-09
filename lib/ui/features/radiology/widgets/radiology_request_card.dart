import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/models/clinical_action_models.dart';
import '../../../../data/models/clinical_service.dart';
import '../../../../data/models/patient.dart';
import 'package:get/get.dart';
import '../../auth/controllers/auth_controller.dart';
import '../../../design_system/design_system.dart';

/// One imaging order on the radiology portal: who, where they are, what is
/// asked and why, where it stands, and what may be done with it now.
class RadiologyRequestCard extends StatelessWidget {
  const RadiologyRequestCard({
    super.key,
    required this.order,
    required this.encounter,
    this.patient,
    this.actions = const [],
    this.now,
  });

  final RadiologyActionOrder order;
  final ClinicalService encounter;
  final Patient? patient;

  /// The buttons the viewer may use on it, already chosen by the portal.
  final List<Widget> actions;

  /// The clock "ago" and "in" are measured from; the device's when null.
  final DateTime? now;

  static final _clock = DateFormat('EEE d MMM HH:mm');

  /// "Ward 3, bed 12", or what kind of visit it is.
  String get _where {
    final ward = encounter.wardNumber?.trim();
    final bed = encounter.bedNumber?.trim();
    if (ward != null && ward.isNotEmpty) {
      return bed == null || bed.isEmpty ? 'Ward $ward' : 'Ward $ward, bed $bed';
    }
    return encounter.type.displayName;
  }

  /// "2h 10m", "3d".
  static String _span(Duration d) {
    if (d.inMinutes < 60) return '${d.inMinutes}m';
    if (d.inHours < 24) {
      final m = d.inMinutes % 60;
      return m == 0 ? '${d.inHours}h' : '${d.inHours}h ${m}m';
    }
    return '${d.inDays}d';
  }

  /// Who asked for it, by name: an order may carry only its orderer's id.
  static String _requester(RadiologyActionOrder o) {
    if (!Get.isRegistered<AuthController>()) return o.requestedBy;
    return Get.find<AuthController>().getUserName(o.requestedById, fallback: o.requestedBy);
  }

  Widget _status(BuildContext context) {
    final colors = context.colors;
    final o = order;
    if (o.isCompleted) {
      return AppBadge(label: 'Completed', color: colors.success, icon: LucideIcons.check, outlined: true);
    }
    if (o.isWithdrawn) {
      return AppBadge(
        key: Key('radiology-cancelled-${o.id}'),
        label: 'Cancelled',
        color: colors.textMuted,
        icon: LucideIcons.ban,
        outlined: true,
      );
    }
    if (o.isReferredOut) {
      return AppBadge(label: 'Referred', color: colors.warningStrong, icon: LucideIcons.truck, outlined: true);
    }
    if (o.isBooked) {
      return AppBadge(label: 'Booked', color: colors.info, icon: LucideIcons.calendarClock, outlined: true);
    }
    return AppBadge(label: 'Requested', color: colors.warning, icon: LucideIcons.clock, outlined: true);
  }

  /// When a booked study is due, or where a referred one went.
  String? _whenLine(DateTime at) {
    final o = order;
    if (!o.isCompleted && o.isBooked) {
      final ahead = o.scheduledAt!.difference(at);
      return 'Booked for ${_clock.format(o.scheduledAt!)}'
          '${ahead.isNegative ? ' · report awaited' : ' · in ${_span(ahead)}'}';
    }
    if (o.isReferral && !o.isCompleted) {
      if (!o.isReferredOut) {
        return o.referralFacility == null
            ? 'Not yet referred'
            : 'Not yet referred · usually to ${o.referralFacility}';
      }
      return [
        'Referred to ${o.referralFacility ?? 'another hospital'}',
        if (o.referredAt case final t?) 'on ${_clock.format(t)}',
        if (o.appointmentAt case final t?) 'appointment ${_clock.format(t)}',
      ].join(' · ');
    }
    if (o.isReferral && o.isCompleted && o.referralFacility != null) {
      return 'Done at ${o.referralFacility}'
          '${o.outsidePerformedAt == null ? '' : ' on ${DateFormat('d MMM yyyy').format(o.outsidePerformedAt!)}'}';
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final text = context.text;
    final at = now ?? DateTime.now();
    final o = order;
    final whenLine = _whenLine(at);
    final booked = o.isBooked && !o.isCompleted;
    final due = booked && o.scheduledAt!.isBefore(at);
    return AppCard(
      key: Key('radiology-card-${o.id}'),
      padding: AppInsets.cardDense,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(o.title, style: text.cardTitle),
              if (o.priority != ActionPriority.routine)
                AppBadge(label: o.priority.displayName, color: o.priority.color),
              if (o.portable && !o.isReferral)
                AppBadge(label: 'Portable', color: colors.accent, icon: LucideIcons.bed),
              _status(context),
              if (o.criticalFinding != null)
                AppBadge(label: 'Critical finding', color: colors.danger, icon: LucideIcons.triangleAlert),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            [
              patient?.name ?? 'Unknown patient',
              if (patient?.mrn != null) patient!.mrnLabel,
              _where,
            ].join(' · '),
            key: Key('radiology-patient-${o.id}'),
            style: text.body,
          ),
          Text(
            'Requested by ${_requester(o)} · ${_span(at.difference(o.createdAt))} ago',
            style: text.caption,
          ),
          if (o.clinicalIndication != null) ...[
            const SizedBox(height: AppSpacing.xs),
            Text('Indication: ${o.clinicalIndication}', style: text.bodySmall),
          ],
          if (whenLine != null) ...[
            const SizedBox(height: AppSpacing.xs),
            Text(
              whenLine,
              key: Key(booked ? 'radiology-booked-${o.id}' : 'radiology-when-${o.id}'),
              style: text.bodySmall.copyWith(
                fontWeight: FontWeight.w600,
                color: due ? colors.warningStrong : colors.textSecondary,
              ),
            ),
          ],
          if (o.isCompleted && (o.reportSummary ?? '').isNotEmpty) ...[
            const SizedBox(height: AppSpacing.sm),
            AppInset(
              child: Text(o.reportSummary!, key: Key('radiology-report-${o.id}'), style: text.bodySmall),
            ),
          ],
          if (actions.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.sm),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.xs,
              alignment: WrapAlignment.end,
              children: actions,
            ),
          ],
        ],
      ),
    );
  }
}
