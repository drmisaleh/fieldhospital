import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../../data/models/app_permissions.dart';
import '../../../../../data/models/checkpoint_form.dart';
import '../../../../../data/models/clinical_module.dart';
import '../../../../../data/models/clinical_service.dart';
import '../../../../../data/services/database_service.dart';
import 'package:fieldhospital/data/services/live_feeds.dart';
import '../../../../design_system/design_system.dart';
import '../../../auth/controllers/auth_controller.dart';
import '../../../workspace/widgets/patient_scope.dart';
import '../../controllers/patient_controller.dart';
import '../order_reason_dialog.dart';
import 'checkpoint_form_fill_dialog.dart';

/// Opens [form] to fill in: a new response, a draft to continue, or a
/// finished one to amend. [due] says what it is for when it fell due.
typedef CheckpointFormOpener =
    void Function(
      CheckpointForm form,
      CheckpointFormResponse? response,
      CheckpointFormDue? due,
    );

/// Marks a due prompt not applicable; [response] is the draft or the
/// response entered in error it replaces, if any.
typedef CheckpointFormWaiver =
    void Function(CheckpointFormDue due, CheckpointFormResponse? response);

/// Marks [response] entered in error.
typedef CheckpointResponseVoider =
    void Function(CheckpointFormResponse response);

/// The checkpoint forms of one encounter: those due and not yet started,
/// those filled in (each with its answers), and the forms that can still
/// be started here by hand.
///
/// Takes its lists as given: [EncounterCheckpointForms] reads them from the
/// chart's session, the catalogue, and checkpoint_forms_due.
///
/// A closed visit (discharged) finishes only what it still owed: a due
/// prompt is filled or marked not applicable, a draft is continued, and any
/// response may be marked entered in error; nothing is started by hand and
/// nothing finished is amended. A cancelled visit takes nothing.
class CheckpointFormsCard extends StatelessWidget {
  final ClinicalService encounter;

  /// The catalogue, inactive forms included: a response to a form since
  /// deactivated still opens for amendment.
  final List<CheckpointForm> forms;
  final List<CheckpointFormResponse> responses;

  /// What the encounter owes (checkpoint_forms_due).
  final List<CheckpointFormDue> due;

  /// Why the due list could not be read, when it could not; [onRetry]
  /// asks again.
  final String? dueError;
  final VoidCallback? onRetry;

  /// Whether this user may fill in or amend (edit_encounter).
  final bool canFill;

  /// Shows the card with nothing filled in and nothing to fill in: on the
  /// Overview, where the card has a place of its own.
  final bool showWhenEmpty;
  final EdgeInsetsGeometry margin;
  final CheckpointFormOpener? onOpen;
  final CheckpointFormWaiver? onWaive;
  final CheckpointResponseVoider? onMarkInError;

  /// Only what asks for action - prompts to fill in and drafts - and
  /// nothing at all when there is none: the Action Centre's item.
  final bool attentionOnly;

  const CheckpointFormsCard({
    super.key,
    required this.encounter,
    required this.forms,
    required this.responses,
    this.due = const [],
    this.dueError,
    this.onRetry,
    this.canFill = false,
    this.showWhenEmpty = false,
    this.margin = EdgeInsets.zero,
    this.onOpen,
    this.onWaive,
    this.onMarkInError,
    this.attentionOnly = false,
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
    final cancelled = encounter.cancelledAt != null;
    final closed = encounter.isClosed;
    final fill = canFill && !cancelled;
    final toFill = [
      for (final d in due)
        if (d.needsFilling) d,
    ];
    final dueByResponse = {
      for (final d in due)
        if (d.responseId != null) d.responseId!: d,
    };
    final byResponseId = {for (final r in mine) r.id: r};
    final toStart = fill && !closed && !attentionOnly
        ? startable(forms, mine, encounter, due: due)
        : const <CheckpointForm>[];
    // One entered in error that is owed again is shown where it is filled.
    final shown = [
      for (final r in mine)
        if ((!r.isEnteredInError || !dueByResponse.containsKey(r.id)) &&
            (!attentionOnly || r.status == CheckpointResponseStatus.draft))
          r,
    ];
    if (shown.isEmpty &&
        toFill.isEmpty &&
        toStart.isEmpty &&
        dueError == null &&
        (attentionOnly || !showWhenEmpty)) {
      return const SizedBox.shrink();
    }
    final byId = {for (final f in forms) f.id: f};
    final signed = mine.where((r) => r.isSigned).length;
    final waived = mine.where((r) => r.isWaived).length;
    final drafts = mine
        .where((r) => r.status == CheckpointResponseStatus.draft)
        .length;
    final holding = closed ? 0 : due.where((d) => d.holdsDischarge).length;
    final summary = [
      if (toFill.isNotEmpty) '${toFill.length} to fill in',
      if (drafts > 0) '$drafts ${drafts == 1 ? 'draft' : 'drafts'}',
      if (signed > 0) '$signed signed',
      if (waived > 0) '$waived not applicable',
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
            if (dueError != null) ...[
              const SizedBox(height: AppSpacing.sm),
              AppInset(
                key: const Key('checkpoint-due-error'),
                child: Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.xs,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      'What this visit owes could not be read: $dueError',
                      style: context.text.bodySmall.copyWith(
                        color: context.colors.dangerStrong,
                      ),
                    ),
                    if (onRetry != null)
                      TextButton.icon(
                        key: const Key('checkpoint-due-retry'),
                        style: AppButtonStyles.dense(),
                        icon: const Icon(
                          LucideIcons.refreshCw,
                          size: AppDimensions.iconSm,
                        ),
                        label: const Text('Retry'),
                        onPressed: onRetry,
                      ),
                  ],
                ),
              ),
            ],
            if (toFill.isNotEmpty) ...[
              Divider(height: AppSpacing.xl, color: context.colors.divider),
              Text(
                closed ? 'Still owed from this visit' : 'To fill in',
                style: context.text.label,
              ),
              for (final d in toFill)
                _DueTile(
                  due: d,
                  form: byId[d.formId],
                  response: d.responseId == null
                      ? null
                      : byResponseId[d.responseId],
                  canFill: fill,
                  onOpen: onOpen,
                  onWaive: onWaive,
                ),
            ],
            for (final r in shown) ...[
              Divider(height: AppSpacing.xl, color: context.colors.divider),
              _ResponseTile(
                response: r,
                form: byId[r.formId],
                due: dueByResponse[r.id],
                canFill: fill,
                closed: closed,
                onOpen: onOpen,
                onWaive: onWaive,
                onMarkInError: onMarkInError,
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
            ] else if (shown.isEmpty && toFill.isEmpty && dueError == null) ...[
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

/// A form due and not yet started, or owed again after an error.
class _DueTile extends StatelessWidget {
  final CheckpointFormDue due;
  final CheckpointForm? form;

  /// The response entered in error it replaces, if any.
  final CheckpointFormResponse? response;
  final bool canFill;
  final CheckpointFormOpener? onOpen;
  final CheckpointFormWaiver? onWaive;

  const _DueTile({
    required this.due,
    required this.form,
    required this.response,
    required this.canFill,
    required this.onOpen,
    required this.onWaive,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final form = this.form;
    final open = onOpen;
    final waive = onWaive;
    final key = '${due.formCode}-${due.sourceId ?? ''}';
    return Padding(
      key: ValueKey('checkpoint-due-$key'),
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
          if (response?.isEnteredInError ?? false)
            AppBadge(
              label: 'Earlier one entered in error',
              color: colors.dangerStrong,
            ),
          if (due.dueSince case final since?)
            Text(
              'Due for ${CheckpointFormDue.waitLabel(DateTime.now().difference(since))}',
              key: Key('checkpoint-due-since-$key'),
              style: context.text.caption,
            ),
          if (canFill && form != null && open != null)
            FilledButton.tonalIcon(
              key: Key('checkpoint-fill-due-$key'),
              style: AppButtonStyles.dense(),
              icon: const Icon(LucideIcons.pencil, size: AppDimensions.iconSm),
              label: const Text('Fill in'),
              onPressed: () => open(form, response, due),
            ),
          if (canFill && waive != null)
            TextButton(
              key: Key('checkpoint-waive-due-$key'),
              style: AppButtonStyles.dense(),
              onPressed: () => waive(due, response),
              child: const Text('Not applicable'),
            ),
        ],
      ),
    );
  }
}

class _ResponseTile extends StatefulWidget {
  final CheckpointFormResponse response;

  /// The form as it is now; null if the catalogue no longer has it.
  final CheckpointForm? form;

  /// What it was due for, when it fell due.
  final CheckpointFormDue? due;
  final bool canFill;

  /// The visit is discharged: what is finished is not amended.
  final bool closed;
  final CheckpointFormOpener? onOpen;
  final CheckpointFormWaiver? onWaive;
  final CheckpointResponseVoider? onMarkInError;

  const _ResponseTile({
    required this.response,
    required this.form,
    required this.due,
    required this.canFill,
    required this.closed,
    required this.onOpen,
    required this.onWaive,
    required this.onMarkInError,
  });

  @override
  State<_ResponseTile> createState() => _ResponseTileState();
}

class _ResponseTileState extends State<_ResponseTile> {
  bool _showHistory = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final r = widget.response;
    final when = r.isDone ? r.signedAt : r.enteredAt;
    final who = r.isDone ? r.signedByName : r.enteredByName;
    final byLine = [
      switch (r.status) {
        CheckpointResponseStatus.signed => r.isAmended ? 'Amended' : 'Signed',
        CheckpointResponseStatus.waived => 'Marked not applicable',
        CheckpointResponseStatus.enteredInError => 'Marked entered in error',
        CheckpointResponseStatus.draft => 'Draft',
      },
      if (who != null) 'by $who',
      if (when != null) CheckpointFormField.formatDateTime(when.toLocal()),
    ].join(' ');
    // Read with the fields as they were answered, so a renamed label or a
    // retired option still reads as the clinician saw it.
    final answered = [
      for (final f in r.snapshotFields)
        if (f.display(r.values[f.key]) case final shown?) (f.label, shown),
    ];
    final form = widget.form;
    final open = widget.onOpen;
    final waive = widget.onWaive;
    final markInError = widget.onMarkInError;
    final due = widget.due;
    final label = due?.sourceLabel;
    final reasonLabel = switch (r.status) {
      CheckpointResponseStatus.waived => 'Why not applicable',
      CheckpointResponseStatus.enteredInError => 'Why entered in error',
      _ => 'Why amended',
    };
    // A draft is continued while the visit is open or still owes it; what
    // is finished is amended only while the visit is open.
    final mayOpen =
        form != null &&
        open != null &&
        !r.isEnteredInError &&
        (r.isDone ? !widget.closed : (!widget.closed || due != null));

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
            switch (r.status) {
              CheckpointResponseStatus.signed => AppBadge(
                label: 'Signed',
                color: colors.successStrong,
              ),
              CheckpointResponseStatus.waived => AppBadge(
                label: 'Not applicable',
                color: colors.successStrong,
              ),
              CheckpointResponseStatus.enteredInError => AppBadge(
                label: 'Entered in error',
                color: colors.dangerStrong,
              ),
              CheckpointResponseStatus.draft => AppBadge(
                label: 'Draft',
                color: colors.warningStrong,
              ),
            },
            if (r.isAmended && r.isDone)
              AppBadge(label: 'Amended', color: colors.infoStrong),
            if (r.afterClose)
              AppBadge.neutral(context, 'Completed after discharge'),
            if (!widget.closed && (due?.holdsDischarge ?? false))
              AppBadge(
                label: 'Holds discharge',
                color: colors.warningStrong,
                icon: LucideIcons.lock,
              ),
          ],
        ),
        const SizedBox(height: AppSpacing.xxs),
        Text(byLine, style: context.text.caption),
        if (r.reason != null && r.reason!.trim().isNotEmpty) ...[
          const SizedBox(height: AppSpacing.sm),
          AppDetailRow(label: reasonLabel, value: r.reason!),
        ],
        if (answered.isNotEmpty && !r.isEnteredInError) ...[
          const SizedBox(height: AppSpacing.sm),
          for (final (label, value) in answered)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.xs),
              child: AppDetailRow(label: label, value: value),
            ),
        ],
        if (r.history.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.xs),
          Wrap(
            children: [
              TextButton.icon(
                key: Key('checkpoint-history-${r.id}'),
                style: AppButtonStyles.dense(),
                icon: Icon(
                  _showHistory ? LucideIcons.chevronUp : LucideIcons.history,
                  size: AppDimensions.iconSm,
                ),
                label: Text(
                  _showHistory
                      ? 'Hide earlier versions'
                      : 'Earlier versions (${r.history.length})',
                ),
                onPressed: () => setState(() => _showHistory = !_showHistory),
              ),
            ],
          ),
          if (_showHistory)
            for (final v in r.history.reversed)
              _VersionTile(version: v, fallbackFields: r.snapshotFields),
        ],
        if (widget.canFill) ...[
          const SizedBox(height: AppSpacing.xs),
          Wrap(
            spacing: AppSpacing.xs,
            runSpacing: AppSpacing.xs,
            children: [
              if (mayOpen)
                TextButton.icon(
                  key: Key('checkpoint-open-${r.id}'),
                  style: AppButtonStyles.dense(),
                  icon: const Icon(
                    LucideIcons.pencil,
                    size: AppDimensions.iconSm,
                  ),
                  label: Text(r.isDone ? 'Amend' : 'Continue'),
                  onPressed: () => open(form, r, due),
                ),
              if (waive != null &&
                  due != null &&
                  r.status == CheckpointResponseStatus.draft)
                TextButton(
                  key: Key('checkpoint-waive-${r.id}'),
                  style: AppButtonStyles.dense(),
                  onPressed: () => waive(due, r),
                  child: const Text('Not applicable'),
                ),
              if (markInError != null && !r.isEnteredInError)
                TextButton(
                  key: Key('checkpoint-in-error-${r.id}'),
                  style: AppButtonStyles.dense(),
                  onPressed: () => markInError(r),
                  child: const Text('Entered in error'),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

/// One earlier version of a response, read with the form as it was asked.
class _VersionTile extends StatelessWidget {
  final CheckpointResponseVersion version;

  /// The response's own fields, for a version that kept none of its own
  /// (saved before 20261230600000).
  final List<CheckpointFormField> fallbackFields;

  const _VersionTile({required this.version, required this.fallbackFields});

  @override
  Widget build(BuildContext context) {
    final v = version;
    final fields = v.snapshotFields.isEmpty ? fallbackFields : v.snapshotFields;
    final answered = [
      for (final f in fields)
        if (f.display(v.values[f.key]) case final shown?) (f.label, shown),
    ];
    final what = switch (v.status) {
      CheckpointResponseStatus.waived => 'Not applicable',
      CheckpointResponseStatus.enteredInError => 'Entered in error',
      CheckpointResponseStatus.draft => 'Draft',
      CheckpointResponseStatus.signed => 'Signed',
    };
    final heading = [
      what,
      if (v.signedByName != null) 'by ${v.signedByName}',
      if (v.signedAt != null)
        CheckpointFormField.formatDateTime(v.signedAt!.toLocal()),
    ].join(' ');
    final replaced = [
      'Replaced',
      if (v.replacedByName != null) 'by ${v.replacedByName}',
      if (v.replacedAt != null)
        CheckpointFormField.formatDateTime(v.replacedAt!.toLocal()),
    ].join(' ');
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.sm),
      child: AppInset(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(heading, style: context.text.label),
            if (v.reason != null && v.reason!.trim().isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: AppSpacing.xs),
                child: AppDetailRow(label: 'Reason', value: v.reason!),
              ),
            for (final (label, value) in answered)
              Padding(
                padding: const EdgeInsets.only(top: AppSpacing.xs),
                child: AppDetailRow(label: label, value: value),
              ),
            const SizedBox(height: AppSpacing.xs),
            Text(replaced, style: context.text.caption),
            if (v.replacedReason != null && v.replacedReason!.trim().isNotEmpty)
              Text('Why: ${v.replacedReason}', style: context.text.caption),
          ],
        ),
      ),
    );
  }
}

/// The two steps a response takes with a reason, asked in a dialog:
/// marking a due prompt not applicable, and marking a response entered in
/// error. Each says how it went in a toast.
abstract final class CheckpointResponseActions {
  static Future<String?> _askReason(
    BuildContext context, {
    required String title,
    required String message,
    required String hint,
    required String confirm,
    required String key,
  }) => showDialog<String>(
    context: context,
    builder: (_) => OrderReasonDialog(
      title: title,
      message: message,
      hint: hint,
      confirmLabel: confirm,
      keepLabel: 'Back',
      fieldKey: Key('$key-reason'),
      confirmKey: Key('$key-confirm'),
    ),
  );

  /// Marks [due] not applicable on [encounterId]; [response] is the draft
  /// or the response entered in error it replaces.
  static Future<void> waive(
    BuildContext context, {
    required String encounterId,
    required CheckpointFormDue due,
    CheckpointFormResponse? response,
  }) async {
    final reason = await _askReason(
      context,
      title: 'Mark "${due.title}" not applicable?',
      message: response?.status == CheckpointResponseStatus.draft
          ? 'The draft answers are set aside. The reason is kept, and the '
                'prompt no longer holds discharge.'
          : 'The reason is kept, and the prompt no longer holds discharge.',
      hint: 'e.g. Transferred straight to theatre; no stoma formed',
      confirm: 'Not applicable',
      key: 'checkpoint-waive',
    );
    if (reason == null || reason.trim().isEmpty) return;
    try {
      await Get.find<PatientController>().patientRepo.waiveCheckpointForm(
        formId: due.formId,
        encounterId: encounterId,
        reason: reason,
        sourceType: due.sourceType,
        sourceId: due.sourceId,
        basedOn: response?.updatedAt,
      );
      AppToast.success('Marked not applicable', due.title);
    } catch (e) {
      AppToast.error(
        'Care prompt not changed',
        '$e'.replaceFirst('Bad state: ', ''),
      );
    }
  }

  /// Marks [response] entered in error.
  static Future<void> markInError(
    BuildContext context,
    CheckpointFormResponse response,
  ) async {
    final reason = await _askReason(
      context,
      title: 'Mark "${response.snapshotName}" entered in error?',
      message:
          'Its answers are kept in its history, not shown as current. Where '
          'the prompt is due, it is owed again.',
      hint: 'e.g. Filed against the wrong operation',
      confirm: 'Entered in error',
      key: 'checkpoint-in-error',
    );
    if (reason == null || reason.trim().isEmpty) return;
    try {
      await Get.find<PatientController>().patientRepo
          .markCheckpointResponseInError(
            responseId: response.id,
            reason: reason,
            basedOn: response.updatedAt,
          );
      AppToast.success('Marked entered in error', response.snapshotName);
    } catch (e) {
      AppToast.error(
        'Care prompt not changed',
        '$e'.replaceFirst('Bad state: ', ''),
      );
    }
  }
}

/// [CheckpointFormsCard] for the chart: this encounter's responses from the
/// chart's session, the catalogue from [PatientController], what it owes
/// from checkpoint_forms_due, and the dialogs behind its buttons.
///
/// What is owed is asked again whenever it may have changed
/// ([DatabaseService.watchCheckpointFormsDueChanges]): the visit itself, its
/// orders, its answers, the patient's pathways, or the prompts.
class EncounterCheckpointForms extends StatefulWidget {
  final ClinicalService encounter;
  final bool showWhenEmpty;
  final EdgeInsetsGeometry margin;

  /// Only the forms tagged with this module - its page's share of them -
  /// or every form when null.
  final ClinicalModule? module;

  /// See [CheckpointFormsCard.attentionOnly].
  final bool attentionOnly;

  const EncounterCheckpointForms({
    super.key,
    required this.encounter,
    this.showWhenEmpty = false,
    this.margin = EdgeInsets.zero,
    this.module,
    this.attentionOnly = false,
  });

  @override
  State<EncounterCheckpointForms> createState() =>
      _EncounterCheckpointFormsState();
}

class _EncounterCheckpointFormsState extends State<EncounterCheckpointForms> {
  List<CheckpointFormDue> _due = const [];
  String? _dueError;
  StreamSubscription<void>? _changesSub;
  String? _boundId;
  int _asked = 0;

  /// Collects a burst of changes into one question. Opening a chart fires
  /// every channel at once, and each would ask checkpoint_forms_due on its
  /// own.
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
    if (old.encounter.id != widget.encounter.id) {
      _bind();
      return;
    }
    // What makes an encounter event due, read from the visit as given.
    final a = old.encounter;
    final b = widget.encounter;
    if (a.triageLevel != b.triageLevel ||
        a.serviceLineId != b.serviceLineId ||
        a.type != b.type ||
        a.admissionDateTime != b.admissionDateTime ||
        a.isAdmissionScheduled != b.isAdmissionScheduled ||
        a.dischargeDateTime != b.dischargeDateTime ||
        a.cancelledAt != b.cancelledAt) {
      _scheduleRefresh();
    }
  }

  void _bind() {
    final id = widget.encounter.id;
    if (_boundId == id) return;
    _boundId = id;
    // The last chart's list would offer its prompts on this one.
    _due = const [];
    _dueError = null;
    _changesSub?.cancel();
    final patientId = widget.encounter.patientId;
    _changesSub = LiveSubscription<void>(
      'Care prompts',
      () => Get.find<DatabaseService>().watchCheckpointFormsDueChanges(
        id,
        patientId,
      ),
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
        setState(() {
          _due = due;
          _dueError = null;
        });
      }
    } catch (e) {
      // Said on the card: an empty list would read as nothing being owed.
      if (mounted && ask == _asked && id == widget.encounter.id) {
        setState(() => _dueError = '$e'.replaceFirst('Bad state: ', ''));
      }
    }
  }

  @override
  void dispose() {
    _refreshSoon?.cancel();
    _changesSub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final session = PatientScope.sessionOrFocused(context);
    final patientCtrl = Get.find<PatientController>();
    // A closed visit finishes only what it owed; the card decides which
    // buttons that leaves (CheckpointFormsCard).
    final canFill =
        Get.isRegistered<AuthController>() &&
        Get.find<AuthController>().can(AppPermissions.editEncounter);
    final module = widget.module;
    return Obx(() {
      var forms = patientCtrl.checkpointForms.toList();
      var responses = session.selectedEncounterCheckpointResponses.toList();
      var due = _due;
      // Not offered to start when its module is not for this patient: a man
      // was offered "Gynaecological history". Still offered when the module
      // was put on this chart (with a reason), and a form already started or
      // owed stays where it is.
      final patient = patientCtrl.patientsById[widget.encounter.patientId];
      if (patient != null) {
        final onChart = patientCtrl.modulesFor(widget.encounter, patient).toSet();
        final kept = {for (final r in responses) r.formId, for (final d in due) d.formId};
        forms = [
          for (final f in forms)
            if (f.clinicalModule == null ||
                f.clinicalModule!.definition.availableFor(patient) ||
                onChart.contains(f.clinicalModule) ||
                kept.contains(f.id))
              f,
        ];
      }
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
        dueError: _dueError,
        onRetry: _refresh,
        canFill: canFill,
        showWhenEmpty: widget.showWhenEmpty,
        margin: widget.margin,
        attentionOnly: widget.attentionOnly,
        onOpen: (form, response, due) => CheckpointFormFillDialog.show(
          context,
          form: form,
          encounterId: widget.encounter.id,
          response: response,
          sourceType: due?.sourceType ?? CheckpointSourceType.encounter,
          sourceId: due?.sourceId,
          sourceLabel: due?.sourceLabel,
        ),
        onWaive: (due, response) => CheckpointResponseActions.waive(
          context,
          encounterId: widget.encounter.id,
          due: due,
          response: response,
        ),
        onMarkInError: (response) =>
            CheckpointResponseActions.markInError(context, response),
      );
    });
  }
}
