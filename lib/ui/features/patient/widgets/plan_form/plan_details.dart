part of '../clinical_plan_form.dart';

/// The plan itself: header, type and title, narrative, hold, and order sets.
extension _PlanDetails on _ClinicalPlanFormState {
  bool get _hasHoldableOrders => _stagedActions.any(
      (a) => a is! MedicationActionOrder && a.actionCategory != ActionCategory.medication);

  Future<void> _chooseHold() async {
    final chosen = await showDialog<String>(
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
      backgroundColor: const Color(0xFF10B981),
      colorText: Colors.white,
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
            backgroundColor: AppColors.tint(q.hue),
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

  Widget _buildPlanMetadataCard(bool isDark, Widget? orderSetRow) {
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
      decoration: InputDecoration(
        labelText: 'Plan Type',
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 12,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
        ),
      ),
      items: availablePlanTypes.map((t) {
        return DropdownMenuItem(
          value: t,
          child: Row(
            children: [
              Icon(t.icon, color: t.color, size: 18),
              const SizedBox(width: 8),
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
      decoration: InputDecoration(
        labelText: 'Plan Title',
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 12,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
        ),
      ),
    );

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
      ),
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
                    const SizedBox(height: 12),
                    titleField,
                  ],
                );
              }
              return Row(
                children: [
                  Expanded(flex: 2, child: planTypeField),
                  const SizedBox(width: 16),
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

  Widget _buildNarrativeCard(bool isDark) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark
            ? const Color(0xFF0F172A)
            : const Color(0xFFEFF6FF),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: AppTheme.actionBright.withValues(alpha: 0.3),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Flexible(
                child: Row(
                  children: [
                    Icon(
                      LucideIcons.sparkles,
                      size: 15,
                      color: AppTheme.action,
                    ),
                    SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        'Narrative Plan Summary',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                          color: AppTheme.action,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              TextButton(
                onPressed: () => setState(
                  () => _isNarrativeCustomized =
                      !_isNarrativeCustomized,
                ),
                child: Text(
                  _isNarrativeCustomized
                      ? 'Reset Auto-Summary'
                      : 'Edit Text',
                  style: const TextStyle(fontSize: 11),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _narrativeController,
            maxLines: 3,
            decoration: InputDecoration(
              hintText: 'Auto-generated plan summary...',
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            onChanged: (_) => _isNarrativeCustomized = true,
          ),
        ],
      ),
    );
  }

  /// The workspace header: what is being written, for whom, and Close.
  Widget _buildHeader(bool isDark) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        border: Border(
          bottom: BorderSide(
            color: isDark
                ? const Color(0xFF334155)
                : const Color(0xFFE2E8F0),
          ),
        ),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: _formHue.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(
              widget.outsidePlan ? LucideIcons.clipboardPlus : _selectedPlanType.icon,
              color: _formHue,
              size: 22,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        widget.outsidePlan
                            ? 'New orders'
                            : widget.addingTo == null
                                ? 'New Clinical Management Plan'
                                : 'Add orders to ${widget.addingTo!.displayTitle}',
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 18,
                        ),
                      ),
                    ),
                    if (widget.patient != null) ...[
                      const SizedBox(width: 12),
                      Flexible(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: isDark
                                ? const Color(0xFF0F172A)
                                : const Color(0xFFF1F5F9),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: isDark
                                  ? const Color(0xFF334155)
                                  : const Color(0xFFCBD5E1),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                LucideIcons.user,
                                size: 13,
                                color: Colors.grey,
                              ),
                              const SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  widget.patient!.name,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                    fontSize: 12,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              const SizedBox(width: 4),
                              Text(
                                '(${widget.patient!.age}y, ${widget.patient!.gender.name.toUpperCase()})',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: isDark
                                      ? Colors.grey[400]
                                      : Colors.grey[600],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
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
                              padding: const EdgeInsets.only(top: 2),
                              child: Text(
                                'Group multiple clinical actions under one decision point',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: isDark ? Colors.grey[400] : Colors.grey[600],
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
    return AlertDialog(
      title: const Text('Hold these orders until released'),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'They are saved now and start when the ward releases them. '
              'Medications in this plan start as written.',
            ),
            const SizedBox(height: 12),
            for (final u in _usual)
              ListTile(
                key: Key('hold-until-$u'),
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: const Icon(LucideIcons.pauseCircle, size: 18),
                title: Text(u),
                onTap: () => Navigator.of(context).pop(u),
              ),
            const SizedBox(height: 8),
            TextField(
              key: const Key('hold-until-other'),
              controller: _other,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                labelText: 'Or until',
                hintText: 'e.g. After the CT',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(
          key: const Key('confirm-hold-until'),
          onPressed: other.isEmpty ? null : () => Navigator.of(context).pop(other),
          child: const Text('Hold'),
        ),
      ],
    );
  }
}
