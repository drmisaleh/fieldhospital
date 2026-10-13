import 'package:flutter/material.dart';
import 'package:fieldhospital/ui/design_system/design_system.dart';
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

  Color _getTriageBg(ErTriageLevel? level) => MciTheme.colorFor(level);


  Color _getTriageFg(ErTriageLevel? level) => MciTheme.onColorFor(level);


  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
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
      // The record opens by its id; with no patient record yet it still
      // opens. A tap that did nothing, its error swallowed, left a casualty
      // looking unopenable mid-incident.
      onTap: () => context.go(
        AppLinks.mciEncounter(enc.id),
        extra: {'patient': ?pat, 'encounter': enc},
      ),
      // At least the row height the board was laid out for, and taller with
      // larger text: a fixed 56 clipped the name at 200%.
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: AppDimensions.scaled(context, 56)),
        child: DecoratedBox(
          // The card colour, light or dark: a hard-coded white row was a
          // white bar across the dark board.
          decoration: BoxDecoration(
            color: colors.card,
            border: Border(
              bottom: BorderSide(color: colors.divider),
              left: BorderSide(color: triageColor, width: AppSpacing.xsPlus),
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: AppSpacing.xs),
            child: Row(
              children: [
                // Tag in its triage colour.
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: triageColor,
                    borderRadius: BorderRadius.circular(AppRadius.xs),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm, vertical: AppSpacing.xs),
                    child: Text(
                      casualty.tag,
                      style: context.text.label.copyWith(color: triageTextColor, fontWeight: FontWeight.w900),
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  flex: 3,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(pat?.displayIdentifier ?? casualty.displayName, style: context.text.cardTitle),
                      if (enc.referralSource != null && enc.referralSource!.isNotEmpty)
                        Text(enc.referralSource!, style: context.text.caption),
                    ],
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Flexible(
                  child: Text(
                    pat != null ? '${pat.ageFormatted} • ${pat.gender.displayName}' : 'Unidentified',
                    style: context.text.bodySmall.copyWith(color: colors.textMuted),
                  ),
                ),
                const SizedBox(width: AppSpacing.md),
                _IsolatedElapsedWait(timestamp: enc.timestamp),
                // Reconcile / merge, only for an unidentified record not yet
                // identified or merged. A full-size target: it was 28px.
                if (canMerge)
                  IconButton(
                    icon: Icon(LucideIcons.gitMerge, size: AppDimensions.iconSm, color: colors.info),
                    tooltip: 'Reconcile / Merge Casualty Record',
                    onPressed: () => showMergePatientDialog(context, pat),
                  ),
                Icon(LucideIcons.chevronRight, size: AppDimensions.iconSm, color: colors.textMuted),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _IsolatedElapsedWait extends StatelessWidget {
  final DateTime timestamp;

  const _IsolatedElapsedWait({required this.timestamp});

  static String _label(Duration d) =>
      d.inHours > 0 ? '${d.inHours}h ${d.inMinutes % 60}m wait' : '${d.inMinutes}m wait';

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    Widget badge(Duration d) => AppBadge(
          label: _label(d),
          // An hour waiting is overdue in an incident.
          color: d.inMinutes >= 60 ? colors.danger : colors.textMuted,
        );
    if (!Get.isRegistered<MciController>()) {
      return badge(DateTime.now().difference(timestamp));
    }
    final mciCtrl = Get.find<MciController>();
    return Obx(() => badge(mciCtrl.boardNow.value.difference(timestamp)));
  }
}
