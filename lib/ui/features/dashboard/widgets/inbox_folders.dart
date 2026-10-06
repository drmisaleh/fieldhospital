import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../app/routes/app_links.dart';
import '../../../../data/models/app_permissions.dart';
import '../../../../data/models/clinical_entry.dart';
import '../../../../data/models/clinical_service.dart';
import '../../../../data/models/patient.dart';
import '../../../../data/services/database_service.dart';
import '../../../design_system/design_system.dart';
import '../../auth/controllers/auth_controller.dart';
import '../../patient/widgets/opd/opd_visit_actions.dart';

// The inbox's other folders, beside the results to review: Epic's "My Open
// Charts" and "Cosign". A visit is not finished until it is signed off, and
// a note that needs a second signature not until it has one; both used to be
// found only by opening each chart.

/// The outpatient visits [userId] is attending that have arrived and are not
/// signed off: still waiting, ready, or in consultation. Oldest first, so a
/// visit left open from an earlier day leads.
List<ClinicalService> myOpenVisits(Iterable<ClinicalService> encounters, String? userId) {
  if (userId == null) return const [];
  const open = {OpdVisitState.waiting, OpdVisitState.ready, OpdVisitState.inConsultation};
  return encounters
      .where((e) => e.type == ServiceType.opd && e.attendingId == userId && open.contains(e.opdState))
      .toList()
    ..sort((a, b) => a.timestamp.compareTo(b.timestamp));
}

/// The visits still open, each saying how long and opening to the visit.
class OpenVisitsFolder extends StatelessWidget {
  final List<ClinicalService> visits;
  final Map<String, Patient> patients;

  /// Today, for "left open from an earlier day".
  final DateTime now;

  const OpenVisitsFolder({
    super.key,
    required this.visits,
    required this.patients,
    required this.now,
  });

  @override
  Widget build(BuildContext context) {
    if (visits.isEmpty) {
      return AppEmptyState.card(
        icon: LucideIcons.clipboardCheck,
        title: 'No Open Visits',
        message: 'Every outpatient visit you are attending is signed off.',
      );
    }
    final today = DateUtils.dateOnly(now);
    final earlier = visits.where((v) => DateUtils.dateOnly(v.timestamp).isBefore(today)).length;
    return AppCard(
      key: const Key('inbox-open-visits'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const AppSectionHeader(
            title: 'Open Visits',
            icon: LucideIcons.clipboardList,
            tintTitle: false,
          ),
          if (earlier > 0) ...[
            const SizedBox(height: AppSpacing.xs),
            Wrap(
              children: [
                AppBadge(
                  label: '$earlier from an earlier day',
                  color: context.colors.dangerStrong,
                ),
              ],
            ),
          ],
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Visits you are attending that have not been signed off. Sign each off, '
            'escalate it, or close it as opened in error.',
            style: context.text.caption,
          ),
          const SizedBox(height: AppSpacing.md),
          for (final (i, v) in visits.indexed) ...[
            if (i > 0) const SizedBox(height: AppSpacing.sm),
            _OpenVisitRow(
              visit: v,
              patient: patients[v.patientId],
              earlierDay: DateUtils.dateOnly(v.timestamp).isBefore(today),
            ),
          ],
        ],
      ),
    );
  }
}

class _OpenVisitRow extends StatelessWidget {
  final ClinicalService visit;
  final Patient? patient;
  final bool earlierDay;

  const _OpenVisitRow({required this.visit, required this.patient, required this.earlierDay});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return AppCard(
      key: Key('inbox-open-visit-${visit.id}'),
      padding: AppInsets.cardDense,
      color: colors.inset,
      onTap: () => context.go(AppLinks.encounter(visit.id)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(patient?.name ?? 'Unknown Patient', style: context.text.cardTitle),
              OpdVisitStateBadge(state: visit.opdState),
              if (visit.clinicName?.isNotEmpty == true)
                AppBadge(label: visit.clinicName!, color: colors.accent, icon: LucideIcons.stethoscope),
              if (earlierDay)
                AppBadge(
                  label: 'Open since ${DateFormat('EEE d MMM').format(visit.timestamp)}',
                  color: colors.dangerStrong,
                  icon: LucideIcons.clock,
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(opdVisitTimeLine(visit), style: context.text.caption),
        ],
      ),
    );
  }
}

/// Signed notes waiting for a second signature, each cosigned where it is
/// listed or opened in its chart. Loaded on opening, and again after each
/// cosign or on Refresh: the queue is a view, which the database does not
/// stream.
class CosignFolder extends StatefulWidget {
  final Map<String, Patient> patients;

  /// Shown the count once loaded, for the folder's tab.
  final ValueChanged<int>? onCount;

  const CosignFolder({super.key, required this.patients, this.onCount});

  @override
  State<CosignFolder> createState() => _CosignFolderState();
}

class _CosignFolderState extends State<CosignFolder> {
  late Future<List<NoteAwaitingCosign>> _queue = _load();
  final Set<String> _busy = {};

  Future<List<NoteAwaitingCosign>> _load() async {
    final queue = await Get.find<DatabaseService>().getNotesAwaitingCosign();
    widget.onCount?.call(queue.length);
    return queue;
  }

  void _refresh() => setState(() => _queue = _load());

  Future<void> _cosign(NoteAwaitingCosign note) async {
    setState(() => _busy.add(note.id));
    try {
      await Get.find<DatabaseService>().cosignClinicalNote(note.id);
      AppToast.success('Note cosigned', '${note.typeName} by ${note.authorName}');
      if (mounted) _refresh();
    } catch (e) {
      AppToast.error('Not cosigned', '$e'.replaceFirst('Bad state: ', ''));
    } finally {
      if (mounted) setState(() => _busy.remove(note.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = Get.isRegistered<AuthController>() ? Get.find<AuthController>() : null;
    final canCosign = auth?.can(AppPermissions.cosignClinicalNote) ?? false;
    final me = auth?.user.value?.uid;
    return FutureBuilder<List<NoteAwaitingCosign>>(
      future: _queue,
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const AppLoadingState(message: 'Loading the notes to cosign');
        }
        if (snap.hasError) {
          return AppErrorState(
            title: 'Could not load the notes to cosign',
            message: '${snap.error}'.replaceFirst('Bad state: ', ''),
            onRetry: _refresh,
          );
        }
        final queue = snap.data ?? const [];
        if (queue.isEmpty) {
          return AppEmptyState.card(
            icon: LucideIcons.badgeCheck,
            title: 'Nothing to Cosign',
            message: 'No signed note is waiting for a second signature.',
          );
        }
        return AppCard(
          key: const Key('inbox-cosign'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const AppSectionHeader(
                title: 'Notes to Cosign',
                icon: LucideIcons.penLine,
                tintTitle: false,
              ),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton.icon(
                  onPressed: _refresh,
                  style: AppButtonStyles.dense(),
                  icon: const Icon(LucideIcons.refreshCw, size: AppDimensions.iconXs),
                  label: const Text('Refresh'),
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              for (final (i, n) in queue.indexed) ...[
                if (i > 0) const SizedBox(height: AppSpacing.sm),
                AppCard(
                  key: Key('inbox-cosign-${n.id}'),
                  padding: AppInsets.cardDense,
                  color: context.colors.inset,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: AppSpacing.sm,
                        runSpacing: AppSpacing.xs,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(widget.patients[n.patientId]?.name ?? 'Patient', style: context.text.cardTitle),
                          AppBadge.neutral(context, n.typeName),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        'Signed ${DateFormat('EEE d MMM, HH:mm').format(n.signedAt)} '
                        'by ${n.signedBy ?? n.authorName}',
                        style: context.text.caption,
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      Wrap(
                        spacing: AppSpacing.sm,
                        runSpacing: AppSpacing.xs,
                        children: [
                          OutlinedButton(
                            onPressed: () => context.go(
                              AppLinks.encounter(n.encounterId, tab: EncounterTab.notes),
                            ),
                            child: const Text('Read Note'),
                          ),
                          // A second signature is somebody else's.
                          if (canCosign && n.signedById != me)
                            FilledButton(
                              key: Key('inbox-cosign-button-${n.id}'),
                              onPressed: _busy.contains(n.id) ? null : () => _cosign(n),
                              child: const Text('Cosign'),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}
