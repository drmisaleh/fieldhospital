part of '../clinical_plan_form.dart';

/// The plan itself: header, type and title, narrative, hold, and order sets.
extension _PlanDetails on _ClinicalPlanFormState {
  bool get _hasHoldableOrders => _stagedActions.any(
      (a) => a is! MedicationActionOrder && a.actionCategory != ActionCategory.medication);

  Future<void> _chooseHold() async {
    final chosen = await showAppDialog<String>(
      context: context,
      builder: (_) => const _HoldUntilDialog(),
    );
    if (chosen != null && mounted) setState(() => _holdUntil = chosen);
  }
  /// The picker, over the form as it first appears ([ClinicalPlanForm.openOrderSets]).
  /// It waits a moment for the saved sets rather than open without them.
  Future<void> _openOrderSetsOnArrival() async {
    await _templatesLoaded.future.timeout(const Duration(seconds: 2), onTimeout: () {});
    if (!mounted) return;
    await _browseOrderSets(_offeredOrderSetGroups());
  }

  void _updateGeneratedNarrative() {
    if (!_isNarrativeCustomized) {
      _narrativeController.text =
          ClinicalPlanTemplates.generateNarrativeSummary(_stagedActions);
    }
  }

  /// Groups a module's order sets under the module that brought them, so each
  /// group can carry that module's own name and colour.
  Map<ClinicalModule, List<OrderSetTemplate>> _templatesByModule(
      List<OrderSetTemplate> templates) {
    final grouped = <ClinicalModule, List<OrderSetTemplate>>{};
    for (final t in templates) {
      final module = t.module;
      if (module != null) (grouped[module] ??= []).add(t);
    }
    return grouped;
  }

  Future<void> _saveAsTemplate() async {
    final actionsJson = OrderSetTemplate.actionsToTemplateJson(_stagedActions);
    final initial = ClinicalPlanTemplate(
      id: '',
      title: _titleController.text.trim().isNotEmpty
          ? _titleController.text.trim()
          : 'Custom Order Set',
      description: _narrativeController.text.trim().isNotEmpty
          ? _narrativeController.text.trim()
          : null,
      planType: _selectedPlanType,
      matchingDiagnoses: widget.activeDiagnoses,
      actions: actionsJson,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );

    await TemplateEditorDialog.show(context, template: initial);
  }

  void _applyOrderSet(OrderSetTemplate template) {
    final authCtrl = Get.find<AuthController>();
    final clinicianName = authCtrl.user.value?.name ?? 'Clinician';

    final actions = template.actionBuilder(
      patientId: widget.patientId,
      encounterId: widget.encounterId,
      planId: '',
      clinicianName: clinicianName,
    );

    final alreadyStaged = <String>[];
    setState(() {
      _selectedPlanType =
          (_hasInitialManagementPlan && template.planType == PlanType.initialManagement)
              ? PlanType.custom
              : template.planType;
      _titleController.text = template.title;
      for (final a in actions) {
        // An order set repeating what is staged adds only what is new.
        final staging = stageOrder(_stagedActions, a);
        if (staging.add != null) {
          if (staging.replaces != null) {
            _stagedActions[staging.replaces!] = staging.add!;
          } else {
            _stagedActions.add(staging.add!);
          }
        }
        alreadyStaged.addAll(staging.alreadyStaged);
      }
      if (actions.any((a) => a is DispositionActionOrder)) {
        _autoSelectDispositionPlan();
      }
      _updateGeneratedNarrative();
    });

    AppToast.snackbar(
      'Order Set Applied',
      alreadyStaged.isEmpty
          ? 'Loaded ${actions.length} actions from ${template.title}'
          : 'Loaded ${template.title}. Already staged, so not added again: '
              '${alreadyStaged.join(', ')}.',
      snackPosition: SnackPosition.BOTTOM,
    );
  }

  /// Every order set this form offers, grouped by why: the chart's own
  /// specialty first - a stronger statement about the patient than any
  /// diagnosis match - then the diagnoses, the hospital's saved sets, and
  /// the rest.
  List<OrderSetGroup> _orderSetGroups(
    List<OrderSetTemplate> savedTemplates,
    List<OrderSetTemplate> moduleTemplates,
  ) {
    final colors = context.colors;
    final diagnoses = widget.activeDiagnoses;
    bool fits(OrderSetTemplate t) => ClinicalPlanTemplates.matchesDiagnoses(t, diagnoses);
    final builtIn = ClinicalPlanTemplates.getAvailableOrderSets();
    // A saved set this chart's module brings is offered under the module,
    // once, not again among the saved sets.
    final underModule = moduleTemplates.toSet();
    savedTemplates =
        savedTemplates.where((t) => !underModule.contains(t)).toList();
    return [
      for (final entry in _templatesByModule(moduleTemplates).entries)
        OrderSetGroup(
          title: 'For this chart: ${entry.key.definition.displayName}',
          icon: entry.key.definition.icon,
          hue: entry.key.definition.accent,
          sets: entry.value,
          suggested: true,
        ),
      OrderSetGroup(
        title: 'Matches the diagnoses',
        icon: LucideIcons.sparkles,
        hue: colors.accent,
        sets: [...builtIn.where(fits), ...savedTemplates.where(fits)],
        suggested: true,
      ),
      OrderSetGroup(
        title: 'Saved order sets',
        icon: LucideIcons.bookmark,
        hue: colors.accent,
        sets: savedTemplates.where((t) => !fits(t)).toList(),
      ),
      OrderSetGroup(
        title: 'Other order sets',
        icon: LucideIcons.layers,
        hue: colors.textSecondary,
        sets: builtIn.where((t) => !fits(t)).toList(),
      ),
    ].where((g) => g.sets.isNotEmpty).toList();
  }

  /// The orders [template] would add, built for the picker's preview only.
  List<ClinicalAction> _ordersOfSet(OrderSetTemplate template) => template.actionBuilder(
        patientId: widget.patientId,
        encounterId: widget.encounterId,
        planId: '',
        clinicianName: Get.isRegistered<AuthController>()
            ? Get.find<AuthController>().user.value?.name ?? 'Clinician'
            : 'Clinician',
      );

  /// The order sets offered on this chart: the hospital's saved sets, those
  /// its modules bring, and the built-in ones, grouped by why.
  List<OrderSetGroup> _offeredOrderSetGroups() {
    final saved = _dynamicTemplates.map(OrderSetTemplate.fromPlanTemplate).toList();
    // The modules attached to this chart, if there is a chart and a
    // controller: a plain read, no mutation, and the isRegistered guard keeps
    // widget tests that pump this form bare working.
    final moduleTemplates = ClinicalPlanTemplates.getModuleOrderSets(
      widget.encounter == null || !Get.isRegistered<PatientController>()
          ? const <ClinicalModule>[]
          : Get.find<PatientController>().modulesFor(widget.encounter!, widget.patient),
      saved: saved,
    );
    return _orderSetGroups(saved, moduleTemplates);
  }

  /// The order sets in one row: Browse finds any of them, and what fits this
  /// chart is one tap beside it. Null when there are none.
  Widget? _buildOrderSetRow(List<OrderSetGroup> orderSetGroups) {
    final orderSetCount = orderSetGroups.fold(0, (n, g) => n + g.sets.length);
    if (orderSetCount == 0) return null;
    // One tap for what fits this chart - its specialty, then its diagnoses -
    // and no more than three; everything else is a search away.
    final quickSets = [
      for (final g in orderSetGroups)
        if (g.suggested)
          for (final t in g.sets) (set: t, hue: g.hue),
    ].take(3).toList();
    return Wrap(
      key: const Key('order-set-row'),
      spacing: AppSpacing.sm,
      runSpacing: AppSpacing.sm,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        OutlinedButton.icon(
          key: const Key('order-set-browse'),
          onPressed: () => _browseOrderSets(orderSetGroups),
          icon: const Icon(LucideIcons.libraryBig, size: AppDimensions.iconSm),
          label: Text('Order sets ($orderSetCount)'),
        ),
        if (quickSets.isNotEmpty)
          Text('Suggested:', style: context.text.caption),
        for (final q in quickSets)
          ActionChip(
            key: Key('order-set-quick-${q.set.title}'),
            avatar: Icon(LucideIcons.plus, size: AppDimensions.iconXs, color: q.hue),
            label: Text(q.set.title),
            tooltip: q.set.description,
            color: AppChip.fill(context, unselected: AppColors.tint(q.hue)),
            side: BorderSide(color: AppColors.tintBorder(q.hue)),
            onPressed: () => _applyOrderSet(q.set),
          ),
      ],
    );
  }

  Future<void> _browseOrderSets(List<OrderSetGroup> groups) async {
    final chosen = await OrderSetPicker.show(context, groups: groups, ordersOf: _ordersOfSet);
    if (chosen != null && mounted) _applyOrderSet(chosen);
  }

  Widget _buildPlanMetadataCard(Widget? orderSetRow) {
    final availablePlanTypes = PlanType.values.where((t) {
      if (_hasInitialManagementPlan && t == PlanType.initialManagement) {
        return false;
      }
      return true;
    }).toList();

    final effectivePlanType = availablePlanTypes.contains(_selectedPlanType)
        ? _selectedPlanType
        : (availablePlanTypes.contains(PlanType.custom)
            ? PlanType.custom
            : availablePlanTypes.first);

    final planTypeField = DropdownButtonFormField<PlanType>(
      key: ValueKey(effectivePlanType),
      initialValue: effectivePlanType,
      // The chosen type fits the field, however large the text.
      isExpanded: true,
      decoration: const InputDecoration(labelText: 'Plan Type'),
      items: availablePlanTypes.map((t) {
        return DropdownMenuItem(
          value: t,
          child: Row(
            children: [
              Icon(t.icon, color: t.color, size: AppDimensions.iconMd),
              const SizedBox(width: AppSpacing.sm),
              Flexible(child: Text(t.displayName, overflow: TextOverflow.ellipsis)),
            ],
          ),
        );
      }).toList(),
      onChanged: (val) {
        if (val != null) {
          setState(() {
            _selectedPlanType = val;
            _titleController.text = val.displayName;
          });
        }
      },
    );

    final titleField = TextField(
      controller: _titleController,
      decoration: const InputDecoration(labelText: 'Plan Title'),
    );

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              final isCompact = constraints.maxWidth < 600;
              if (isCompact) {
                return Column(
                  children: [
                    planTypeField,
                    const SizedBox(height: AppSpacing.field),
                    titleField,
                  ],
                );
              }
              return Row(
                children: [
                  Expanded(flex: 2, child: planTypeField),
                  const SizedBox(width: AppSpacing.lg),
                  Expanded(flex: 3, child: titleField),
                ],
              );
            },
          ),
          // The order sets: one row, where they used to be a wall of chips
          // above the orders.
          if (orderSetRow != null) ...[
            const SizedBox(height: AppSpacing.md),
            orderSetRow,
          ],
        ],
      ),
    );
  }

  Widget _buildNarrativeCard() {
    final colors = context.colors;
    return AppCard(
      color: colors.inset,
      borderColor: AppColors.tintBorder(colors.accent),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                LucideIcons.sparkles,
                size: AppDimensions.iconSm,
                color: colors.accent,
              ),
              const SizedBox(width: AppSpacing.xsPlus),
              Expanded(
                child: Text(
                  'Narrative Plan Summary',
                  style: context.text.cardTitle.copyWith(color: colors.accent),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              // Its label wraps beside the title at a large text size.
              Flexible(
                child: TextButton(
                  style: AppButtonStyles.dense(),
                  onPressed: () => setState(
                    () => _isNarrativeCustomized = !_isNarrativeCustomized,
                  ),
                  child: Text(
                    _isNarrativeCustomized ? 'Reset Auto-Summary' : 'Edit Text',
                    textAlign: TextAlign.end,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          TextField(
            controller: _narrativeController,
            maxLines: 3,
            decoration: const InputDecoration(
              hintText: 'Auto-generated plan summary...',
            ),
            onChanged: (_) => _isNarrativeCustomized = true,
          ),
        ],
      ),
    );
  }

  /// The workspace header: what is being written, for whom, and Close.
  Widget _buildHeader() {
    final colors = context.colors;
    final patient = widget.patient;
    return LayoutBuilder(
      builder: (context, bar) => DecoratedBox(
        decoration: BoxDecoration(
          color: colors.card,
          border: Border(bottom: BorderSide(color: colors.border)),
        ),
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: bar.maxWidth < AppBreakpoints.compact
                ? AppSpacing.pageCompact
                : AppSpacing.page,
            vertical: AppSpacing.mdPlus,
          ),
          child: Row(
            children: [
              AppIconTile(
                icon: widget.outsidePlan
                    ? LucideIcons.clipboardPlus
                    : _selectedPlanType.icon,
                color: _formHue,
                size: AppIconTileSize.large,
              ),
              const SizedBox(width: AppSpacing.mdPlus),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // The title and the patient wrap rather than cut off a
                    // plan's or a patient's name.
                    Wrap(
                      spacing: AppSpacing.md,
                      runSpacing: AppSpacing.xs,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          widget.outsidePlan
                              ? 'New orders'
                              : widget.addingTo == null
                                  ? 'New Clinical Management Plan'
                                  : 'Add orders to ${widget.addingTo!.displayTitle}',
                          style: context.text.dialogTitle,
                        ),
                        if (patient != null)
                          DecoratedBox(
                            decoration: BoxDecoration(
                              color: colors.fill,
                              borderRadius: AppRadius.buttonAll,
                              border: Border.all(color: colors.borderStrong),
                            ),
                            child: Padding(
                              padding: AppInsets.badge,
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    LucideIcons.user,
                                    size: AppDimensions.iconXs,
                                    color: colors.textMuted,
                                  ),
                                  const SizedBox(width: AppSpacing.xsPlus),
                                  Flexible(
                                    child: Text(
                                      patient.name,
                                      style: context.text.label.copyWith(
                                        color: colors.textPrimary,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: AppSpacing.xs),
                                  Flexible(
                                    child: Text(
                                      '(${patient.age}y, ${patient.gender.name.toUpperCase()})',
                                      style: context.text.caption,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                    // What a plan is for, where there is room for it: on a
                    // phone or at a large text size it took several lines
                    // above the form.
                    LayoutBuilder(
                      builder: (context, constraints) =>
                          constraints.maxWidth / AppDimensions.textFactor(context) <
                                  AppBreakpoints.compact / 2
                              ? const SizedBox.shrink()
                              : Padding(
                                  key: const Key('plan-form-subtitle'),
                                  padding: const EdgeInsets.only(top: AppSpacing.xxs),
                                  child: Text(
                                    'Group multiple clinical actions under one decision point',
                                    style: context.text.bodySmall.copyWith(
                                      color: colors.textMuted,
                                    ),
                                  ),
                                ),
                    ),
                  ],
                ),
              ),
              IconButton(
                icon: const Icon(LucideIcons.x),
                tooltip: 'Close - your draft is kept',
                onPressed: () => _finish(PlanFormExit.keptDraft),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Asks what a plan's orders wait for before they start. Pops the answer,
/// or null when the clinician backs out.
class _HoldUntilDialog extends StatefulWidget {
  const _HoldUntilDialog();

  @override
  State<_HoldUntilDialog> createState() => _HoldUntilDialogState();
}

class _HoldUntilDialogState extends State<_HoldUntilDialog> {
  static const _usual = [
    'On arrival from theatre',
    'On arrival on the ward',
    'On arrival from recovery',
  ];
  final _other = TextEditingController();

  @override
  void dispose() {
    _other.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final other = _other.text.trim();
    return AppDialog(
      title: 'Hold these orders until released',
      icon: LucideIcons.pauseCircle,
      maxWidth: AppDimensions.dialogSmall,
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(
          key: const Key('confirm-hold-until'),
          onPressed: other.isEmpty ? null : () => Navigator.of(context).pop(other),
          child: const Text('Hold'),
        ),
      ],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'They are saved now and start when the ward releases them. '
            'Medications in this plan start as written.',
            style: context.text.body,
          ),
          const SizedBox(height: AppSpacing.md),
          for (final u in _usual)
            ListTile(
              key: Key('hold-until-$u'),
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: const Icon(LucideIcons.pauseCircle, size: AppDimensions.iconMd),
              title: Text(u),
              onTap: () => Navigator.of(context).pop(u),
            ),
          const SizedBox(height: AppSpacing.sm),
          TextField(
            key: const Key('hold-until-other'),
            controller: _other,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              labelText: 'Or until',
              hintText: 'e.g. After the CT',
            ),
          ),
        ],
      ),
    );
  }
}
