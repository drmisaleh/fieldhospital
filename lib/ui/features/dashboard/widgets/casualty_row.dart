import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:get/get.dart';
import '../../../../app/routes/app_links.dart';
import '../../../../data/models/casualty_board.dart';
import '../../../../data/models/clinical_service.dart';
import '../../mci/controllers/mci_controller.dart';
import '../../mci/widgets/mci_theme.dart';
import '../../patient/widgets/profile/merge_patient_dialog.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

class CasualtyRowWidget extends StatelessWidget {
  final CasualtyRow casualty;

  const CasualtyRowWidget({
    super.key,
    required this.casualty,
  });

  Color _getTriageBg(ErTriageLevel? level) {
    switch (level) {
      case ErTriageLevel.immediate:
        return MciTheme.triageRed;
      case ErTriageLevel.urgent:
        return MciTheme.triageYellow;
      case ErTriageLevel.nonUrgent:
        return MciTheme.triageGreen;
      case ErTriageLevel.expectant:
        return MciTheme.triageBlue;
      case ErTriageLevel.deceased:
        return MciTheme.triageBlack;
      case null:
        return const Color(0xFF757575);
    }
  }

  Color _getTriageFg(ErTriageLevel? level) {
    switch (level) {
      case ErTriageLevel.urgent:
        return MciTheme.onTriageYellow;
      default:
        return Colors.white;
    }
  }

  @override
  Widget build(BuildContext context) {
    final enc = casualty.encounter;
    final pat = casualty.patient;
    final triageColor = _getTriageBg(enc.triageLevel);
    final triageTextColor = _getTriageFg(enc.triageLevel);
    final canMerge = pat != null &&
        pat.isUnidentified &&
        !pat.isMerged &&
        pat.mergedIntoId == null &&
        pat.identifiedAt == null;

    return InkWell(
      onTap: () {
        if (pat != null) {
          try {
            context.go(
              AppLinks.mciEncounter(enc.id),
              extra: {'patient': pat, 'encounter': enc},
            );
          } catch (_) {}
        }
      },
      child: Container(
        height: 56,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: Colors.white,
          border: Border(
            bottom: BorderSide(color: Colors.grey.shade200, width: 1),
            left: BorderSide(color: triageColor, width: 6),
          ),
        ),
        child: Row(
          children: [
            // Tag / Acuity Badge
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: triageColor,
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                casualty.tag,
                style: TextStyle(
                  color: triageTextColor,
                  fontWeight: FontWeight.w900,
                  fontSize: 12,
                  letterSpacing: 0.5,
                ),
              ),
            ),
            const SizedBox(width: 12),

            // Patient Name & Identifiers
            Expanded(
              flex: 3,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    pat?.displayIdentifier ?? casualty.displayName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 14,
                    ),
                  ),
                  if (enc.referralSource != null && enc.referralSource!.isNotEmpty)
                    Text(
                      enc.referralSource!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        color: Colors.grey.shade700,
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 10),

            // Age & Gender
            Text(
              pat != null
                  ? '${pat.ageFormatted} • ${pat.gender.displayName}'
                  : 'Unidentified',
              style: TextStyle(
                fontSize: 12,
                color: Colors.grey.shade600,
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(width: 14),

            // Isolated Elapsed Wait Time (Obx scoped solely to this widget)
            _IsolatedElapsedWait(timestamp: enc.timestamp),
            const SizedBox(width: 8),

            // Reconcile / Merge Button only if patient is unidentified, not already identified, and not merged
            if (canMerge) ...[
              IconButton(
                icon: const Icon(LucideIcons.gitMerge,
                    size: 16, color: Color(0xFF1E88E5)),
                tooltip: 'Reconcile / Merge Casualty Record',
                splashRadius: 16,
                padding: EdgeInsets.zero,
                constraints:
                    const BoxConstraints(minWidth: 28, minHeight: 28),
                onPressed: () =>
                    showMergePatientDialog(context, pat),
              ),
              const SizedBox(width: 4),
            ],

            const Icon(Icons.chevron_right, size: 18, color: Colors.grey),
          ],
        ),
      ),
    );
  }
}

class _IsolatedElapsedWait extends StatelessWidget {
  final DateTime timestamp;

  const _IsolatedElapsedWait({required this.timestamp});

  @override
  Widget build(BuildContext context) {
    if (!Get.isRegistered<MciController>()) {
      final diff = DateTime.now().difference(timestamp);
      return Text(
        '${diff.inMinutes}m wait',
        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
      );
    }

    final mciCtrl = Get.find<MciController>();
    return Obx(() {
      final now = mciCtrl.boardNow.value;
      final diff = now.difference(timestamp);
      final text = diff.inHours > 0
          ? '${diff.inHours}h ${diff.inMinutes % 60}m'
          : '${diff.inMinutes}m';
      final isOverdue = diff.inMinutes >= 60;

      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: isOverdue ? const Color(0xFFFFEBEE) : const Color(0xFFF5F5F5),
          borderRadius: BorderRadius.circular(4),
          border: Border.all(
            color: isOverdue ? const Color(0xFFEF9A9A) : const Color(0xFFE0E0E0),
            width: 0.5,
          ),
        ),
        child: Text(
          '$text wait',
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.bold,
            color: isOverdue ? const Color(0xFFC62828) : const Color(0xFF424242),
          ),
        ),
      );
    });
  }
}
