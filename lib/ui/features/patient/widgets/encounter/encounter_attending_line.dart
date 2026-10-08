import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../../data/models/app_permissions.dart';
import '../../../../../data/models/clinical_service.dart';
import '../../../../../data/models/user_profile.dart';
import '../../../../../data/services/database_service.dart';
import '../../../../design_system/design_system.dart';
import '../../../auth/controllers/auth_controller.dart';

/// "Attending: Dr Amal Haddad · Change" - who an encounter belongs to, and,
/// for whoever writes plans, the way to hand it over.
///
/// The attending is the one a follow-up nobody closed is escalated to
/// (sweep_follow_ups), so it is said on every chart rather than buried in the
/// encounter form. It is changed only through set_encounter_attending.
class EncounterAttendingLine extends StatelessWidget {
  final ClinicalService encounter;

  const EncounterAttendingLine({super.key, required this.encounter});

  @override
  Widget build(BuildContext context) {
    if (!Get.isRegistered<AuthController>()) return const SizedBox.shrink();
    final auth = Get.find<AuthController>();
    final id = encounter.attendingId;
    final name = id == null || id.isEmpty
        ? 'Not recorded'
        : auth.getUserName(id, fallback: 'Unknown clinician');
    // A closed visit keeps the attending it closed with.
    final canChange =
        !encounter.isClosed && auth.can(AppPermissions.createClinicalPlan);

    return Wrap(
      spacing: AppSpacing.xs,
      runSpacing: AppSpacing.xxs,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Icon(LucideIcons.stethoscope,
            size: AppDimensions.iconSm, color: context.colors.textMuted),
        Text('Attending', style: context.text.label),
        Text(name, key: const Key('encounter-attending-name'), style: context.text.cardTitle),
        if (canChange)
          TextButton(
            key: const Key('encounter-attending-change'),
            style: AppButtonStyles.dense(),
            onPressed: () => changeEncounterAttending(context, encounter),
            child: const Text('Change'),
          ),
      ],
    );
  }
}

/// Everyone who may be an encounter's attending, by name: active clinicians
/// who write plans - the set set_encounter_attending accepts.
List<UserProfile> attendingCandidates(AuthController auth) {
  return auth.userCache.values
      .where((u) =>
          u.isActive &&
          (auth.rolesMap[u.role]?.hasPermission(AppPermissions.createClinicalPlan) ?? false))
      .toList()
    ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
}

/// Asks who takes [encounter] over, and hands it to them. Returns whether it
/// was handed over.
Future<bool> changeEncounterAttending(
  BuildContext context,
  ClinicalService encounter,
) async {
  final auth = Get.find<AuthController>();
  final picked = await showAppDialog<UserProfile>(
    context: context,
    builder: (_) => _AttendingPicker(
      candidates: attendingCandidates(auth),
      currentId: encounter.attendingId,
    ),
  );
  if (picked == null || picked.uid == encounter.attendingId) return false;
  try {
    await Get.find<DatabaseService>().setEncounterAttending(encounter.id, picked.uid);
    AppToast.success('Attending changed', '${picked.name} is now the attending.');
    return true;
  } catch (e) {
    AppToast.error('Attending not changed', '$e'.replaceFirst('Bad state: ', ''));
    return false;
  }
}

class _AttendingPicker extends StatefulWidget {
  final List<UserProfile> candidates;
  final String? currentId;

  const _AttendingPicker({required this.candidates, required this.currentId});

  @override
  State<_AttendingPicker> createState() => _AttendingPickerState();
}

class _AttendingPickerState extends State<_AttendingPicker> {
  late String? _selected = widget.currentId;

  @override
  Widget build(BuildContext context) {
    final chosen = widget.candidates.firstWhereOrNull((u) => u.uid == _selected);
    return AppDialog(
      title: 'Hand over the encounter',
      subtitle: 'The attending answers for this encounter, and is told about '
          'follow-ups from it that nobody has closed.',
      icon: LucideIcons.stethoscope,
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const Key('attending-confirm'),
          onPressed: chosen == null || chosen.uid == widget.currentId
              ? null
              : () => Navigator.of(context).pop(chosen),
          child: const Text('Hand over'),
        ),
      ],
      child: widget.candidates.isEmpty
          ? const AppEmptyState(
              icon: LucideIcons.users,
              title: 'Nobody to hand over to',
              message: 'No active clinician who writes plans was found.',
            )
          : Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final u in widget.candidates)
                  ListTile(
                    key: Key('attending-option-${u.uid}'),
                    contentPadding: EdgeInsets.zero,
                    selected: u.uid == _selected,
                    leading: Icon(
                      u.uid == _selected ? LucideIcons.checkCircle2 : LucideIcons.circle,
                      size: AppDimensions.iconMd,
                    ),
                    title: Text(u.name, style: context.text.body),
                    subtitle: u.uid == widget.currentId
                        ? Text('Attending now', style: context.text.caption)
                        : null,
                    onTap: () => setState(() => _selected = u.uid),
                  ),
              ],
            ),
    );
  }
}
