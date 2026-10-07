import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/models/app_permissions.dart';
import '../../../../data/models/clinical_module.dart';
import '../../../../data/models/clinical_service.dart';
import '../../../../data/models/module_episode.dart';
import '../../../../data/models/patient.dart';
import '../../../../data/models/user_profile.dart';
import '../../../design_system/design_system.dart';
import '../../auth/controllers/auth_controller.dart';
import '../controllers/patient_controller.dart';
import 'orthopaedics/orthopaedics_dialogs.dart' show OrthoChoiceGroup;

final _day = DateFormat('d MMM yyyy');

/// Who may coordinate a register entry: active staff who may write one
/// (module_episodes_guard refuses anyone inactive).
List<UserProfile> registerCoordinatorCandidates() {
  if (!Get.isRegistered<AuthController>()) return const [];
  final auth = Get.find<AuthController>();
  bool writes(UserProfile u) {
    final role = auth.rolesMap[u.role];
    return role != null &&
        (role.hasPermission(AppPermissions.recordVitals) ||
            role.hasPermission(AppPermissions.enterProgressNote));
  }

  return auth.userCache.values.where((u) => u.isActive && writes(u)).toList()
    ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
}

/// [id]'s name, for a coordinator who may since have left.
String coordinatorName(String id) => Get.isRegistered<AuthController>()
    ? Get.find<AuthController>().getUserName(id, fallback: 'Unknown staff')
    : 'Unknown staff';

/// Picks a register's coordinator - for one entry, or the register's usual
/// one in Settings. A coordinator no longer on the list (they have left) is
/// kept as an option, so opening the form does not quietly drop them.
class CoordinatorField extends StatelessWidget {
  final String? value;
  final ValueChanged<String?> onChanged;
  final String label;
  final String? helper;
  final Key fieldKey;

  const CoordinatorField({
    super.key,
    required this.value,
    required this.onChanged,
    this.label = 'Coordinator',
    this.helper,
    this.fieldKey = const Key('module-episode-coordinator'),
  });

  @override
  Widget build(BuildContext context) {
    final candidates = registerCoordinatorCandidates();
    final current = value;
    return DropdownButtonFormField<String?>(
      key: fieldKey,
      initialValue: value,
      isExpanded: true,
      decoration: InputDecoration(
        labelText: label,
        helperText: helper,
        helperMaxLines: 2,
      ),
      items: [
        const DropdownMenuItem<String?>(value: null, child: Text('Nobody named')),
        for (final u in candidates)
          DropdownMenuItem<String?>(value: u.uid, child: Text(u.name)),
        if (current != null && !candidates.any((u) => u.uid == current))
          DropdownMenuItem<String?>(
            value: current,
            child: Text('${coordinatorName(current)} (no longer active)'),
          ),
      ],
      onChanged: onChanged,
    );
  }
}

/// The patient's entry on a composed module's register (20261208200000):
/// where they stand, when they are next due, and why they were enrolled -
/// or, when they are on no register yet, the button that puts them on it.
///
/// Patient-scoped: the same entry shows on every visit's page, and on the
/// module's register in the Pathways portal, until it ends.
class ModuleRegisterCard extends StatelessWidget {
  final ClinicalModule module;
  final Patient patient;
  final ClinicalService encounter;

  const ModuleRegisterCard({
    super.key,
    required this.module,
    required this.patient,
    required this.encounter,
  });

  static bool _canWrite() {
    if (!Get.isRegistered<AuthController>()) return true;
    final auth = Get.find<AuthController>();
    return auth.can(AppPermissions.recordVitals) ||
        auth.can(AppPermissions.enterProgressNote);
  }

  Future<void> _guard(Future<void> Function() write, String failed) async {
    try {
      await write();
    } catch (e) {
      AppToast.error(failed, '$e'.replaceFirst('Bad state: ', ''));
    }
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = Get.find<PatientController>();
    final def = module.definition;
    final canWrite = _canWrite();
    return AppCard(
      key: ValueKey('module-register-${module.wire}'),
      child: Obx(() {
        final episode = ctrl.openModuleEpisodeFor(patient.id, module);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AppSectionHeader(
              title: '${def.displayName} register',
              icon: LucideIcons.listChecks,
              trailing: episode == null
                  ? null
                  : AppBadge(
                      label: episode.status.label,
                      color: episode.status == ModuleEpisodeStatus.active
                          ? def.accent
                          : context.colors.textMuted,
                    ),
            ),
            const SizedBox(height: AppSpacing.sm),
            if (episode == null) ...[
              Text(
                '${patient.name} is not on this register. Putting them on it '
                'follows them between visits, on this page and in the '
                'Pathways portal.',
                style: context.text.bodySmall,
              ),
              if (canWrite) ...[
                const SizedBox(height: AppSpacing.sm),
                Wrap(children: [
                  FilledButton.icon(
                    key: const Key('module-register-enrol'),
                    icon: const Icon(LucideIcons.plus,
                        size: AppDimensions.iconSm),
                    label: const Text('Put on the register'),
                    onPressed: () async {
                      final e = await ModuleEpisodeDialog.show(context,
                          module: module,
                          patientId: patient.id,
                          encounterId: encounter.id);
                      if (e == null) return;
                      await _guard(() => ctrl.patientRepo.addModuleEpisode(e),
                          'Not put on the register');
                    },
                  ),
                ]),
              ],
            ] else ...[
              _EpisodeFacts(episode: episode),
              if (canWrite) ...[
                const SizedBox(height: AppSpacing.sm),
                Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.xs,
                  children: [
                    OutlinedButton.icon(
                      key: const Key('module-register-edit'),
                      icon: const Icon(LucideIcons.squarePen,
                          size: AppDimensions.iconSm),
                      label: const Text('Update'),
                      onPressed: () async {
                        final e = await ModuleEpisodeDialog.show(context,
                            module: module,
                            patientId: patient.id,
                            encounterId: encounter.id,
                            existing: episode);
                        if (e == null) return;
                        await _guard(
                            () => ctrl.patientRepo.updateModuleEpisode(e),
                            'Register entry not saved');
                      },
                    ),
                    OutlinedButton.icon(
                      key: const Key('module-register-end'),
                      icon: const Icon(LucideIcons.circleStop,
                          size: AppDimensions.iconSm),
                      label: const Text('Take off the register'),
                      onPressed: () async {
                        final e = await ModuleEpisodeEndDialog.show(
                            context, episode);
                        if (e == null) return;
                        await _guard(
                            () => ctrl.patientRepo.updateModuleEpisode(e),
                            'Register entry not ended');
                      },
                    ),
                  ],
                ),
              ],
            ],
          ],
        );
      }),
    );
  }
}

class _EpisodeFacts extends StatelessWidget {
  final ModuleEpisode episode;

  const _EpisodeFacts({required this.episode});

  @override
  Widget build(BuildContext context) {
    final overdue = episode.isOverdue(DateTime.now());
    Widget fact(String label, String value, {Color? color}) => Padding(
          padding: const EdgeInsets.only(bottom: AppSpacing.xs),
          child: Text.rich(TextSpan(children: [
            TextSpan(text: '$label: ', style: context.text.caption),
            TextSpan(
              text: value,
              style: context.text.body.copyWith(color: color),
            ),
          ])),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (episode.phase != null) fact('Phase', episode.phase!),
        fact(
          'Next due',
          episode.nextDue == null
              ? 'Not booked'
              : '${_day.format(episode.nextDue!)}${overdue ? ' (overdue)' : ''}',
          color: overdue ? context.colors.dangerStrong : null,
        ),
        fact(
          'Coordinator',
          episode.coordinatorId == null
              ? 'Nobody named'
              : coordinatorName(episode.coordinatorId!),
        ),
        if (episode.enrolledFor?.isNotEmpty ?? false)
          fact('Enrolled for', episode.enrolledFor!),
        fact('On the register since', _day.format(episode.createdAt)),
        if (episode.notes?.isNotEmpty ?? false) fact('Notes', episode.notes!),
      ],
    );
  }
}

/// Puts a patient on a module's register, or updates their entry: phase,
/// next due date, status (active or paused) and notes.
class ModuleEpisodeDialog extends StatefulWidget {
  final ClinicalModule module;
  final String patientId;
  final String encounterId;
  final ModuleEpisode? existing;

  const ModuleEpisodeDialog({
    super.key,
    required this.module,
    required this.patientId,
    required this.encounterId,
    this.existing,
  });

  static Future<ModuleEpisode?> show(
    BuildContext context, {
    required ClinicalModule module,
    required String patientId,
    required String encounterId,
    ModuleEpisode? existing,
  }) =>
      showAppDialog<ModuleEpisode>(
        context: context,
        barrierDismissible: false,
        builder: (_) => ModuleEpisodeDialog(
          module: module,
          patientId: patientId,
          encounterId: encounterId,
          existing: existing,
        ),
      );

  @override
  State<ModuleEpisodeDialog> createState() => _ModuleEpisodeDialogState();
}

class _ModuleEpisodeDialogState extends State<ModuleEpisodeDialog> {
  late String? _phase = widget.existing?.phase;
  late DateTime? _nextDue = widget.existing?.nextDue;
  late ModuleEpisodeStatus _status =
      widget.existing?.status ?? ModuleEpisodeStatus.active;

  /// The register's usual coordinator, for someone just being enrolled.
  late String? _coordinator = widget.existing == null
      ? widget.module.definition.registerCoordinatorId
      : widget.existing!.coordinatorId;
  late final _enrolledFor =
      TextEditingController(text: widget.existing?.enrolledFor);
  late final _notes = TextEditingController(text: widget.existing?.notes);

  bool get _editing => widget.existing != null;

  @override
  void dispose() {
    _enrolledFor.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _pickNextDue() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _nextDue ?? now.add(const Duration(days: 28)),
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 5),
    );
    if (picked != null) setState(() => _nextDue = picked);
  }

  void _save() {
    String? text(TextEditingController c) =>
        c.text.trim().isEmpty ? null : c.text.trim();
    final base = widget.existing ??
        ModuleEpisode(
          id: '',
          patientId: widget.patientId,
          module: widget.module,
          encounterId: widget.encounterId,
          createdAt: DateTime.now(),
        );
    Navigator.of(context).pop(base.copyWith(
      status: _status,
      phase: _phase,
      clearPhase: _phase == null,
      nextDue: _nextDue,
      clearNextDue: _nextDue == null,
      enrolledFor: text(_enrolledFor),
      notes: text(_notes),
      coordinatorId: _coordinator,
      clearCoordinator: _coordinator == null,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final def = widget.module.definition;
    return AppDialog(
      title: _editing
          ? 'Update the ${def.displayName} register entry'
          : 'Put on the ${def.displayName} register',
      icon: LucideIcons.listChecks,
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const Key('module-episode-save'),
          onPressed: _save,
          child: Text(_editing ? 'Save' : 'Put on the register'),
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (def.registerPhases.isNotEmpty) ...[
            OrthoChoiceGroup<String>(
              label: 'Phase',
              keyPrefix: 'module-episode-phase',
              options: def.registerPhases,
              value: _phase,
              labelOf: (p) => p,
              clearable: true,
              onChanged: (p) => setState(() => _phase = p),
            ),
            const SizedBox(height: AppSpacing.md),
          ],
          if (_editing) ...[
            OrthoChoiceGroup<ModuleEpisodeStatus>(
              label: 'Status',
              keyPrefix: 'module-episode-status',
              options: const [
                ModuleEpisodeStatus.active,
                ModuleEpisodeStatus.paused,
              ],
              value: _status,
              labelOf: (s) => s.label,
              onChanged: (s) =>
                  setState(() => _status = s ?? ModuleEpisodeStatus.active),
            ),
            const SizedBox(height: AppSpacing.md),
          ],
          CoordinatorField(
            value: _coordinator,
            onChanged: (v) => setState(() => _coordinator = v),
            helper: 'Who follows this patient up: an overdue review is theirs.',
          ),
          const SizedBox(height: AppSpacing.md),
          Text('Next due', style: context.text.label),
          const SizedBox(height: AppSpacing.xs),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              OutlinedButton.icon(
                key: const Key('module-episode-next-due'),
                icon: const Icon(LucideIcons.calendar,
                    size: AppDimensions.iconSm),
                label: Text(_nextDue == null
                    ? 'Pick a date'
                    : _day.format(_nextDue!)),
                onPressed: _pickNextDue,
              ),
              if (_nextDue != null)
                TextButton(
                  onPressed: () => setState(() => _nextDue = null),
                  child: const Text('Clear'),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          TextField(
            key: const Key('module-episode-enrolled-for'),
            controller: _enrolledFor,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
              labelText: 'Enrolled for',
              hintText: 'e.g. Type 2 diabetes, HbA1c 9.4%',
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          TextField(
            controller: _notes,
            textCapitalization: TextCapitalization.sentences,
            minLines: 1,
            maxLines: 4,
            decoration: const InputDecoration(labelText: 'Notes'),
          ),
        ],
      ),
    );
  }
}

/// Takes a patient off a module's register: closed or lost to follow-up,
/// always with a reason, and the outcome if there is one.
class ModuleEpisodeEndDialog extends StatefulWidget {
  final ModuleEpisode episode;

  const ModuleEpisodeEndDialog({super.key, required this.episode});

  static Future<ModuleEpisode?> show(
          BuildContext context, ModuleEpisode episode) =>
      showAppDialog<ModuleEpisode>(
        context: context,
        barrierDismissible: false,
        builder: (_) => ModuleEpisodeEndDialog(episode: episode),
      );

  @override
  State<ModuleEpisodeEndDialog> createState() =>
      _ModuleEpisodeEndDialogState();
}

class _ModuleEpisodeEndDialogState extends State<ModuleEpisodeEndDialog> {
  ModuleEpisodeStatus _status = ModuleEpisodeStatus.closed;
  final _reason = TextEditingController();
  final _outcome = TextEditingController();

  @override
  void dispose() {
    _reason.dispose();
    _outcome.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reason = _reason.text.trim();
    return AppDialog(
      title: 'Take off the register?',
      icon: LucideIcons.circleStop,
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Keep'),
        ),
        FilledButton(
          key: const Key('module-episode-end'),
          onPressed: reason.isEmpty
              ? null
              : () => Navigator.of(context).pop(widget.episode.copyWith(
                    status: _status,
                    closureReason: reason,
                    outcome: _outcome.text.trim().isEmpty
                        ? null
                        : _outcome.text.trim(),
                  )),
          child: const Text('Take off'),
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          OrthoChoiceGroup<ModuleEpisodeStatus>(
            label: 'Why the entry ends',
            keyPrefix: 'module-episode-end-status',
            options: const [
              ModuleEpisodeStatus.closed,
              ModuleEpisodeStatus.lostToFollowUp,
            ],
            value: _status,
            labelOf: (s) => s.label,
            onChanged: (s) =>
                setState(() => _status = s ?? ModuleEpisodeStatus.closed),
          ),
          const SizedBox(height: AppSpacing.md),
          TextField(
            key: const Key('module-episode-end-reason'),
            controller: _reason,
            autofocus: true,
            textCapitalization: TextCapitalization.sentences,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              labelText: 'Reason',
              hintText: 'e.g. Wound healed; moved to another district',
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          TextField(
            controller: _outcome,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(labelText: 'Outcome (optional)'),
          ),
        ],
      ),
    );
  }
}
