import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../../app/routes/app_links.dart';
import '../../../../../data/models/app_permissions.dart';
import '../../../../../data/models/clinical_service.dart';
import '../../../../../data/models/medication_models.dart';
import '../../../../../data/models/patient_history.dart';
import '../../../../../data/services/database_service.dart';
import '../../../../../data/services/live_feeds.dart';
import '../../../../design_system/design_system.dart';
import '../../../auth/controllers/auth_controller.dart';
import 'history_dialogs.dart';

/// The medicines a patient takes at home, still taken.
List<PatientHistoryEntry> homeMedicines(Iterable<PatientHistoryEntry> entries) => entries
    .where((e) => e.section == HistorySection.medications && e.status == HistoryEntryStatus.active)
    .toList()
  ..sort((a, b) => a.summary.toLowerCase().compareTo(b.summary.toLowerCase()));

/// Whether [orders] on the visit carry [medicine] on: a live order whose
/// name and the home medicine's share their first word.
bool orderedHere(String medicine, Iterable<MedicationOrder> orders) {
  final word = medicine.trim().toLowerCase().split(RegExp(r'\s+')).first;
  if (word.isEmpty) return false;
  return orders.any((o) => o.isLive && o.medicationName.toLowerCase().split(RegExp(r'\s+')).first == word);
}

bool _canReconcile() =>
    !Get.isRegistered<AuthController>() || Get.find<AuthController>().canAny([AppPermissions.updatePatientHistory]);

/// Goes through the patient's home medicines with them, at admission or for
/// discharge, and records each decision (20261229200000).
Future<void> showMedicationReconciliation(
  BuildContext context, {
  required String patientId,
  required String encounterId,
  required ReconciliationKind kind,
  MedicationReconciliation? admission,
}) =>
    showAppDialog<void>(
      context: context,
      builder: (_) => _ReconcileDialog(patientId: patientId, encounterId: encounterId, kind: kind, admission: admission),
    );

class _ReconcileDialog extends StatefulWidget {
  const _ReconcileDialog({required this.patientId, required this.encounterId, required this.kind, this.admission});

  final String patientId;
  final String encounterId;
  final ReconciliationKind kind;

  /// What was decided at admission, shown beside each medicine at discharge.
  final MedicationReconciliation? admission;

  @override
  State<_ReconcileDialog> createState() => _ReconcileDialogState();
}

class _ReconcileDialogState extends State<_ReconcileDialog> {
  late final DatabaseService _db = Get.find<DatabaseService>();
  late final Stream<List<PatientHistoryEntry>> _entries =
      LiveFeeds.stream('History entries', () => _db.getPatientHistoryEntriesStream(widget.patientId));
  late final Stream<List<MedicationOrder>> _orders =
      LiveFeeds.stream('Medication orders', () => _db.getMedicationOrdersForEncounterStream(widget.encounterId));
  final Map<String, ReconciliationDecision> _decided = {};
  final Map<String, TextEditingController> _notes = {};
  final _note = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    for (final c in [..._notes.values, _note]) {
      c.dispose();
    }
    super.dispose();
  }

  TextEditingController _noteFor(String id) => _notes.putIfAbsent(id, TextEditingController.new);

  Future<void> _addMedicine() async {
    final entry = await showHistoryEntryDialog(context, patientId: widget.patientId, section: HistorySection.medications);
    if (entry == null) return;
    try {
      await _db.savePatientHistoryEntry(entry, encounterId: widget.encounterId);
    } catch (e) {
      AppToast.error('Not saved', '$e'.replaceFirst('Bad state: ', ''));
    }
  }

  Future<void> _save(List<PatientHistoryEntry> meds) async {
    setState(() => _busy = true);
    try {
      await _db.recordMedicationReconciliation(
        widget.encounterId,
        widget.kind,
        [
          for (final m in meds)
            ReconciledMedicine(
              entryId: m.id,
              medicine: m.summary,
              decision: _decided[m.id]!,
              note: _noteFor(m.id).text.trim().isEmpty ? null : _noteFor(m.id).text.trim(),
            ),
        ],
        note: _note.text.trim().isEmpty ? null : _note.text.trim(),
      );
      AppToast.success(
        'Medicines reconciled',
        meds.isEmpty ? 'No home medicines.' : '${meds.length} home medicine${meds.length == 1 ? '' : 's'} decided.',
      );
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      AppToast.error('Not saved', '$e'.replaceFirst('Bad state: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<PatientHistoryEntry>>(
      stream: _entries,
      builder: (context, snap) {
        final meds = homeMedicines(snap.data ?? const []);
        final complete = meds.every((m) => _decided.containsKey(m.id));
        return AppDialog(
          title: 'Home medicines · ${widget.kind.label.toLowerCase()}',
          subtitle: widget.kind == ReconciliationKind.admission
              ? 'For each medicine taken at home: carry it on here, hold it while in hospital, or stop it.'
              : 'For each home medicine: take it again after discharge, or stop it.',
          icon: LucideIcons.pill,
          maxWidth: AppDimensions.dialogLarge,
          actions: [
            TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
            FilledButton(
              key: const Key('reconcile-save'),
              onPressed: !snap.hasData || !complete || _busy ? null : () => _save(meds),
              child: Text(meds.isEmpty ? 'Takes no home medicines' : 'Save decisions'),
            ),
          ],
          child: StreamBuilder<List<MedicationOrder>>(
            stream: _orders,
            builder: (context, orderSnap) => Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!snap.hasData)
                  const AppLoadingState()
                else if (meds.isEmpty)
                  Text('No home medicines recorded. Add any the patient takes.', style: context.text.bodySmall)
                else
                  for (final m in meds) _medicineRow(context, m, orderSnap.data ?? const []),
                const SizedBox(height: AppSpacing.sm),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: OutlinedButton.icon(
                    key: const Key('reconcile-add-medicine'),
                    onPressed: _busy ? null : _addMedicine,
                    icon: const Icon(LucideIcons.plus, size: AppDimensions.iconSm),
                    label: const Text('Add a home medicine'),
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                TextField(
                  controller: _note,
                  minLines: 1,
                  maxLines: 3,
                  decoration: const InputDecoration(labelText: 'Note (optional)'),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _medicineRow(BuildContext context, PatientHistoryEntry m, List<MedicationOrder> orders) {
    final colors = context.colors;
    final detail = [
      for (final k in ['dose', 'route', 'frequency', 'indication']) ?m.detail(k),
    ].join(' · ');
    final atAdmission = widget.admission?.decisions.firstWhereOrNull((d) => d.entryId == m.id);
    final decided = _decided[m.id];
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.md),
      child: AppInset(
        key: Key('reconcile-row-${m.id}'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(m.summary, style: context.text.clinicalValue),
            if (detail.isNotEmpty) Text(detail, style: context.text.bodySmall),
            Wrap(
              spacing: AppSpacing.xsPlus,
              runSpacing: AppSpacing.xxs,
              children: [
                if (atAdmission != null)
                  AppBadge.neutral(context, 'At admission: ${atAdmission.decision.label.toLowerCase()}'),
                if (orderedHere(m.summary, orders)) AppBadge(label: 'Ordered here', color: colors.accent),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            Wrap(
              spacing: AppSpacing.xsPlus,
              runSpacing: AppSpacing.xsPlus,
              children: [
                for (final d in widget.kind.decisions)
                  ChoiceChip(
                    key: Key('reconcile-${m.id}-${d.wire}'),
                    label: Text(d.label),
                    selected: decided == d,
                    onSelected: (_) => setState(() => _decided[m.id] = d),
                  ),
              ],
            ),
            if (decided == ReconciliationDecision.stop) ...[
              const SizedBox(height: AppSpacing.sm),
              TextField(
                key: Key('reconcile-note-${m.id}'),
                controller: _noteFor(m.id),
                decoration: const InputDecoration(labelText: 'Why stopped (optional)'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// The admission's home medicines on its Overview: whether they were
/// reconciled at admission and for discharge, what was decided, and any
/// carried on that has no order here yet.
class MedicationReconciliationCard extends StatefulWidget {
  const MedicationReconciliationCard({super.key, required this.patientId, required this.encounter});

  final String patientId;
  final ClinicalService encounter;

  @override
  State<MedicationReconciliationCard> createState() => _MedicationReconciliationCardState();
}

class _MedicationReconciliationCardState extends State<MedicationReconciliationCard> {
  late final DatabaseService _db = Get.find<DatabaseService>();
  late final Stream<List<MedicationReconciliation>> _recs = LiveFeeds.stream(
      'Medicine reconciliation', () => _db.getMedicationReconciliationsStream(widget.encounter.id));
  late final Stream<List<PatientHistoryEntry>> _entries =
      LiveFeeds.stream('History entries', () => _db.getPatientHistoryEntriesStream(widget.patientId));
  late final Stream<List<MedicationOrder>> _orders =
      LiveFeeds.stream('Medication orders', () => _db.getMedicationOrdersForEncounterStream(widget.encounter.id));

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final canAct = _canReconcile() && !widget.encounter.isClosed;
    return StreamBuilder<List<MedicationReconciliation>>(
      stream: _recs,
      builder: (context, recSnap) => StreamBuilder<List<PatientHistoryEntry>>(
        stream: _entries,
        builder: (context, entrySnap) => StreamBuilder<List<MedicationOrder>>(
          stream: _orders,
          builder: (context, orderSnap) {
            final recs = recSnap.data ?? const <MedicationReconciliation>[];
            final admission = MedicationReconciliation.latest(recs, ReconciliationKind.admission);
            final discharge = MedicationReconciliation.latest(recs, ReconciliationKind.discharge);
            final meds = homeMedicines(entrySnap.data ?? const []);
            final orders = orderSnap.data ?? const <MedicationOrder>[];
            final toOrder = [
              for (final d in admission?.decisions ?? const <ReconciledMedicine>[])
                if (d.decision == ReconciliationDecision.continueHere && !orderedHere(d.medicine, orders)) d.medicine,
            ];
            final loading = !recSnap.hasData || !entrySnap.hasData;
            return AppCard(
              key: const Key('medication-reconciliation-card'),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AppSectionHeader(
                    title: 'Home medicines',
                    icon: LucideIcons.pill,
                    tintTitle: false,
                    subtitle: 'Reconciled at admission and for discharge',
                    trailing: loading
                        ? null
                        : admission == null
                            ? AppBadge(label: 'Not reconciled', color: colors.warningStrong)
                            : AppBadge(label: 'Reconciled', color: colors.successStrong),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  if (loading)
                    const AppLoadingState()
                  else ...[
                    _Stamp(kind: ReconciliationKind.admission, rec: admission),
                    if (admission != null)
                      for (final d in admission.decisions)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: AppSpacing.xxs),
                          child: Wrap(
                            spacing: AppSpacing.sm,
                            runSpacing: AppSpacing.xxs,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(d.medicine, style: context.text.clinicalValue),
                              AppBadge(label: d.decision.label, color: _decisionColor(context, d.decision)),
                              if (d.note != null) Text(d.note!, style: context.text.bodySmall),
                            ],
                          ),
                        ),
                    if (admission == null && meds.isNotEmpty)
                      Text('Taken at home: ${meds.map((m) => m.summary).join(', ')}', style: context.text.bodySmall),
                    if (toOrder.isNotEmpty) ...[
                      const SizedBox(height: AppSpacing.sm),
                      Text(
                        'Carried on but not ordered here yet: ${toOrder.join(', ')}',
                        key: const Key('reconcile-to-order'),
                        style: context.text.bodySmall.copyWith(color: colors.warningStrong),
                      ),
                    ],
                    const SizedBox(height: AppSpacing.sm),
                    _Stamp(kind: ReconciliationKind.discharge, rec: discharge),
                    if (canAct) ...[
                      const SizedBox(height: AppSpacing.md),
                      Wrap(
                        spacing: AppSpacing.sm,
                        runSpacing: AppSpacing.sm,
                        children: [
                          FilledButton.tonalIcon(
                            key: const Key('reconcile-admission'),
                            onPressed: () => showMedicationReconciliation(
                              context,
                              patientId: widget.patientId,
                              encounterId: widget.encounter.id,
                              kind: ReconciliationKind.admission,
                            ),
                            icon: const Icon(LucideIcons.listChecks, size: AppDimensions.iconSm),
                            label: Text(admission == null ? 'Reconcile at admission' : 'Reconcile again'),
                          ),
                          if (admission != null)
                            OutlinedButton.icon(
                              key: const Key('reconcile-discharge'),
                              onPressed: () => showMedicationReconciliation(
                                context,
                                patientId: widget.patientId,
                                encounterId: widget.encounter.id,
                                kind: ReconciliationKind.discharge,
                                admission: admission,
                              ),
                              icon: const Icon(LucideIcons.doorOpen, size: AppDimensions.iconSm),
                              label: const Text('Reconcile for discharge'),
                            ),
                          if (toOrder.isNotEmpty)
                            TextButton.icon(
                              onPressed: () => context.go(
                                  AppLinks.encounter(widget.encounter.id, tab: EncounterTab.medications)),
                              icon: const Icon(LucideIcons.pill, size: AppDimensions.iconSm),
                              label: const Text('Go to Medications'),
                            ),
                        ],
                      ),
                    ],
                  ],
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

Color _decisionColor(BuildContext context, ReconciliationDecision d) => switch (d) {
      ReconciliationDecision.continueHere || ReconciliationDecision.resume => context.colors.successStrong,
      ReconciliationDecision.hold => context.colors.warningStrong,
      ReconciliationDecision.stop => context.colors.dangerStrong,
    };

class _Stamp extends StatelessWidget {
  const _Stamp({required this.kind, required this.rec});

  final ReconciliationKind kind;
  final MedicationReconciliation? rec;

  @override
  Widget build(BuildContext context) {
    final r = rec;
    final text = r == null
        ? '${kind.label}: not done'
        : '${kind.label}: ${DateFormat('d MMM yyyy, HH:mm').format(r.completedAt)}'
            '${r.completedByName == null ? '' : ' by ${r.completedByName}'}'
            '${r.decisions.isEmpty ? ' · no home medicines' : ''}';
    return Text(
      text,
      key: Key('reconcile-stamp-${kind.wire}'),
      style: context.text.caption.copyWith(color: r == null ? context.colors.warningStrong : null),
    );
  }
}

/// In the discharge dialog: home medicines not yet reconciled for discharge.
/// A reminder; the discharge does not wait on it.
class MedicationReconciliationPrompt extends StatefulWidget {
  const MedicationReconciliationPrompt({super.key, required this.patientId, required this.encounterId});

  final String patientId;
  final String encounterId;

  @override
  State<MedicationReconciliationPrompt> createState() => _MedicationReconciliationPromptState();
}

class _MedicationReconciliationPromptState extends State<MedicationReconciliationPrompt> {
  late final DatabaseService _db = Get.find<DatabaseService>();
  late final Stream<List<MedicationReconciliation>> _recs =
      LiveFeeds.stream('Medicine reconciliation', () => _db.getMedicationReconciliationsStream(widget.encounterId));
  late final Stream<List<PatientHistoryEntry>> _entries =
      LiveFeeds.stream('History entries', () => _db.getPatientHistoryEntriesStream(widget.patientId));

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<MedicationReconciliation>>(
      stream: _recs,
      builder: (context, recSnap) => StreamBuilder<List<PatientHistoryEntry>>(
        stream: _entries,
        builder: (context, entrySnap) {
          if (!recSnap.hasData || !entrySnap.hasData) return const SizedBox.shrink();
          final recs = recSnap.data!;
          final meds = homeMedicines(entrySnap.data!);
          if (meds.isEmpty || MedicationReconciliation.latest(recs, ReconciliationKind.discharge) != null) {
            return const SizedBox.shrink();
          }
          final admission = MedicationReconciliation.latest(recs, ReconciliationKind.admission);
          final colors = context.colors;
          return Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.lg),
            child: AppCard(
              key: const Key('reconcile-discharge-prompt'),
              color: AppColors.tint(colors.warningStrong),
              borderColor: AppColors.tintBorder(colors.warningStrong),
              padding: AppInsets.cardDense,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Home medicines not reconciled for discharge', style: context.text.cardTitle),
                  Text(
                    meds.map((m) {
                      final at = admission?.decisions.firstWhereOrNull((d) => d.entryId == m.id);
                      return at == null ? m.summary : '${m.summary} (${at.decision.label.toLowerCase()})';
                    }).join(', '),
                    style: context.text.bodySmall,
                  ),
                  if (_canReconcile()) ...[
                    const SizedBox(height: AppSpacing.sm),
                    OutlinedButton.icon(
                      key: const Key('reconcile-discharge-prompt-open'),
                      onPressed: () => showMedicationReconciliation(
                        context,
                        patientId: widget.patientId,
                        encounterId: widget.encounterId,
                        kind: ReconciliationKind.discharge,
                        admission: admission,
                      ),
                      icon: const Icon(LucideIcons.listChecks, size: AppDimensions.iconSm),
                      label: const Text('Reconcile'),
                    ),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
