import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../../data/models/app_permissions.dart';
import '../../../../../data/models/checkpoint_form.dart';
import '../../../../../data/models/clinical_module.dart';
import '../../../../../data/models/clinical_action_models.dart';
import '../../../../../data/models/clinical_service.dart';
import '../../../../../data/services/database_service.dart';
import 'package:icrc_fieldhospital/data/services/live_feeds.dart';
import '../../../../design_system/design_system.dart';
import '../../../auth/controllers/auth_controller.dart';
import '../../../workspace/widgets/patient_scope.dart';
import '../../controllers/patient_controller.dart';
import 'checkpoint_form_fill_dialog.dart';

/// Opens [form] to fill in: a new response, a draft to continue, or a
/// signed one to amend. [due] says what it is for when it fell due.
typedef CheckpointFormOpener =
    void Function(
      CheckpointForm form,
      CheckpointFormResponse? response,
      CheckpointFormDue? due,
    );

/// The checkpoint forms of one encounter: those due and not yet started,
/// those filled in (each with its answers), and the forms that can still
/// be started here by hand.
///
/// Takes its lists as given: [EncounterCheckpointForms] reads them from the
/// chart's session, the catalogue, and checkpoint_forms_due.
class CheckpointFormsCard extends StatelessWidget {
  final ClinicalService encounter;

  /// The catalogue, inactive forms included: a response to a form since
  /// deactivated still opens for amendment.
  final List<CheckpointForm> forms;
  final List<CheckpointFormResponse> responses;

  /// What the encounter owes (checkpoint_forms_due).
  final List<CheckpointFormDue> due;

  /// Whether this user may fill in or amend (edit_encounter).
  final bool canFill;

  /// Shows the card with nothing filled in and nothing to fill in: on the
  /// Overview, where the card has a place of its own.
  final bool showWhenEmpty;
  final EdgeInsetsGeometry margin;
  final CheckpointFormOpener? onOpen;

  const CheckpointFormsCard({
    super.key,
    required this.encounter,
    required this.forms,
    required this.responses,
    this.due = const [],
    this.canFill = false,
    this.showWhenEmpty = false,
    this.margin = EdgeInsets.zero,
    this.onOpen,
  });

  /// Forms this encounter can start by hand: active, meant for this kind of
  /// encounter, not filled once per operation or order, not already due,
  /// and not filled in here already.
  static List<CheckpointForm> startable(
    List<CheckpointForm> forms,
    List<CheckpointFormResponse> responses,
    ClinicalService encounter, {
    List<CheckpointFormDue> due = const [],
  }) {
    final taken = {
      for (final r in responses)
        if (r.sourceType == CheckpointSourceType.encounter) r.formId,
      for (final d in due)
        if (d.sourceType == CheckpointSourceType.encounter) d.formId,
    };
    return [
      for (final f in forms)
        if (f.active &&
            !f.isPerSourceOnly &&
            !taken.contains(f.id) &&
            f.appliesTo(encounter.type, encounter.serviceLineId))
          f,
    ]..sort(CheckpointForm.compare);
  }

  @override
  Widget build(BuildContext context) {
    final mine =
        [
          for (final r in responses)
            if (r.encounterId == encounter.id) r,
        ]..sort(
          (a, b) => (a.enteredAt ?? DateTime(0)).compareTo(
            b.enteredAt ?? DateTime(0),
          ),
        );
    final toFill = [
      for (final d in due)
        if (d.responseId == null) d,
    ];
    final dueByResponse = {
      for (final d in due)
        if (d.responseId != null) d.responseId!: d,
    };
    final toStart = canFill
        ? startable(forms, mine, encounter, due: due)
        : const <CheckpointForm>[];
    if (mine.isEmpty && toFill.isEmpty && toStart.isEmpty && !showWhenEmpty) {
      return const SizedBox.shrink();
    }
    final byId = {for (final f in forms) f.id: f};
    final signed = mine.where((r) => r.isSigned).length;
    final drafts = mine.length - signed;
    final holding = due.where((d) => d.holdsDischarge).length;
    final summary = [
      if (toFill.isNotEmpty) '${toFill.length} to fill in',
      if (drafts > 0) '$drafts ${drafts == 1 ? 'draft' : 'drafts'}',
      if (signed > 0) '$signed signed',
    ];

    return Padding(
      padding: margin,
      child: AppCard(
        key: const Key('checkpoint-forms-card'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AppSectionHeader(
              title: 'Care prompts',
              icon: LucideIcons.clipboardList,
              subtitle: summary.isEmpty
                  ? 'None filled in yet'
                  : summary.join(' · '),
            ),
            if (holding > 0) ...[
              const SizedBox(height: AppSpacing.sm),
              Wrap(
                children: [
                  AppBadge(
                    key: const Key('checkpoint-holds-discharge'),
                    label: holding == 1
                        ? '1 care prompt holds discharge'
                        : '$holding care prompts hold discharge',
                    color: context.colors.warningStrong,
                    icon: LucideIcons.lock,
                  ),
                ],
              ),
            ],
            if (toFill.isNotEmpty) ...[
              Divider(height: AppSpacing.xl, color: context.colors.divider),
              Text('To fill in', style: context.text.label),
              for (final d in toFill)
                _DueTile(
                  due: d,
                  form: byId[d.formId],
                  canFill: canFill,
                  onOpen: onOpen,
                ),
            ],
            for (final r in mine) ...[
              Divider(height: AppSpacing.xl, color: context.colors.divider),
              _ResponseTile(
                response: r,
                form: byId[r.formId],
                due: dueByResponse[r.id],
                canFill: canFill,
                onOpen: onOpen,
              ),
            ],
            if (toStart.isNotEmpty) ...[
              Divider(height: AppSpacing.xl, color: context.colors.divider),
              Text('Start a care prompt', style: context.text.label),
              const SizedBox(height: AppSpacing.xs),
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.sm,
                children: [
                  for (final f in toStart)
                    OutlinedButton.icon(
                      key: Key('checkpoint-start-${f.code}'),
                      icon: const Icon(
                        LucideIcons.plus,
                        size: AppDimensions.iconSm,
                      ),
                      label: Text(f.name),
                      onPressed: onOpen == null
                          ? null
                          : () => onOpen!(f, null, null),
                    ),
                ],
              ),
            ] else if (mine.isEmpty && toFill.isEmpty) ...[
              const SizedBox(height: AppSpacing.sm),
              Text(
                'No care prompts for this encounter.',
                style: context.text.caption,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// A form due and not yet started.
class _DueTile extends StatelessWidget {
  final CheckpointFormDue due;
  final CheckpointForm? form;
  final bool canFill;
  final CheckpointFormOpener? onOpen;

  const _DueTile({
    required this.due,
    required this.form,
    required this.canFill,
    required this.onOpen,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final form = this.form;
    final open = onOpen;
    return Padding(
      key: ValueKey('checkpoint-due-${due.formCode}-${due.sourceId ?? ''}'),
      padding: const EdgeInsets.only(top: AppSpacing.sm),
      child: Wrap(
        spacing: AppSpacing.sm,
        runSpacing: AppSpacing.xs,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(due.title, style: context.text.cardTitle),
          if (due.holdsDischarge)
            AppBadge(
              label: 'Holds discharge',
              color: colors.warningStrong,
              icon: LucideIcons.lock,
            )
          else if (due.suggested)
            AppBadge.neutral(context, 'Suggested'),
          if (canFill && form != null && open != null)
            FilledButton.tonalIcon(
              key: Key(
                'checkpoint-fill-due-${due.formCode}-${due.sourceId ?? ''}',
              ),
              style: AppButtonStyles.dense(),
              icon: const Icon(LucideIcons.pencil, size: AppDimensions.iconSm),
              label: const Text('Fill in'),
              onPressed: () => open(form, null, due),
            ),
        ],
      ),
    );
  }
}

class _ResponseTile extends StatelessWidget {
  final CheckpointFormResponse response;

  /// The form as it is now; null if the catalogue no longer has it.
  final CheckpointForm? form;

  /// What it was due for, when it fell due.
  final CheckpointFormDue? due;
  final bool canFill;
  final CheckpointFormOpener? onOpen;

  const _ResponseTile({
    required this.response,
    required this.form,
    required this.due,
    required this.canFill,
    required this.onOpen,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final r = response;
    final when = r.isSigned ? r.signedAt : r.enteredAt;
    final who = r.isSigned ? r.signedByName : r.enteredByName;
    final byLine = [
      r.isSigned ? (r.isAmended ? 'Amended' : 'Signed') : 'Draft',
      if (who != null) 'by $who',
      if (when != null) CheckpointFormField.formatDateTime(when.toLocal()),
    ].join(' ');
    // Read with the fields as they were answered, so a renamed label or a
    // retired option still reads as the clinician saw it.
    final answered = [
      for (final f in r.snapshotFields)
        if (f.display(r.values[f.key]) case final shown?) (f.label, shown),
    ];
    final form = this.form;
    final open = onOpen;
    final label = due?.sourceLabel;

    return Column(
      key: ValueKey('checkpoint-response-${r.id}'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.xs,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              label == null ? r.snapshotName : '${r.snapshotName} ($label)',
              style: context.text.cardTitle,
            ),
            r.isSigned
                ? AppBadge(label: 'Signed', color: colors.successStrong)
                : AppBadge(label: 'Draft', color: colors.warningStrong),
            if (r.isAmended)
              AppBadge(label: 'Amended', color: colors.infoStrong),
            if (due?.holdsDischarge ?? false)
              AppBadge(
                label: 'Holds discharge',
                color: colors.warningStrong,
                icon: LucideIcons.lock,
              ),
          ],
        ),
        const SizedBox(height: AppSpacing.xxs),
        Text(byLine, style: context.text.caption),
        if (answered.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.sm),
          for (final (label, value) in answered)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.xs),
              child: AppDetailRow(label: label, value: value),
            ),
        ],
        if (canFill && form != null && open != null) ...[
          const SizedBox(height: AppSpacing.xs),
          Wrap(
            children: [
              TextButton.icon(
                key: Key('checkpoint-open-${r.id}'),
                style: AppButtonStyles.dense(),
                icon: const Icon(
                  LucideIcons.pencil,
                  size: AppDimensions.iconSm,
                ),
                label: Text(r.isSigned ? 'Amend' : 'Continue'),
                onPressed: () => open(form, r, due),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

/// [CheckpointFormsCard] for the chart: this encounter's responses from the
/// chart's session, the catalogue from [PatientController], what it owes
/// from checkpoint_forms_due, and the fill dialog behind its buttons.
///
/// What is owed changes when an order does (an operation completed, a
/// disposition ordered) or a response is saved, so it is asked again on
/// either.
class EncounterCheckpointForms extends StatefulWidget {
  final ClinicalService encounter;
  final bool showWhenEmpty;
  final EdgeInsetsGeometry margin;

  /// Only the forms tagged with this module - its page's share of them -
  /// or every form when null.
  final ClinicalModule? module;

  const EncounterCheckpointForms({
    super.key,
    required this.encounter,
    this.showWhenEmpty = false,
    this.margin = EdgeInsets.zero,
    this.module,
  });

  @override
  State<EncounterCheckpointForms> createState() =>
      _EncounterCheckpointFormsState();
}

class _EncounterCheckpointFormsState extends State<EncounterCheckpointForms> {
  List<CheckpointFormDue> _due = const [];
  StreamSubscription<List<ClinicalAction>>? _actionsSub;
  Worker? _responsesWorker;
  Worker? _formsWorker;
  String? _boundId;
  int _asked = 0;

  /// Collects a burst of changes into one question. Opening a chart fired
  /// the orders stream, the responses and the form catalogue at once, and
  /// each asked checkpoint_forms_due on its own: seven calls for one answer.
  Timer? _refreshSoon;

  void _scheduleRefresh() {
    _refreshSoon?.cancel();
    _refreshSoon = Timer(const Duration(milliseconds: 250), _refresh);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _bind();
  }

  @override
  void didUpdateWidget(EncounterCheckpointForms old) {
    super.didUpdateWidget(old);
    if (old.encounter.id != widget.encounter.id) _bind();
  }

  void _bind() {
    final id = widget.encounter.id;
    if (_boundId == id) return;
    _boundId = id;
    _actionsSub?.cancel();
    _responsesWorker?.dispose();
    _formsWorker?.dispose();
    _actionsSub = LiveSubscription('Orders', () => Get.find<DatabaseService>()
        .getActionsForEncounterStream(id), (_) => _scheduleRefresh());
    _responsesWorker = ever(
      PatientScope.sessionOrFocused(
        context,
      ).selectedEncounterCheckpointResponses,
      (_) => _scheduleRefresh(),
    );
    _formsWorker = ever(
      Get.find<PatientController>().checkpointForms,
      (_) => _scheduleRefresh(),
    );
    _refresh();
  }

  Future<void> _refresh() async {
    final id = widget.encounter.id;
    final ask = ++_asked;
    try {
      final due = await Get.find<PatientController>().patientRepo
          .getCheckpointFormsDue(id);
      // Only the latest question's answer, and only for this encounter.
      if (mounted && ask == _asked && id == widget.encounter.id) {
        setState(() => _due = due);
      }
    } catch (_) {
      // The card still lists what was filled in; the discharge hold is the
      // server's, and says what is missing.
    }
  }

  @override
  void dispose() {
    _refreshSoon?.cancel();
    _actionsSub?.cancel();
    _responsesWorker?.dispose();
    _formsWorker?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final session = PatientScope.sessionOrFocused(context);
    final patientCtrl = Get.find<PatientController>();
    // A closed visit is read-only (ClinicalService.isClosed).
    final canFill = !widget.encounter.isClosed &&
        Get.isRegistered<AuthController>() &&
        Get.find<AuthController>().can(AppPermissions.editEncounter);
    final module = widget.module;
    return Obx(() {
      var forms = patientCtrl.checkpointForms.toList();
      var responses = session.selectedEncounterCheckpointResponses.toList();
      var due = _due;
      if (module != null) {
        forms = [
          for (final f in forms)
            if (f.clinicalModule == module) f,
        ];
        final ids = {for (final f in forms) f.id};
        responses = [
          for (final r in responses)
            if (ids.contains(r.formId)) r,
        ];
        due = [
          for (final d in due)
            if (ids.contains(d.formId)) d,
        ];
      }
      return CheckpointFormsCard(
        encounter: widget.encounter,
        forms: forms,
        responses: responses,
        due: due,
        canFill: canFill,
        showWhenEmpty: widget.showWhenEmpty,
        margin: widget.margin,
        onOpen: (form, response, due) => CheckpointFormFillDialog.show(
          context,
          form: form,
          encounterId: widget.encounter.id,
          response: response,
          sourceType: due?.sourceType ?? CheckpointSourceType.encounter,
          sourceId: due?.sourceId,
          sourceLabel: due?.sourceLabel,
        ),
      );
    });
  }
}
