import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../../app/routes/app_links.dart';
import '../../../../../data/models/labour_record.dart';
import '../../../../../data/models/partograph.dart';
import '../../../../../data/models/pregnancy.dart';
import '../../../../../data/services/database_service.dart';
import 'package:icrc_fieldhospital/data/services/live_feeds.dart';
import '../../controllers/patient_controller.dart';

// Maternity seen from the portals: a status chip for ward, bed and ER cards,
// and the labour board of every woman in labour.

/// A patient's maternity status as a small chip — in labour, pregnant with
/// her gestation, or postnatal day — and nothing otherwise.
class MaternityStatusChip extends StatelessWidget {
  final String patientId;
  final EdgeInsetsGeometry padding;

  const MaternityStatusChip({super.key, required this.patientId, this.padding = EdgeInsets.zero});

  @override
  Widget build(BuildContext context) {
    if (!Get.isRegistered<PatientController>()) return const SizedBox.shrink();
    return Obx(() {
      final status = Get.find<PatientController>().maternityStatusFor(patientId);
      if (status == null) return const SizedBox.shrink();
      final (color, icon) = switch (status.kind) {
        MaternityStatusKind.inLabour => (const Color(0xFFDB2777), LucideIcons.activity),
        MaternityStatusKind.pregnant => (const Color(0xFFEC4899), LucideIcons.baby),
        MaternityStatusKind.postnatal => (const Color(0xFF8B5CF6), LucideIcons.heart),
      };
      return Padding(
        padding: padding,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: color, width: 0.8),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 11, color: color),
              const SizedBox(width: 4),
              Text(status.label, style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: color)),
            ],
          ),
        ),
      );
    });
  }
}

/// Every woman in labour, with where she is and how her partograph reads.
/// A row opens her encounter's Maternity tab.
class LabourBoard extends StatelessWidget {
  const LabourBoard({super.key});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final ctrl = Get.find<PatientController>();
    return Obx(() {
      final labours = ctrl.openLabours.toList()..sort((a, b) => a.createdAt.compareTo(b.createdAt));
      return Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF1E293B) : Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0xFFDB2777).withValues(alpha: 0.35)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Icon(LucideIcons.activity, size: 18, color: Color(0xFFDB2777)),
                const SizedBox(width: 8),
                const Text('Labour board', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
                const SizedBox(width: 8),
                Text(
                  labours.isEmpty ? 'no one in labour' : '${labours.length} in labour',
                  style: const TextStyle(fontSize: 12, color: Colors.grey),
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (labours.isEmpty)
              const Text('No woman is in labour.', style: TextStyle(color: Colors.grey, fontSize: 13))
            else
              for (final l in labours) _LabourBoardRow(key: ValueKey(l.id), labour: l),
          ],
        ),
      );
    });
  }
}

class _LabourBoardRow extends StatefulWidget {
  final LabourRecord labour;
  const _LabourBoardRow({super.key, required this.labour});

  @override
  State<_LabourBoardRow> createState() => _LabourBoardRowState();
}

class _LabourBoardRowState extends State<_LabourBoardRow> {
  StreamSubscription<List<PartographObservation>>? _sub;
  Timer? _clock;
  List<PartographObservation> _observations = const [];

  @override
  void initState() {
    super.initState();
    _sub = LiveSubscription('Partograph', () => Get.find<DatabaseService>().getPartographObservationsStream(widget.labour.id), (rows) {
        if (mounted) setState(() => _observations = Partograph.chronological(rows));
      });
    // Findings such as "fetal heart rate due" move with the clock.
    _clock = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    _clock?.cancel();
    super.dispose();
  }

  /// The latest observation that has what [test] asks for.
  PartographObservation? _latest(bool Function(PartographObservation) test) {
    for (final o in _observations.reversed) {
      if (test(o)) return o;
    }
    return null;
  }

  static String _ago(Duration d) {
    if (d.inMinutes < 60) return '${d.inMinutes}m';
    final m = d.inMinutes % 60;
    return '${d.inHours}h${m == 0 ? '' : ' ${m}m'}';
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final ctrl = Get.find<PatientController>();
    final labour = widget.labour;
    final now = DateTime.now();

    return Obx(() {
      final patient = ctrl.patients.firstWhereOrNull((p) => p.id == labour.patientId);
      final pregnancy = ctrl.currentPregnancies.firstWhereOrNull((p) => p.id == labour.pregnancyId);
      final encounter = ctrl.allEncounters.firstWhereOrNull((e) => e.id == labour.encounterId);
      final ward = encounter == null ? null : ctrl.wards.firstWhereOrNull(encounter.isOnWard);
      final room = ctrl.erRoomById(encounter?.erRoomId);
      final bed = encounter?.bedNumber;
      final location = ward != null
          ? '${ward.name}${bed != null && bed.isNotEmpty ? ' • bed $bed' : ''}'
          : room?.name ?? encounter?.type.displayName ?? '';

      final active = labour.activePhaseAt;
      final since = active != null
          ? 'active labour ${_ago(now.difference(active))}'
          : 'in labour ${_ago(now.difference(labour.createdAt))}, latent';
      final lastCervix = _latest((o) => o.cervixCm != null);
      final lastFhr = _latest((o) => o.fetalHeartRate != null);
      final findings = Partograph.findings(_observations, now);
      final worst = findings.isEmpty ? null : findings.first;
      final statusColor = worst == null
          ? const Color(0xFF10B981)
          : worst.severity == FindingSeverity.critical
              ? Colors.redAccent
              : Colors.amber.shade800;
      final ga = pregnancy?.gestationLabelOn(now);

      final facts = [
        ?ga,
        since,
        if (lastCervix != null) 'cervix ${lastCervix.cervixCm} cm (${_ago(now.difference(lastCervix.observedAt))} ago)',
        if (lastFhr != null) 'FHR ${lastFhr.fetalHeartRate} (${_ago(now.difference(lastFhr.observedAt))} ago)',
        labour.membranesRupturedAt == null ? 'membranes intact' : 'membranes ruptured',
      ];

      return Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Material(
          color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
          borderRadius: BorderRadius.circular(12),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => context.go(AppLinks.encounter(labour.encounterId, tab: EncounterTab.maternity)),
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                border: Border(left: BorderSide(color: statusColor, width: 4)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 8,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(patient?.name ?? 'Unknown patient',
                                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                            if (location.isNotEmpty)
                              Text(location, style: const TextStyle(fontSize: 12, color: Colors.grey)),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(facts.join(' • '), style: const TextStyle(fontSize: 12)),
                        const SizedBox(height: 4),
                        Text(
                          worst == null
                              ? (_observations.isEmpty ? 'No observations yet.' : 'Partograph on track.')
                              : '${worst.message}${findings.length > 1 ? '  (+${findings.length - 1} more)' : ''}',
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: statusColor),
                        ),
                      ],
                    ),
                  ),
                  const Icon(LucideIcons.chevronRight, size: 18, color: Colors.grey),
                ],
              ),
            ),
          ),
        ),
      );
    });
  }
}
