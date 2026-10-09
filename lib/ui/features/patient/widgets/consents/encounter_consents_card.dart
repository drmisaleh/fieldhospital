import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../../data/models/app_permissions.dart';
import '../../../../../data/models/clinical_action_models.dart';
import '../../../../../data/models/clinical_service.dart';
import '../../../../../data/models/consent.dart';
import '../../../../../data/models/patient.dart';
import '../../../../../data/services/database_service.dart';
import 'package:icrc_fieldhospital/data/services/live_feeds.dart';
import '../../../../../data/services/service_provider.dart';
import '../../../../../data/services/storage_service.dart';
import '../../../../design_system/design_system.dart';
import '../../../auth/controllers/auth_controller.dart';
import '../../../workspace/widgets/patient_scope.dart';
import '../../controllers/patient_controller.dart';
import 'consent_sheet_dialog.dart';

String _when(DateTime? t) =>
    t == null ? '' : DateFormat('dd MMM yyyy HH:mm').format(t.toLocal());

/// The hue and words for where a consent stands. A given consent that a
/// later withdrawal took back reads as withdrawn.
({String label, Color color, IconData icon}) consentStanding(
  BuildContext context,
  ConsentRecord r, {
  required bool withdrawn,
}) {
  final colors = context.colors;
  if (withdrawn) {
    return (
      label: 'Withdrawn',
      color: colors.dangerStrong,
      icon: LucideIcons.fileX2,
    );
  }
  return switch (r.outcome) {
    ConsentOutcome.given => (
      label: 'Given',
      color: colors.successStrong,
      icon: LucideIcons.fileCheck2,
    ),
    ConsentOutcome.refused => (
      label: 'Refused',
      color: colors.dangerStrong,
      icon: LucideIcons.ban,
    ),
    ConsentOutcome.withdrawn => (
      label: 'Withdrawal',
      color: colors.dangerStrong,
      icon: LucideIcons.undo2,
    ),
    ConsentOutcome.emergencyNoConsent => (
      label: r.awaitsCosign
          ? 'Emergency, awaiting confirmation'
          : 'Emergency, confirmed',
      color: colors.warningStrong,
      icon: LucideIcons.siren,
    ),
  };
}

/// The consents of one encounter, as recorded: given, refused, withdrawn,
/// and emergency overrides, newest first. Takes its list as given;
/// [EncounterConsents] reads it for the chart.
class ConsentsCard extends StatelessWidget {
  final List<ConsentRecord> consents;
  final bool canRecord;
  final bool showWhenEmpty;
  final EdgeInsetsGeometry margin;
  final VoidCallback? onTake;
  final void Function(ConsentRecord record)? onOpen;

  const ConsentsCard({
    super.key,
    required this.consents,
    this.canRecord = false,
    this.showWhenEmpty = false,
    this.margin = EdgeInsets.zero,
    this.onTake,
    this.onOpen,
  });

  @override
  Widget build(BuildContext context) {
    if (consents.isEmpty && !showWhenEmpty && !canRecord) {
      return const SizedBox.shrink();
    }
    final withdrawn = ConsentRecord.withdrawnIds(consents);
    var given = 0;
    var refused = 0;
    var awaiting = 0;
    for (final c in consents) {
      if (c.outcome == ConsentOutcome.given && !withdrawn.contains(c.id)) {
        given++;
      }
      if (c.outcome == ConsentOutcome.refused) refused++;
      if (c.awaitsCosign) awaiting++;
    }
    final summary = [
      if (given > 0) '$given given',
      if (refused > 0) '$refused refused',
      if (withdrawn.isNotEmpty) '${withdrawn.length} withdrawn',
      if (awaiting > 0) '$awaiting awaiting confirmation',
    ];
    final take = onTake;

    return Padding(
      padding: margin,
      child: AppCard(
        key: const Key('consents-card'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AppSectionHeader(
              title: 'Consents',
              icon: LucideIcons.fileSignature,
              subtitle: summary.isEmpty ? 'None recorded' : summary.join(' · '),
            ),
            if (canRecord && take != null) ...[
              const SizedBox(height: AppSpacing.sm),
              Wrap(
                children: [
                  FilledButton.tonalIcon(
                    key: const Key('consents-take'),
                    style: AppButtonStyles.dense(),
                    onPressed: take,
                    icon: const Icon(
                      LucideIcons.plus,
                      size: AppDimensions.iconSm,
                    ),
                    label: const Text('Take consent'),
                  ),
                ],
              ),
            ],
            if (consents.isEmpty) ...[
              const SizedBox(height: AppSpacing.sm),
              Text(
                'No consent has been recorded on this encounter.',
                style: context.text.caption,
              ),
            ],
            for (final c in consents.reversed) ...[
              Divider(height: AppSpacing.xl, color: context.colors.divider),
              _ConsentTile(
                record: c,
                withdrawn: withdrawn.contains(c.id),
                takesBack: c.withdrawsId == null
                    ? null
                    : consents.firstWhereOrNull((p) => p.id == c.withdrawsId),
                onOpen: onOpen,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ConsentTile extends StatelessWidget {
  final ConsentRecord record;
  final bool withdrawn;

  /// For a withdrawal: the consent it took back.
  final ConsentRecord? takesBack;
  final void Function(ConsentRecord record)? onOpen;

  const _ConsentTile({
    required this.record,
    required this.withdrawn,
    required this.takesBack,
    required this.onOpen,
  });

  @override
  Widget build(BuildContext context) {
    final r = record;
    final s = consentStanding(context, r, withdrawn: withdrawn);
    final byLine = [
      if (r.obtainedByName != null) 'by ${r.obtainedByName}',
      _when(r.obtainedAt),
      r.reference,
    ].where((p) => p.isNotEmpty).join(' · ');
    final how = [
      r.isEmergency ? 'No one could consent' : 'Decided by ${r.decidedBy}',
      if (r.method != null) r.method!.label.toLowerCase(),
      if (r.language != null) consentLanguageName(r.language!),
      if (r.interpreterName != null) 'interpreter ${r.interpreterName}',
    ].join(' · ');
    final open = onOpen;
    final takesBack = this.takesBack;
    return Column(
      key: ValueKey('consent-${r.id}'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.xs,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(r.heading, style: context.text.cardTitle),
            AppBadge(label: s.label, color: s.color, icon: s.icon),
            if (r.coversSeries &&
                !withdrawn &&
                r.outcome == ConsentOutcome.given)
              AppBadge.neutral(context, 'Covers repeat operations'),
          ],
        ),
        const SizedBox(height: AppSpacing.xxs),
        Text(r.procedureDescription, style: context.text.clinicalValue),
        if (takesBack != null) ...[
          const SizedBox(height: AppSpacing.xxs),
          Text(
            'Takes back ${takesBack.reference}',
            style: context.text.bodySmall,
          ),
        ],
        const SizedBox(height: AppSpacing.xxs),
        Text(how, style: context.text.bodySmall),
        Text(byLine, style: context.text.caption),
        if (open != null)
          Wrap(
            children: [
              TextButton.icon(
                key: Key('consent-open-${r.id}'),
                style: AppButtonStyles.dense(),
                onPressed: () => open(r),
                icon: const Icon(LucideIcons.eye, size: AppDimensions.iconSm),
                label: const Text('View'),
              ),
            ],
          ),
      ],
    );
  }
}

/// [ConsentsCard] for the chart: this encounter's consents from the chart's
/// session, the forms from [PatientController], and the encounter's open
/// operations and procedures to link a new consent to.
class EncounterConsents extends StatefulWidget {
  final ClinicalService encounter;

  /// The patient, when the caller has it; the chart's otherwise.
  final Patient? patient;
  final bool showWhenEmpty;
  final EdgeInsetsGeometry margin;

  const EncounterConsents({
    super.key,
    required this.encounter,
    this.patient,
    this.showWhenEmpty = false,
    this.margin = EdgeInsets.zero,
  });

  @override
  State<EncounterConsents> createState() => _EncounterConsentsState();
}

class _EncounterConsentsState extends State<EncounterConsents> {
  StreamSubscription<List<ClinicalAction>>? _actionsSub;
  List<ClinicalAction> _orders = const [];
  String? _boundId;

  /// Statuses after which nothing is left to consent to.
  static const _closed = {'cancelled', 'completed', 'discontinued', 'done'};

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _bind();
  }

  @override
  void didUpdateWidget(EncounterConsents old) {
    super.didUpdateWidget(old);
    if (old.encounter.id != widget.encounter.id) _bind();
  }

  void _bind() {
    final id = widget.encounter.id;
    if (_boundId == id) return;
    _boundId = id;
    PatientScope.sessionOrFocused(context).bindEncounterConsents(id);
    _actionsSub?.cancel();
    _actionsSub = LiveSubscription('Orders', () => Get.find<DatabaseService>()
        .getActionsForEncounterStream(id), (actions) {
          if (!mounted) return;
          setState(() {
            _orders = [
              for (final a in actions)
                if ((a.actionCategory == ActionCategory.surgery ||
                        a.actionCategory == ActionCategory.procedure) &&
                    !_closed.contains(a.status.toLowerCase()))
                  a,
            ];
          });
        });
  }

  @override
  void dispose() {
    _actionsSub?.cancel();
    super.dispose();
  }

  bool _can(String permission) =>
      Get.isRegistered<AuthController>() &&
      Get.find<AuthController>().can(permission);

  @override
  Widget build(BuildContext context) {
    final session = PatientScope.sessionOrFocused(context);
    final patientCtrl = Get.find<PatientController>();
    // A closed visit takes no new consent; an emergency consent it holds
    // is still cosigned.
    final canRecord =
        !widget.encounter.isClosed && _can(AppPermissions.recordConsent);
    final canCosign = _can(AppPermissions.cosignEmergencyConsent);
    final me = Get.isRegistered<AuthController>()
        ? Get.find<AuthController>().user.value?.uid
        : null;
    return Obx(() {
      final patient = widget.patient ?? session.selectedPatient.value;
      final consents = [
        for (final c in session.selectedEncounterConsents)
          if (c.encounterId == widget.encounter.id) c,
      ];
      final templates = patientCtrl.consentTemplates.toList();
      return ConsentsCard(
        consents: consents,
        canRecord: canRecord && patient != null,
        showWhenEmpty: widget.showWhenEmpty,
        margin: widget.margin,
        onTake: patient == null
            ? null
            : () => ConsentSheetDialog.show(
                context,
                patient: patient,
                encounter: widget.encounter,
                templates: templates,
                orders: _orders,
              ),
        onOpen: (record) => ConsentDetailDialog.show(
          context,
          record: record,
          all: consents,
          canWithdraw: canRecord && patient != null,
          canCosign: canCosign,
          currentUserId: me,
          onWithdraw: patient == null
              ? null
              : () => ConsentSheetDialog.show(
                  context,
                  patient: patient,
                  encounter: widget.encounter,
                  withdraws: record,
                ),
        ),
      );
    });
  }
}

/// One consent in full: the text as it was shown, the risks discussed, who
/// decided and how it was signed, and the signatures and photographs
/// themselves, fetched from the private bucket with the reader's session.
class ConsentDetailDialog extends StatefulWidget {
  final ConsentRecord record;

  /// The encounter's consents, to know whether this one was withdrawn.
  final List<ConsentRecord> all;
  final bool canWithdraw;
  final bool canCosign;
  final String? currentUserId;
  final VoidCallback? onWithdraw;
  final StorageService? storage;

  const ConsentDetailDialog({
    super.key,
    required this.record,
    this.all = const [],
    this.canWithdraw = false,
    this.canCosign = false,
    this.currentUserId,
    this.onWithdraw,
    this.storage,
  });

  static Future<void> show(
    BuildContext context, {
    required ConsentRecord record,
    List<ConsentRecord> all = const [],
    bool canWithdraw = false,
    bool canCosign = false,
    String? currentUserId,
    VoidCallback? onWithdraw,
  }) => showAppDialog<void>(
    context: context,
    builder: (_) => ConsentDetailDialog(
      record: record,
      all: all,
      canWithdraw: canWithdraw,
      canCosign: canCosign,
      currentUserId: currentUserId,
      onWithdraw: onWithdraw,
    ),
  );

  @override
  State<ConsentDetailDialog> createState() => _ConsentDetailDialogState();
}

class _ConsentDetailDialogState extends State<ConsentDetailDialog> {
  bool _busy = false;
  String? _error;

  StorageService get _storage {
    final given = widget.storage;
    if (given != null) return given;
    try {
      return Get.find<ServiceProvider>().storage;
    } catch (_) {
      return MockStorageService();
    }
  }

  Future<void> _cosign() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await Get.find<PatientController>().patientRepo.cosignEmergencyConsent(
        widget.record.id,
      );
      if (!mounted) return;
      Navigator.of(context).pop();
      AppToast.success('Override confirmed', widget.record.reference);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = '$e'.replaceFirst('Bad state: ', '');
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.record;
    final withdrawn = ConsentRecord.withdrawnIds(widget.all).contains(r.id);
    final s = consentStanding(context, r, withdrawn: withdrawn);
    final onWithdraw = widget.onWithdraw;
    final canWithdrawThis =
        widget.canWithdraw &&
        onWithdraw != null &&
        !withdrawn &&
        (r.outcome == ConsentOutcome.given || r.isEmergency);
    final canCosignThis =
        widget.canCosign &&
        r.awaitsCosign &&
        widget.currentUserId != null &&
        widget.currentUserId != r.obtainedById;
    final rtl = r.language == 'ar';
    final rows = <(String, String)>[
      ('Reference', r.reference),
      ('What', r.procedureDescription),
      if (r.isEmergency) ('Why it could not wait', r.emergencyReason ?? ''),
      if (!r.isEmergency) ('Decided by', r.decidedBy),
      if (r.capacityNote != null) ('Why not the patient', r.capacityNote!),
      if (r.language != null) ('Language', consentLanguageName(r.language!)),
      if (r.interpreterName != null) ('Interpreter', r.interpreterName!),
      if (r.method != null) ('Signed', r.method!.label),
      if (r.mark != null) ('Marked by', r.mark!.label),
      if (r.witnessName != null) ('Witness', r.witnessName!),
      (
        'Recorded',
        [r.obtainedByName ?? 'a clinician', _when(r.obtainedAt)].join(' · '),
      ),
      if (r.isEmergency)
        (
          'Second doctor',
          r.cosignedAt == null
              ? 'Not yet confirmed'
              : '${r.cosignedByName ?? 'Confirmed'} · ${_when(r.cosignedAt)}',
        ),
    ];

    return AppDialog(
      key: const Key('consent-detail'),
      title: r.heading,
      subtitle: s.label,
      icon: s.icon,
      color: s.color,
      maxWidth: AppDimensions.dialogLarge,
      actions: [
        if (canWithdrawThis)
          OutlinedButton(
            key: const Key('consent-withdraw'),
            style: AppButtonStyles.destructive(context),
            onPressed: _busy
                ? null
                : () {
                    Navigator.of(context).pop();
                    onWithdraw();
                  },
            child: const Text('Withdraw'),
          ),
        if (canCosignThis)
          FilledButton(
            key: const Key('consent-cosign'),
            onPressed: _busy ? null : _cosign,
            child: const Text('Confirm as second doctor'),
          ),
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (label, value) in rows)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.xs),
              child: AppDetailRow(label: label, value: value),
            ),
          if (r.shownBody != null) ...[
            const SizedBox(height: AppSpacing.md),
            Text('What the patient was told', style: context.text.label),
            const SizedBox(height: AppSpacing.xs),
            AppInset(
              child: Directionality(
                textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (r.shownTitle != null)
                      Text(r.shownTitle!, style: context.text.cardTitle),
                    const SizedBox(height: AppSpacing.sm),
                    Text(r.shownBody!, style: context.text.body),
                    if (r.shownRisks.isNotEmpty) ...[
                      const SizedBox(height: AppSpacing.md),
                      for (final risk in r.shownRisks)
                        _RiskLine(
                          risk: risk,
                          discussed: r.risksDiscussed.contains(risk),
                        ),
                    ],
                  ],
                ),
              ),
            ),
          ],
          if (r.otherRisks != null) ...[
            const SizedBox(height: AppSpacing.sm),
            AppDetailRow(label: 'Other risks discussed', value: r.otherRisks!),
          ],
          if (r.evidence.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.md),
            Text('Signatures and photographs', style: context.text.label),
            const SizedBox(height: AppSpacing.xs),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [
                for (final e in r.evidence)
                  _EvidenceImage(
                    key: ValueKey(e.path),
                    evidence: e,
                    storage: _storage,
                  ),
              ],
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: AppSpacing.md),
            Text(_error!, style: context.text.error),
          ],
        ],
      ),
    );
  }
}

/// A listed risk, ticked if it was discussed.
class _RiskLine extends StatelessWidget {
  final String risk;
  final bool discussed;

  const _RiskLine({required this.risk, required this.discussed});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.xxs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            discussed ? LucideIcons.squareCheck : LucideIcons.square,
            size: AppDimensions.iconSm,
            color: discussed ? colors.successStrong : colors.iconFaint,
            semanticLabel: discussed ? 'Discussed' : 'Not discussed',
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(child: Text(risk, style: context.text.bodySmall)),
        ],
      ),
    );
  }
}

/// One signature or photographed page, fetched once from the private bucket
/// with the reader's own session.
class _EvidenceImage extends StatefulWidget {
  final ConsentEvidence evidence;
  final StorageService storage;

  const _EvidenceImage({
    super.key,
    required this.evidence,
    required this.storage,
  });

  @override
  State<_EvidenceImage> createState() => _EvidenceImageState();
}

class _EvidenceImageState extends State<_EvidenceImage> {
  late final Future<Uint8List> _bytes = widget.storage.downloadData(
    StoredObject(
      bucket: 'consents',
      path: widget.evidence.path,
      isPublic: false,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return AppInset(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(widget.evidence.role.label, style: context.text.caption),
          const SizedBox(height: AppSpacing.xxs),
          FutureBuilder<Uint8List>(
            future: _bytes,
            builder: (context, snap) {
              if (snap.hasError) {
                return Text(
                  'Could not load this file.',
                  style: context.text.error,
                );
              }
              final bytes = snap.data;
              if (bytes == null) {
                return const SizedBox(
                  height: AppDimensions.signaturePadHeight,
                  child: Center(child: CircularProgressIndicator()),
                );
              }
              return ClipRRect(
                borderRadius: AppRadius.insetAll,
                child: Image.memory(
                  bytes,
                  height: AppDimensions.signaturePadHeight,
                  fit: BoxFit.contain,
                  errorBuilder: (_, _, _) => Icon(
                    LucideIcons.fileImage,
                    size: AppDimensions.iconHero,
                    color: colors.iconFaint,
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}
