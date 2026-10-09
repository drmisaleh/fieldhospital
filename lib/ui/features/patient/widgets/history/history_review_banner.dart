import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../../data/models/patient.dart';
import '../../../../../data/models/patient_history.dart';
import '../../../../../data/services/database_service.dart';
import '../../../../design_system/design_system.dart';
import '../../controllers/patient_controller.dart';
import '../../controllers/patient_history_feed.dart';
import 'patient_history_card.dart';

/// On a visit: which sections of the patient's history are due for review,
/// and a way to review them now, taken in [encounterId]. A reminder only;
/// nothing waits on it (20261229100000). Nothing is drawn while every
/// section is current, or on a closed visit.
class HistoryReviewBanner extends StatefulWidget {
  const HistoryReviewBanner({
    super.key,
    required this.patient,
    required this.encounterId,
    this.readOnly = false,
    this.margin = EdgeInsets.zero,
  });

  final Patient patient;
  final String encounterId;
  final bool readOnly;
  final EdgeInsetsGeometry margin;

  @override
  State<HistoryReviewBanner> createState() => _HistoryReviewBannerState();
}

class _HistoryReviewBannerState extends State<HistoryReviewBanner> {
  late final DatabaseService _db = Get.find<DatabaseService>();
  late PatientHistoryFeed _feed = PatientHistoryFeed(_db, widget.patient.id, reviewsOnly: true);

  @override
  void didUpdateWidget(covariant HistoryReviewBanner oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.patient.id != widget.patient.id) {
      _feed.dispose();
      _feed = PatientHistoryFeed(_db, widget.patient.id, reviewsOnly: true);
    }
  }

  @override
  void dispose() {
    _feed.dispose();
    super.dispose();
  }

  Patient get _patient {
    if (!Get.isRegistered<PatientController>()) return widget.patient;
    return Get.find<PatientController>().patients.firstWhereOrNull((p) => p.id == widget.patient.id) ??
        widget.patient;
  }

  @override
  Widget build(BuildContext context) {
    if (widget.readOnly) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: _feed,
      builder: (context, _) {
        if (_feed.loading) return const SizedBox.shrink();
        final patient = _patient;
        final reviews = _feed.reviewsFor(patient);
        final due = [for (final s in HistorySection.values) if (reviews[s]!.needsReview) reviews[s]!];
        if (due.isEmpty) return const SizedBox.shrink();
        final colors = context.colors;
        final never = due.where((r) => r.state == HistoryReviewState.never).map((r) => r.section.label).toList();
        final lapsed = due.where((r) => r.state == HistoryReviewState.due).map((r) => r.section.label).toList();
        return Padding(
          padding: widget.margin,
          child: AppCard(
            key: const Key('history-review-banner'),
            color: AppColors.tint(colors.warningStrong),
            borderColor: AppColors.tintBorder(colors.warningStrong),
            padding: AppInsets.cardDense,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(LucideIcons.history, size: AppDimensions.iconMd, color: colors.warningStrong),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('History review due', style: context.text.cardTitle),
                      if (lapsed.isNotEmpty)
                        Text('Not reviewed lately: ${lapsed.join(', ')}', style: context.text.bodySmall),
                      if (never.isNotEmpty)
                        Text('Never reviewed: ${never.join(', ')}', style: context.text.bodySmall),
                      const SizedBox(height: AppSpacing.sm),
                      OutlinedButton.icon(
                        key: const Key('history-review-banner-open'),
                        onPressed: () => showPatientHistory(context, patient, encounterId: widget.encounterId),
                        icon: const Icon(LucideIcons.listChecks, size: AppDimensions.iconSm),
                        label: const Text('Review history'),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
