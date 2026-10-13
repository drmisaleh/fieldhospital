import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../app/routes/app_links.dart';
import '../../../../app/theme/app_theme.dart';
import '../../../../data/models/clinical_action_models.dart';
import '../../../../data/models/clinical_action_step.dart';
import '../../../../data/models/clinical_service.dart';
import '../../../../data/models/lab_models.dart';
import '../../../../data/models/patient.dart';
import '../../../../data/services/database_service.dart';
import '../../auth/controllers/auth_controller.dart';
import '../../common/widgets/app_toast.dart';
import '../../patient/controllers/patient_controller.dart';
import '../../patient/widgets/order_row.dart';
import '../controllers/dashboard_controller.dart';
import '../../../design_system/design_system.dart' show AppPageHeader, AppTabBar, AppTabItem, AppSpacing;
import '../widgets/inbox_folders.dart';
import 'package:fieldhospital/data/services/live_feeds.dart';

/// The inbox's folders: results to sign off, visits still open, notes to
/// cosign (Epic's Results, My Open Charts and Cosign).
enum InboxFolder { results, openVisits, cosign }

/// Every result waiting for a clinician to sign it off, across patients.
///
/// Results were signed off only inside each patient's chart, so a doctor
/// covering thirty beds opened thirty charts to find the three with
/// something new. This lists them all, a card per patient with the most
/// pressing first, and signs them off where they are read.
class ResultsInboxTab extends StatefulWidget {
  const ResultsInboxTab({super.key});

  @override
  State<ResultsInboxTab> createState() => _ResultsInboxTabState();
}

class _ResultsInboxTabState extends State<ResultsInboxTab> {
  InboxFolder _folder = InboxFolder.results;
  int? _cosignCount;

  /// The lab orders whose values are streamed, and that stream. Opened again
  /// only when the set of results waiting changes.
  Set<String> _boundLabIds = const {};
  Stream<List<LabResult>> _valuesStream = Stream.value(const []);

  Stream<List<LabResult>> _valuesFor(Set<String> labIds) {
    if (labIds.length != _boundLabIds.length || !labIds.containsAll(_boundLabIds)) {
      _boundLabIds = labIds;
      _valuesStream = LiveFeeds.stream('Lab results', () => Get.find<DatabaseService>().getLabResultsForActionsStream(labIds.toList()));
    }
    return _valuesStream;
  }

  @override
  Widget build(BuildContext context) {
    final patientCtrl = Get.find<PatientController>();
    final dashCtrl = Get.find<DashboardController>();
    final auth = Get.find<AuthController>();
    return Obx(() {
      final waiting = <ClinicalAction>[
        ...patientCtrl.allLabRequests.where(awaitsResultReview),
        ...patientCtrl.allRadiologyRequests.where(awaitsResultReview),
      ];
      final patients = {for (final p in patientCtrl.patients) p.id: p};
      final encounters = {for (final e in dashCtrl.allEncounters) e.id: e};
      final uid = auth.user.value?.uid;
      final labIds = {
        for (final a in waiting)
          if (a is LabActionOrder) a.id,
      };
      final openVisits = myOpenVisits(dashCtrl.allEncounters, uid);
      return StreamBuilder<List<LabResult>>(
        stream: _valuesFor(labIds),
        builder: (context, values) => SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1100),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Every page opens with what it is, as the portals do.
                  const AppPageHeader(
                    title: 'Inbox',
                    subtitle: 'Results to review, your open visits, and notes waiting for your cosignature.',
                    icon: LucideIcons.inbox,
                  ),
                  const SizedBox(height: AppSpacing.xl),
                  AppTabBar<InboxFolder>(
                    fitContent: true,
                    items: [
                      AppTabItem(
                        value: InboxFolder.results,
                        label: 'Results (${waiting.length})',
                        icon: LucideIcons.inbox,
                      ),
                      AppTabItem(
                        value: InboxFolder.openVisits,
                        label: 'Open Visits (${openVisits.length})',
                        icon: LucideIcons.clipboardList,
                      ),
                      AppTabItem(
                        value: InboxFolder.cosign,
                        label: _cosignCount == null ? 'To Cosign' : 'To Cosign ($_cosignCount)',
                        icon: LucideIcons.penLine,
                      ),
                    ],
                    selectedValue: _folder,
                    onSelected: (f) => setState(() => _folder = f),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  switch (_folder) {
                    InboxFolder.results => ResultsInbox(
                        results: waiting,
                        labResults: values.data ?? const [],
                        patients: patients,
                        encounters: encounters,
                        currentUserId: uid,
                      ),
                    InboxFolder.openVisits => OpenVisitsFolder(
                        visits: openVisits,
                        patients: patients,
                        now: DateTime.now(),
                      ),
                    InboxFolder.cosign => CosignFolder(
                        patients: patients,
                        onCount: (n) {
                          if (mounted && n != _cosignCount) setState(() => _cosignCount = n);
                        },
                      ),
                  },
                ],
              ),
            ),
          ),
        ),
      );
    });
  }
}

/// Whether [action]'s result can be signed off unseen among others: a lab
/// whose every latest value is flagged normal. Anything abnormal, critical,
/// unflagged or an imaging report is read and signed off on its own.
bool isAllNormalResult(ClinicalAction action, Iterable<LabResult> labResults) {
  if (action is! LabActionOrder) return false;
  final values = LabResult.latestFor(action.id, labResults);
  return values.isNotEmpty && values.every((r) => r.flag == LabResultFlag.normal);
}

/// The results waiting for sign-off, a card per patient. Given its data, so
/// a test can hand it a ward without the app's controllers.
class ResultsInbox extends StatefulWidget {
  /// Results no clinician has signed off yet.
  final List<ClinicalAction> results;
  final List<LabResult> labResults;
  final Map<String, Patient> patients;
  final Map<String, ClinicalService> encounters;

  /// The viewer, for "Ordered by me".
  final String? currentUserId;

  const ResultsInbox({
    super.key,
    required this.results,
    this.labResults = const [],
    this.patients = const {},
    this.encounters = const {},
    this.currentUserId,
  });

  @override
  State<ResultsInbox> createState() => _ResultsInboxState();
}

class _ResultsInboxState extends State<ResultsInbox> {
  bool _mineOnly = false;
  bool _signingNormal = false;

  bool _critical(ClinicalAction a) => hasCriticalResult(a, widget.labResults);

  /// When the result came back: the order's completedAt, else its last change.
  DateTime _resultedAt(ClinicalAction a) => switch (a) {
        LabActionOrder o => o.completedAt ?? o.updatedAt,
        RadiologyActionOrder o => o.completedAt ?? o.updatedAt,
        _ => a.updatedAt,
      };

  Future<void> _signOffNormal(List<ClinicalAction> normal) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(normal.length == 1
            ? 'Sign off 1 normal result?'
            : 'Sign off ${normal.length} normal results?'),
        content: SizedBox(
          width: 420,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Every value in these is within its reference range.'),
                const SizedBox(height: 10),
                for (final a in normal)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text(
                      '${widget.patients[a.patientId]?.name ?? 'Patient'} - ${a.title}',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Cancel')),
          FilledButton(
            key: const Key('confirm-sign-off-normal'),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Sign off'),
          ),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    setState(() => _signingNormal = true);
    final db = Get.find<DatabaseService>();
    final failed = <String>[];
    for (final a in normal) {
      try {
        await db.reviewResult(a.id);
      } catch (e) {
        failed.add('${a.title}: ${'$e'.replaceFirst('Bad state: ', '')}');
      }
    }
    if (!mounted) return;
    setState(() => _signingNormal = false);
    final done = normal.length - failed.length;
    if (failed.isEmpty) {
      AppToast.success('Results signed off', '$done normal results signed off.',
          duration: const Duration(seconds: 2));
    } else if (done == 0) {
      AppToast.error('No results signed off', failed.join('\n'));
    } else {
      AppToast.warning('Signed off $done of ${normal.length}', 'Not signed off:\n${failed.join('\n')}');
    }
  }

  @override
  Widget build(BuildContext context) {
    final surfaces = AppSurfaces.of(context);
    final uid = widget.currentUserId;
    final mine = [
      for (final a in widget.results)
        if (uid != null && a.requestedById == uid) a,
    ];
    final shown = _mineOnly ? mine : widget.results;
    final criticalCount = shown.where(_critical).length;
    final normal = shown.where((a) => isAllNormalResult(a, widget.labResults)).toList();

    // A card per patient's encounter, the one with an unread critical value
    // first, then the one whose result has waited longest.
    final byEncounter = <String, List<ClinicalAction>>{};
    for (final a in shown) {
      (byEncounter[a.encounterId] ??= []).add(a);
    }
    int rank(List<ClinicalAction> list) => list.any(_critical) ? 0 : 1;
    DateTime oldest(List<ClinicalAction> list) =>
        list.map(_resultedAt).reduce((x, y) => x.isBefore(y) ? x : y);
    final groups = byEncounter.values.toList()
      ..sort((x, y) {
        final r = rank(x).compareTo(rank(y));
        return r != 0 ? r : oldest(x).compareTo(oldest(y));
      });

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: surfaces.card,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: surfaces.border),
          ),
          child: Wrap(
            spacing: 12,
            runSpacing: 12,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: AppTheme.action.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(LucideIcons.inbox, color: AppTheme.action, size: 22),
                  ),
                  const SizedBox(width: 12),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Results to review',
                          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
                      Text(
                        [
                          shown.length == 1 ? '1 result' : '${shown.length} results',
                          if (criticalCount > 0) '$criticalCount critical',
                        ].join(' · '),
                        key: const Key('results-inbox-summary'),
                        style: TextStyle(
                          fontSize: 12,
                          color: criticalCount > 0
                              ? LabResultFlag.criticalHigh.color
                              : surfaces.mutedText,
                          fontWeight: criticalCount > 0 ? FontWeight.bold : null,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  ChoiceChip(
                    key: const Key('results-filter-all'),
                    label: Text('All · ${widget.results.length}'),
                    selected: !_mineOnly,
                    onSelected: (_) => setState(() => _mineOnly = false),
                  ),
                  ChoiceChip(
                    key: const Key('results-filter-mine'),
                    label: Text('Ordered by me · ${mine.length}'),
                    selected: _mineOnly,
                    onSelected: (_) => setState(() => _mineOnly = true),
                  ),
                  if (normal.isNotEmpty)
                    OutlinedButton.icon(
                      key: const Key('sign-off-normal-button'),
                      onPressed: _signingNormal ? null : () => _signOffNormal(normal),
                      icon: const Icon(LucideIcons.checkCheck, size: 16),
                      label: Text('Sign off normal (${normal.length})'),
                      style: OutlinedButton.styleFrom(minimumSize: const Size(0, 40)),
                    ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        if (groups.isEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(40),
            decoration: BoxDecoration(
              color: surfaces.card,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: surfaces.border),
            ),
            child: Column(
              children: [
                Icon(LucideIcons.checkCircle2, size: 40, color: surfaces.faintIcon),
                const SizedBox(height: 10),
                Text(
                  _mineOnly
                      ? 'Nothing you ordered is waiting to be reviewed.'
                      : 'No results are waiting to be reviewed.',
                  style: TextStyle(color: surfaces.mutedText),
                ),
              ],
            ),
          )
        else
          for (final group in groups) _patientCard(context, surfaces, group),
      ],
    );
  }

  Widget _patientCard(BuildContext context, AppSurfaces surfaces, List<ClinicalAction> results) {
    final first = results.first;
    final patient = widget.patients[first.patientId];
    final encounter = widget.encounters[first.encounterId];
    final bed = encounter?.bedNumber?.trim();
    final where = [
      if (encounter != null) encounter.type.displayName,
      if (bed != null && bed.isNotEmpty) 'Bed $bed',
    ].join(' · ');
    final sorted = [...results]..sort(worklistOrder(widget.labResults));

    return Container(
      key: Key('results-patient-${first.encounterId}'),
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: surfaces.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: results.any(_critical)
              ? LabResultFlag.criticalHigh.color.withValues(alpha: 0.5)
              : surfaces.border,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
            child: Row(
              children: [
                const Icon(LucideIcons.user, size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        patient?.name ?? 'Unknown patient',
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (where.isNotEmpty)
                        Text(where, style: TextStyle(fontSize: 12, color: surfaces.mutedText)),
                    ],
                  ),
                ),
                TextButton.icon(
                  key: Key('results-open-chart-${first.encounterId}'),
                  onPressed: () => context.go(
                    AppLinks.encounter(first.encounterId, tab: EncounterTab.orders),
                  ),
                  icon: const Icon(LucideIcons.externalLink, size: 14),
                  label: const Text('Open chart'),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          for (final a in sorted) ...[
            OrderRow(
              action: a,
              patient: patient,
              encounter: encounter,
              labResults: widget.labResults,
            ),
            if (a != sorted.last) Divider(height: 1, indent: 56, color: surfaces.divider),
          ],
        ],
      ),
    );
  }
}
