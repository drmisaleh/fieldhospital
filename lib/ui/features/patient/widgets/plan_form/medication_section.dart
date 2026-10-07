part of '../clinical_plan_form.dart';

/// The medication section: start, prescribe, adjust, hold, resume or stop a medicine.
extension _MedicationSection on _ClinicalPlanFormState {
  void _editStagedMedication(MedicationActionOrder medAct, int idx) {
    final staged = medAct.toMedicationOrder();
    if (staged.isPrescription) {
      showDialog(
        context: context,
        builder: (ctx) => PrescriptionFormDialog(
          patientId: widget.patientId,
          encounterId: widget.encounterId,
          planId: '',
          originalOrder: staged,
          submitLabel: 'Update prescription',
          onSubmit: (order) {
            String? note;
            setState(() {
              note = _stageAction(
                MedicationActionOrder.fromMedicationOrder(
                  order,
                  originPlanTitle: medAct.originPlanTitle,
                  requestedBy: medAct.requestedBy,
                  requestedById: medAct.requestedById,
                ),
                editingIndex: idx,
              );
            });
            _toldAboutStaging(note);
          },
        ),
      );
      return;
    }
    showDialog(
      context: context,
      builder: (ctx) => UnifiedMedicationFormDialog(
        patientId: widget.patientId,
        encounterId: widget.encounterId,
        planId: '',
        isErEncounter: widget.isErEncounter,
        mode: UnifiedMedicationFormMode.plan,
        originalOrder: medAct.toMedicationOrder(),
        onSubmit: (order, {changes, adjustmentReason}) {
          String? note;
          setState(() {
            note = _stageAction(
              MedicationActionOrder.fromMedicationOrder(
                order,
                originPlanTitle: medAct.originPlanTitle,
                requestedBy: medAct.requestedBy,
                requestedById: medAct.requestedById,
                actionReason: adjustmentReason ?? medAct.actionReason,
                actionChanges: changes ?? medAct.actionChanges,
              ),
              editingIndex: idx,
            );
          });
          if (_toldAboutStaging(note)) return;
          AppToast.snackbar(
            'Medication Updated',
            'Updated: ${order.formattedRegimen}',
            backgroundColor: const Color(0xFF065F46),
            colorText: Colors.white,
          );
        },
      ),
    );
  }

  /// This patient's own drug chart, by id: the plan form is not always
  /// mounted under a PatientScope, and resolving through the focused chart
  /// instead would rebind another patient's controller to this encounter.
  MedicationController _getMedController() {
    final medController = PatientScope.medicationsFor(widget.patientId);
    medController.bindEncounter(
      patientId: widget.patientId,
      encounterId: widget.encounterId,
    );
    return medController;
  }

  Widget _medicationStarts({required bool isOpd}) {
    final hue = ActionCategory.medication.color;
    final giveHere = (bool primary) => primary
        ? FilledButton.icon(
            key: const Key('med-action-add'),
            onPressed: _openStartMedicationAction,
            style: AppButtonStyles.filledIn(hue),
            icon: const Icon(LucideIcons.plusCircle, size: AppDimensions.iconSm),
            label: const Text('Give here'),
          )
        : OutlinedButton.icon(
            key: const Key('med-action-add'),
            onPressed: _openStartMedicationAction,
            icon: const Icon(LucideIcons.plusCircle, size: AppDimensions.iconSm),
            label: const Text('Give here'),
          );
    final prescribe = (bool primary) => primary
        ? FilledButton.icon(
            key: const Key('med-action-prescribe'),
            onPressed: _openPrescriptionAction,
            style: AppButtonStyles.filledIn(hue),
            icon: const Icon(LucideIcons.fileText, size: AppDimensions.iconSm),
            label: const Text('Prescription'),
          )
        : OutlinedButton.icon(
            key: const Key('med-action-prescribe'),
            onPressed: _openPrescriptionAction,
            icon: const Icon(LucideIcons.fileText, size: AppDimensions.iconSm),
            label: const Text('Prescription'),
          );
    final buttons = isOpd ? [prescribe(true), giveHere(false)] : [giveHere(true), prescribe(false)];
    return Wrap(
      spacing: AppSpacing.sm,
      runSpacing: AppSpacing.sm,
      children: buttons,
    );
  }

  void _openStartMedicationAction() {
    showDialog(
      context: context,
      builder: (ctx) => UnifiedMedicationFormDialog(
        patientId: widget.patientId,
        encounterId: widget.encounterId,
        planId: '',
        isErEncounter: widget.isErEncounter,
        mode: UnifiedMedicationFormMode.plan,
        onSubmit: (order, {changes, adjustmentReason}) {
          String? note;
          setState(() => note = _stageAction(MedicationActionOrder.fromMedicationOrder(order)));
          if (_toldAboutStaging(note)) return;
          AppToast.snackbar(
            'Medication Action Staged',
            'ADD: ${order.formattedRegimen} staged in clinical plan.',
            backgroundColor: const Color(0xFF065F46),
            colorText: Colors.white,
          );
        },
      ),
    );
  }

  /// A prescription to take home, staged with the plan's other orders.
  void _openPrescriptionAction() {
    showDialog(
      context: context,
      builder: (ctx) => PrescriptionFormDialog(
        patientId: widget.patientId,
        encounterId: widget.encounterId,
        planId: '',
        submitLabel: 'Stage prescription',
        onSubmit: (order) {
          String? note;
          setState(() => note = _stageAction(MedicationActionOrder.fromMedicationOrder(order)));
          if (_toldAboutStaging(note)) return;
          AppToast.snackbar(
            'Prescription staged',
            '${Prescriptions.takeHomeLine(order)} staged in clinical plan.',
          );
        },
      ),
    );
  }

  /// The medicines given here that are live in [status]. Prescriptions are
  /// taken at home: they are not adjusted, held or resumed like the MAR's.
  List<MedicationOrder> _givenHere(MedicationOrderStatus status) => _getMedController()
      .orders
      .where((o) => !o.isPrescription && o.status == status)
      .toList();

  void _openAdjustMedicationAction() {
    final activeOrders = _givenHere(MedicationOrderStatus.active);

    showDialog(
      context: context,
      builder: (ctx) => SelectMedicationToAdjustDialog(
        activeOrders: activeOrders,
        onSelected: (selectedOrder) {
          showDialog(
            context: context,
            builder: (ctx2) => UnifiedMedicationFormDialog(
              patientId: widget.patientId,
              encounterId: widget.encounterId,
              planId: '',
              isErEncounter: widget.isErEncounter,
              mode: UnifiedMedicationFormMode.adjust,
              originalOrder: selectedOrder,
              onSubmit: (newOrder, {changes, adjustmentReason}) {
                String? note;
                setState(() {
                  final action = MedicationActionOrder(
                    id: selectedOrder.id,
                    patientId: widget.patientId,
                    encounterId: widget.encounterId,
                    planId: '',
                    diagnosisId: newOrder.diagnosisId,
                    requestedBy: 'Clinician',
                    createdAt: DateTime.now(),
                    updatedAt: DateTime.now(),
                    priority: newOrder.priority,
                    orderType: 'adjust',
                    medication: newOrder.medicationName,
                    dose: '${newOrder.dose} ${newOrder.unit}'.trim(),
                    route: newOrder.route,
                    frequency: newOrder.frequency,
                    duration: newOrder.duration,
                    indication: adjustmentReason ?? 'Adjusted regimen',
                    originPlanId: selectedOrder.planId,
                    originStartedAt: selectedOrder.startAt,
                    originStartedBy: 'Clinician',
                    actionReason: adjustmentReason,
                    actionChanges: changes,
                    underlyingOrder: newOrder,
                  );
                  note = _stageAction(action);
                });
                if (_toldAboutStaging(note)) return;
                AppToast.snackbar(
                  'Medication Action Staged',
                  'ADJUST: ${newOrder.medicationName} (v${newOrder.version}) staged in clinical plan.',
                  backgroundColor: Colors.amber.shade800,
                  colorText: Colors.white,
                );
              },
            ),
          );
        },
      ),
    );
  }

  void _openHoldMedicationAction() {
    final activeOrders = _givenHere(MedicationOrderStatus.active);

    showDialog(
      context: context,
      builder: (ctx) => HoldMedicationDialog(
        activeOrders: activeOrders,
        onHoldConfirmed: (order, clinicianName, clinicianId, reason, instructions) {
          String? note;
          setState(() {
            final action = MedicationActionOrder(
              id: order.id,
              patientId: widget.patientId,
              encounterId: widget.encounterId,
              planId: '',
              diagnosisId: order.diagnosisId,
              requestedBy: clinicianName,
              requestedById: clinicianId,
              createdAt: DateTime.now(),
              updatedAt: DateTime.now(),
              priority: order.priority,
              orderType: 'hold',
              medication: order.medicationName,
              dose: '${order.dose} ${order.unit}'.trim(),
              route: order.route,
              frequency: order.frequency,
              duration: order.duration,
              indication:
                  'Hold Reason: ${reason ?? "Placed on hold"} ${instructions ?? ""}'
                      .trim(),
              originPlanId: order.planId,
              originStartedAt: order.startAt,
              originStartedBy: clinicianName,
              actionReason: reason,
              underlyingOrder: order,
            );
            note = _stageAction(action);
          });
          if (_toldAboutStaging(note)) return;
          AppToast.snackbar(
            'Medication Action Staged',
            'HOLD: ${order.medicationName} staged for HOLD in clinical plan.',
            backgroundColor: const Color(0xFFD97706),
            colorText: Colors.white,
          );
        },
      ),
    );
  }

  void _openResumeMedicationAction() {
    final heldOrders = _givenHere(MedicationOrderStatus.onHold);

    showDialog(
      context: context,
      builder: (ctx) => ResumeMedicationDialog(
        heldOrders: heldOrders,
        onResumeConfirmed: (order, clinicianName, clinicianId, notes) {
          String? note;
          setState(() {
            final action = MedicationActionOrder(
              id: order.id,
              patientId: widget.patientId,
              encounterId: widget.encounterId,
              planId: '',
              diagnosisId: order.diagnosisId,
              requestedBy: clinicianName,
              requestedById: clinicianId,
              createdAt: DateTime.now(),
              updatedAt: DateTime.now(),
              priority: order.priority,
              orderType: 'resume',
              medication: order.medicationName,
              dose: '${order.dose} ${order.unit}'.trim(),
              route: order.route,
              frequency: order.frequency,
              duration: order.duration,
              indication: 'Resume Notes: ${notes ?? "Resumed"}'.trim(),
              originPlanId: order.planId,
              originStartedAt: order.startAt,
              originStartedBy: clinicianName,
              actionReason: notes,
              underlyingOrder: order,
            );
            note = _stageAction(action);
          });
          if (_toldAboutStaging(note)) return;
          AppToast.snackbar(
            'Medication Action Staged',
            'RESUME: ${order.medicationName} staged for RESUME in clinical plan.',
            backgroundColor: const Color(0xFF059669),
            colorText: Colors.white,
          );
        },
      ),
    );
  }

  void _openStopMedicationAction() {
    final activeOrHeldOrders = [
      ..._givenHere(MedicationOrderStatus.active),
      ..._givenHere(MedicationOrderStatus.onHold),
    ];

    showDialog(
      context: context,
      builder: (ctx) => StopMedicationDialog(
        activeOrders: activeOrHeldOrders,
        onStopConfirmed: (order, clinicianName, clinicianId, reason) {
          String? note;
          setState(() {
            final action = MedicationActionOrder(
              id: order.id,
              patientId: widget.patientId,
              encounterId: widget.encounterId,
              planId: '',
              diagnosisId: order.diagnosisId,
              requestedBy: clinicianName,
              requestedById: clinicianId,
              createdAt: DateTime.now(),
              updatedAt: DateTime.now(),
              priority: order.priority,
              orderType: 'stop',
              medication: order.medicationName,
              dose: '${order.dose} ${order.unit}'.trim(),
              route: order.route,
              frequency: order.frequency,
              duration: order.duration,
              indication: 'Stop Reason: ${reason ?? "Discontinued"}'.trim(),
              originPlanId: order.planId,
              originStartedAt: order.startAt,
              originStartedBy: clinicianName,
              actionReason: reason,
              underlyingOrder: order,
            );

            note = _stageAction(action);
          });
          if (_toldAboutStaging(note)) return;
          AppToast.snackbar(
            'Medication Action Staged',
            'STOP: ${order.medicationName} staged for STOP in clinical plan.',
            backgroundColor: const Color(0xFFDC2626),
            colorText: Colors.white,
          );
        },
      ),
    );
  }

  /// A change to a medicine already on the chart, saying how many it may
  /// apply to - and offered only when there is one: Hold with nothing
  /// active opened a dialog with nothing in it.
  Widget _medicationChange({
    required String key,
    required String label,
    required String hint,
    required IconData icon,
    required int count,
    required VoidCallback onPressed,
    bool destructive = false,
  }) {
    final hue = destructive ? context.colors.dangerStrong : null;
    return Tooltip(
      message: count == 0 ? '$hint - there is none' : hint,
      child: OutlinedButton.icon(
        key: Key('med-action-$key'),
        onPressed: count == 0 ? null : onPressed,
        style: hue == null ? null : OutlinedButton.styleFrom(foregroundColor: hue),
        icon: Icon(icon, size: AppDimensions.iconSm),
        label: Text(count == 0 ? label : '$label ($count)'),
      ),
    );
  }

  Widget _buildMedicationForm() {
    final medController = PatientScope.medicationsFor(widget.patientId);
    // The MAR's medicines; prescriptions are not adjusted or held.
    final activeCount = medController.orders
        .where((o) => !o.isPrescription && o.status == MedicationOrderStatus.active)
        .length;
    final heldCount = medController.orders
        .where((o) => !o.isPrescription && o.status == MedicationOrderStatus.onHold)
        .length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (widget.isErEncounter)
          Container(
            key: const Key('med-er-stat-only'),
            margin: const EdgeInsets.only(bottom: AppSpacing.md),
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.md,
              vertical: AppSpacing.sm,
            ),
            decoration: BoxDecoration(
              color: AppColors.tint(context.colors.danger),
              borderRadius: AppRadius.buttonAll,
              border: Border.all(color: AppColors.tintBorder(context.colors.danger)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(LucideIcons.siren, color: context.colors.dangerStrong, size: AppDimensions.iconSm),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    'ER: STAT (immediate) medication orders only.',
                    style: context.text.bodySmall.copyWith(
                      color: context.colors.dangerStrong,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
          ),

        // What is on the chart already, then what may be done: start a
        // medicine - what is done most - or change one. These were five
        // fixed-width tiles in small print inside a card of their own,
        // every one offered whether or not there was anything to change.
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.xxs,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text('Medication orders', style: context.text.cardTitle),
            Text(
              activeCount + heldCount == 0
                  ? 'none active or held'
                  : '$activeCount active · $heldCount held',
              key: const Key('med-counts'),
              style: context.text.caption,
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        // Given here, on the MAR, or a prescription to take home: two
        // forms. An OPD visit mostly prescribes, so that one leads there.
        _medicationStarts(isOpd: widget.encounter?.type == ServiceType.opd),
        const SizedBox(height: AppSpacing.sm),
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.sm,
          children: [
            _medicationChange(
              key: 'adjust',
              label: 'Adjust',
              hint: 'Modify dose / route / frequency of an active medication',
              icon: LucideIcons.sliders,
              count: activeCount,
              onPressed: _openAdjustMedicationAction,
            ),
            _medicationChange(
              key: 'hold',
              label: 'Hold',
              hint: 'Pause an active medication',
              icon: LucideIcons.pauseCircle,
              count: activeCount,
              onPressed: _openHoldMedicationAction,
            ),
            _medicationChange(
              key: 'resume',
              label: 'Resume',
              hint: 'Re-activate a held medication',
              icon: LucideIcons.playCircle,
              count: heldCount,
              onPressed: _openResumeMedicationAction,
            ),
            _medicationChange(
              key: 'stop',
              label: 'Stop',
              hint: 'Discontinue an active or held medication',
              icon: LucideIcons.octagonAlert,
              count: activeCount + heldCount,
              onPressed: _openStopMedicationAction,
              destructive: true,
            ),
          ],
        ),
      ],
    );
  }
}
