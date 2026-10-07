part of '../clinical_plan_form.dart';

/// A new id for one save of a plan: a version 4 uuid, which
/// create_clinical_plan takes as the plan's id and answers again with the
/// plan already made when the same save is sent twice.
String newPlanSaveRequestId([Random? random]) {
  final r = random ?? Random.secure();
  // Bytes one at a time: on the web `1 << 32` is 0.
  final bytes = List<int>.generate(16, (_) => r.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  final hex = [for (final b in bytes) b.toRadixString(16).padLeft(2, '0')].join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-'
      '${hex.substring(16, 20)}-${hex.substring(20)}';
}

/// Saving: what is staged or still filled in, the checks before a save, and the save itself.
extension _PlanFormSave on _ClinicalPlanFormState {
  /// The orders as they are saved: a repeating lab request as one timed
  /// order per draw, numbered in its series; then held, when the plan is.
  List<ClinicalAction> get _ordersToSave {
    final now = DateTime.now();
    final orders = [
      for (final a in _stagedActions)
        if (a is LabActionOrder && (a.seriesCount ?? 1) > 1)
          ...expandLabSeries(a, seriesId: newLabSeriesId(), now: now)
        else
          a,
    ];
    return _holdUntil == null ? orders : heldUntil(orders, _holdUntil!);
  }

  Future<void> _savePlan() async {
    // Held from the first await: two quick taps used to save the plan twice,
    // both passing the duplicate check before either was written. Not
    // [_isSaving], which shows the spinner - that waits for the writing.
    if (_saveInFlight || _isSaving || _finished) return;
    // The database already refuses a plan from anyone without this permission
    // (RLS on `plans`) - but only after the whole form is filled, and with a
    // raw policy error. Refuse up front instead, and before the auto-staging
    // below, so a refused save leaves the form, and its draft, as it was.
    final authCtrl = Get.find<AuthController>();
    if (!authCtrl.can(AppPermissions.createClinicalPlan)) {
      if (!authCtrl.permissionsReady) {
        AppToast.snackbar(
          'Please wait',
          'Your permissions are still loading. Try saving again in a moment.',
        );
      } else {
        AppToast.snackbar(
          'Not permitted',
          widget.outsidePlan
              ? 'Your role cannot place orders, so nothing was placed. What '
                  'you entered is kept.'
              : 'Your role cannot create clinical plans, so this plan was not '
                  'saved. What you entered is kept.',
        );
      }
      return;
    }

    _saveInFlight = true;
    // What is on screen reaches the draft before anything is written, so a
    // save that fails leaves it there to come back to.
    _flushDraft();
    try {
      if (!await _stageWhatIsFilledIn()) return;

      if (_stagedActions.isEmpty) {
        _nothingToPlace();
        return;
      }

      await _saveStaged(authCtrl);
    } finally {
      _saveInFlight = false;
      if (mounted) setState(() => _isSaving = false);
    }
  }

  /// What is filled in on the section on screen but not added yet, by name;
  /// null when nothing is, or what is there is already staged (some fields
  /// keep their value after Add). Medication, care orders and disposition
  /// are staged by their own buttons and are not guessed at.
  String? _unaddedOrder() {
    String text(TextEditingController c) => c.text.trim();
    bool staged<T extends ClinicalAction>(bool Function(T) same) =>
        _stagedActions.whereType<T>().any(same);
    switch (_selectedCategory) {
      case ActionCategory.laboratory:
        return _selectedLabTests.isEmpty ? null : _selectedLabTests.join(', ');
      case ActionCategory.radiology:
        final site = text(_imagingBodySiteController);
        if (site.isEmpty ||
            staged<RadiologyActionOrder>((a) => a.bodySite == site && a.modality == _imagingModality)) {
          return null;
        }
        return [?_imagingModality, site].join(' ');
      case ActionCategory.procedure:
        final name = text(_procNameController);
        return name.isEmpty || staged<ProcedureActionOrder>((a) => a.procedureName == name) ? null : name;
      case ActionCategory.bedsideIntervention:
        final name = text(_bedsideNameController);
        return name.isEmpty ? null : name;
      case ActionCategory.consultation:
        return text(_consultReasonController).isEmpty
            ? null
            : '${_consultSpecialty == null ? 'A' : ConsultSpecialty.labelFor(_consultSpecialty!)} consultation';
      case ActionCategory.surgery:
        final name = text(_surgeryProcedureController);
        return name.isEmpty || staged<SurgeryActionOrder>((a) => a.procedureName == name) ? null : name;
      case ActionCategory.monitoring:
        final parameter = text(_monParamController);
        return parameter.isEmpty || staged<MonitoringActionOrder>((a) => a.parameter == parameter)
            ? null
            : parameter;
      case ActionCategory.nursingInstruction:
        if (_careKind != null) return null;
        final instruction = text(_nursingInstructionController);
        return instruction.isEmpty ||
                staged<NursingInstructionActionOrder>((a) => a.instruction == instruction)
            ? null
            : instruction;
      case ActionCategory.followUp:
        final title = text(_followUpTitleController);
        return title.isEmpty ? null : title;
      case ActionCategory.medication:
      case ActionCategory.disposition:
      case ActionCategory.referral:
        return null;
    }
  }

  /// Nothing is staged and nothing is filled in: there is no order to save.
  void _nothingToPlace() => AppToast.snackbar(
        'Nothing to place',
        widget.outsidePlan
            ? 'No order is filled in or added yet.'
            : 'No order is filled in or added to the plan yet.',
      );

  /// Adds what the clinician filled in on the section on screen but did not
  /// add: on its own when nothing else is staged, otherwise after asking -
  /// Save used to leave it out without a word. Only a section that was
  /// filled in is added, and never a disposition (it has its own Add). False
  /// when there is nothing to save, or the clinician chose to go back.
  Future<bool> _stageWhatIsFilledIn() async {
    if (_stagedActions.isEmpty) {
      if (_unaddedOrder() == null) {
        _nothingToPlace();
        return false;
      }
      _addCurrentAction(confirm: false);
      // Not added - something it needs is missing, and the toast says what.
      return _stagedActions.isNotEmpty;
    }
    final unadded = _unaddedOrder();
    if (unadded == null) return true;
    final addIt = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        key: const Key('unadded-order-dialog'),
        title: Text('Add $unadded too?'),
        content: Text(
          '"$unadded" is filled in under ${_selectedCategory.displayName} but '
          'was not added to the orders.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Go back'),
          ),
          OutlinedButton(
            key: const Key('unadded-leave-out'),
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Leave it out'),
          ),
          FilledButton(
            key: const Key('unadded-add'),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Add it'),
          ),
        ],
      ),
    );
    if (addIt == null || !mounted) return false;
    if (!addIt) return true;
    final before = _stagedActions.length;
    _addCurrentAction(confirm: false);
    // Not added - something it needs is missing, and the toast says what.
    return _stagedActions.length > before;
  }

  String _saveRequestIdFor(ClinicalPlan plan) {
    final content = jsonEncode({
      'title': plan.title,
      'type': plan.planType.name,
      'summary': plan.summary,
      'holdUntil': _holdUntil,
      'orders': [for (final a in _stagedActions) stagedActionToDraft(a)],
    });
    if (_saveRequestId == null || _saveRequestFor != content) {
      _saveRequestId = newPlanSaveRequestId();
      _saveRequestFor = content;
    }
    return _saveRequestId!;
  }

  /// The checks that ask before anything is written, then the save itself.
  Future<void> _saveStaged(AuthController authCtrl) async {
    // The encounter's orders, read once for both checks below.
    final existing = _stagedActions.isEmpty
        ? const <ClinicalAction>[]
        : await Get.find<DatabaseService>()
            .getActionsForEncounterStream(widget.encounterId)
            .first;

    // The database refuses a second open disposition order on an encounter
    // (actions_one_open_disposition); say so before anything is written.
    if (_stagedActions.any((a) => a is DispositionActionOrder)) {
      final open = existing
          .whereType<DispositionActionOrder>()
          .where((o) => o.isOpen);
      if (open.isNotEmpty) {
        AppToast.snackbar(
          'Disposition already ordered',
          '${open.first.title} is still open. Carry it out or cancel it from '
              'the Disposition tab first. What you entered is kept.',
        );
        return;
      }
    }

    // "FBC already pending": asked before a patient is bled twice for one
    // test. Never refused - a second FBC after a transfusion is often right.
    if (_stagedActions.isNotEmpty) {
      final duplicates = duplicateOrders(_stagedActions, existing, now: DateTime.now());
      if (duplicates.isNotEmpty) {
        if (!mounted) return;
        final goAhead = await showDialog<bool>(
          context: context,
          builder: (_) => _DuplicateOrdersDialog(duplicates: duplicates),
        );
        if (goAhead != true) return;
      }
    }

    if (mounted) setState(() => _isSaving = true);
    try {
      final db = Get.find<DatabaseService>();
      final user = authCtrl.user.value;
      final now = DateTime.now();

      if (widget.outsidePlan) {
        // Outside any plan, unless an open plan was chosen for them.
        if (!mounted) return;
        final into = _openPlans.where((p) => p.id == _placeIntoPlanId).firstOrNull;
        final saved = into != null
            ? await submitClinicalPlanWithAllergyGate(
                context,
                db: db,
                plan: into,
                actions: _ordersToSave,
                intoExistingPlan: true,
              )
            : await placeOrdersWithAllergyGate(
                context,
                db: db,
                patientId: widget.patientId,
                encounterId: widget.encounterId,
                actions: _ordersToSave,
              );
        if (saved == null) return;
        _finished = true;
        _draft.discard();
        if (mounted) widget.onExit?.call(PlanFormExit.saved);
        return;
      }

      if (widget.addingTo case final existing?) {
        // Into the plan as it stands: its type, title and narrative are its
        // own, and are not rewritten by what is added.
        if (!mounted) return;
        final saved = await submitClinicalPlanWithAllergyGate(
          context,
          db: db,
          plan: existing,
          actions: _ordersToSave,
          intoExistingPlan: true,
        );
        if (saved == null) return;
        _finished = true;
        _draft.discard();
        if (mounted) widget.onExit?.call(PlanFormExit.saved);
        return;
      }

      final plan = ClinicalPlan(
        id: '',
        patientId: widget.patientId,
        encounterId: widget.encounterId,
        title: _titleController.text.trim().isEmpty
            ? _selectedPlanType.displayName
            : _titleController.text.trim(),
        planType: _selectedPlanType,
        summary: _narrativeController.text.trim(),
        createdById: user?.uid,
        createdAt: now,
        updatedAt: now,
        status: PlanStatus.active,
      );

      // Checks every new drug against the allergy record first; null when
      // the clinician chose not to go ahead, and nothing was saved.
      final saved = await submitClinicalPlanWithAllergyGate(
        context,
        db: db,
        plan: plan,
        actions: _ordersToSave,
        requestId: _saveRequestIdFor(plan),
      );
      if (saved == null) return;

      // Discard even if the clinician navigated away mid-save: the plan
      // exists now, and restoring its draft would invite a duplicate.
      _saveRequestId = null;
      _saveRequestFor = null;
      _finished = true;
      _draft.discard();
      if (mounted) widget.onExit?.call(PlanFormExit.saved);
    } catch (e) {
      AppToast.snackbar(
        'Error',
        widget.outsidePlan
            ? 'No orders were placed: ${'$e'.replaceFirst('Bad state: ', '')}'
            : widget.addingTo == null
                ? 'Failed to save clinical plan: $e'
                : 'Nothing was added to the plan: ${'$e'.replaceFirst('Bad state: ', '')}',
        backgroundColor: Colors.red,
        colorText: Colors.white,
      );
    }
  }
}

/// Names each new order the patient already has - pending, under way, or
/// done in the last day - and asks whether to order it anyway.
class _DuplicateOrdersDialog extends StatelessWidget {
  final List<DuplicateOrder> duplicates;

  const _DuplicateOrdersDialog({required this.duplicates});

  String _ago(DateTime at) {
    final d = DateTime.now().difference(at);
    return d.inMinutes < 60
        ? '${d.inMinutes}m ago'
        : d.inHours < 24
            ? '${d.inHours}h ago'
            : '${d.inDays}d ago';
  }

  @override
  Widget build(BuildContext context) {
    final auth = Get.isRegistered<AuthController>() ? Get.find<AuthController>() : null;
    return AlertDialog(
      icon: const Icon(LucideIcons.copy, size: 26),
      title: Text(duplicates.length == 1
          ? 'Already ordered'
          : '${duplicates.length} of these are already ordered'),
      content: SizedBox(
        width: 460,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final d in duplicates)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Column(
                  key: Key('duplicate-${d.existing.id}'),
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(d.staged.title, style: const TextStyle(fontWeight: FontWeight.bold)),
                    Text(
                      '${d.existing.title}: ${statusLabel(d.existing).toLowerCase()}, ordered '
                      '${_ago(d.existing.createdAt)} by '
                      '${auth?.getUserName(d.existing.requestedById, fallback: d.existing.requestedBy) ?? d.existing.requestedBy}',
                      style: const TextStyle(fontSize: 13),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Go back'),
        ),
        FilledButton(
          key: const Key('confirm-duplicate-orders'),
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('Order anyway'),
        ),
      ],
    );
  }
}
