part of '../clinical_plan_form.dart';

/// The staged orders, where orders outside a plan go, and the footer.
extension _StagedList on _ClinicalPlanFormState {
  void _revealStaged() {
    final target = _stagedListKey.currentContext;
    if (target == null) return;
    Scrollable.ensureVisible(
      target,
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeOut,
    );
  }

  /// Where orders placed from the order form go: outside any plan, or into
  /// one of the encounter's open plans. Shown only when there is a plan to
  /// choose.
  Widget _buildPlaceIntoChoice() {
    final text = context.text;
    Widget option(String? planId, String label) => ChoiceChip(
          key: Key('place-into-${planId ?? 'outside'}'),
          label: Text(label),
          selected: _placeIntoPlanId == planId,
          onSelected: _isSaving
              ? null
              : (_) => setState(() => _placeIntoPlanId = planId),
        );
    return AppCard(
      key: const Key('place-into-choice'),
      padding: AppInsets.cardDense,
      child: SizedBox(
        width: double.infinity,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Place into', style: text.label),
            const SizedBox(height: AppSpacing.sm),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [
                option(null, ClinicalPlan.orderListTitle),
                for (final p in _openPlans) option(p.id, p.title),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStagedActionsList() {
    final colors = context.colors;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(LucideIcons.listChecks, size: AppDimensions.iconSm),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  widget.outsidePlan
                      ? 'Orders (${_stagedActions.length})'
                      : 'Actions in this Plan (${_stagedActions.length})',
                  style: context.text.cardTitle,
                ),
              ),
              if (_stagedActions.isNotEmpty) ...[
                const SizedBox(width: AppSpacing.sm),
                // Its label wraps beside the title at a large text size.
                Flexible(
                  child: TextButton.icon(
                    onPressed: () => setState(() {
                      _stagedActions.clear();
                      _updateGeneratedNarrative();
                    }),
                    style: TextButton.styleFrom(
                      foregroundColor: colors.danger,
                      visualDensity: VisualDensity.compact,
                    ),
                    icon: const Icon(LucideIcons.trash2, size: AppDimensions.iconXs),
                    label: const Text('Clear All'),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          if (_stagedActions.isEmpty)
            SizedBox(
              width: double.infinity,
              child: AppInset(
                padding: const EdgeInsets.all(AppSpacing.xl),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      LucideIcons.clipboardList,
                      size: AppDimensions.iconXl,
                      color: colors.textFaint,
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    Text(
                      'No actions added yet',
                      textAlign: TextAlign.center,
                      style: context.text.cardTitle.copyWith(
                        color: colors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      'Choose a category, fill in the order and add it, or use an order set.',
                      textAlign: TextAlign.center,
                      style: context.text.bodySmall.copyWith(color: colors.textMuted),
                    ),
                  ],
                ),
              ),
            )
          else
            ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: _stagedActions.length,
              separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.sm),
              itemBuilder: (context, idx) {
                final act = _stagedActions[idx];
                final hue = act.actionCategory.color;
                final isMedAction = act is MedicationActionOrder;
                final isCurrentlyEditing = _editingActionIndex == idx;
                return DecoratedBox(
                  decoration: BoxDecoration(
                    color: isCurrentlyEditing ? AppColors.tint(hue) : colors.inset,
                    borderRadius: AppRadius.insetAll,
                    border: isCurrentlyEditing
                        ? Border.all(color: hue, width: 1.5)
                        : Border.all(color: colors.border),
                  ),
                  child: Padding(
                  padding: AppInsets.cardDense,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          AppIconTile(icon: act.actionCategory.icon, color: hue),
                          const SizedBox(width: AppSpacing.smPlus),
                          Expanded(
                            child: Column(
                              crossAxisAlignment:
                                  CrossAxisAlignment.start,
                              children: [
                                Text(
                                  act.title,
                                  style: context.text.cardTitle.copyWith(
                                    color: isCurrentlyEditing ? hue : null,
                                  ),
                                ),
                                if (act.description != null &&
                                    act.description!.isNotEmpty)
                                  Text(
                                    act.description!,
                                    style: context.text.caption,
                                  ),
                                if (act is LabActionOrder && labTimingSummary(act) != null)
                                  Text(
                                    labTimingSummary(act)!,
                                    key: Key('staged-lab-timing-$idx'),
                                    style: context.text.caption.copyWith(
                                      color: ActionStanding.scheduled.color,
                                    ),
                                  ),
                                // Under the title, not beside it: beside it, with
                                // the two buttons, the title had no room left on
                                // a phone at a large text size.
                                Padding(
                                  padding: const EdgeInsets.only(top: AppSpacing.xs),
                                  child: Wrap(
                                    spacing: AppSpacing.xsPlus,
                                    runSpacing: AppSpacing.xs,
                                    children: [
                                      if (isCurrentlyEditing)
                                        AppBadge(
                                          label: 'Editing',
                                          color: hue,
                                          icon: LucideIcons.pencil,
                                          outlined: true,
                                        ),
                                      AppBadge(
                                        label: act.priority.displayName,
                                        color: act.priority.color,
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: AppSpacing.xs),
                          IconButton(
                            icon: Icon(
                              isCurrentlyEditing
                                  ? LucideIcons.x
                                  : LucideIcons.pencil,
                              size: AppDimensions.iconSm,
                              color: isCurrentlyEditing
                                  ? colors.warning
                                  : colors.textMuted,
                            ),
                            tooltip: isCurrentlyEditing
                                ? 'Cancel Edit'
                                : 'Edit ${act.actionCategory.displayName} Action',
                            onPressed: () {
                              if (isCurrentlyEditing) {
                                _cancelEditingAction();
                              } else {
                                _editStagedAction(idx);
                              }
                            },
                          ),
                          IconButton(
                            icon: Icon(
                              LucideIcons.trash2,
                              size: AppDimensions.iconSm,
                              color: colors.textMuted,
                            ),
                            tooltip: 'Remove Action',
                            onPressed: () => setState(() {
                              if (_editingActionIndex == idx) {
                                _editingActionIndex = null;
                                _editingSurgeryId = null;
                                _clearCategoryInputs(_selectedCategory);
                              } else if (_editingActionIndex != null &&
                                  idx < _editingActionIndex!) {
                                _editingActionIndex = _editingActionIndex! - 1;
                              }
                              _stagedActions.removeAt(idx);
                              _updateGeneratedNarrative();
                            }),
                          ),
                        ],
                      ),
                      if (isMedAction)
                        Padding(
                          padding: const EdgeInsets.only(
                            left: AppSpacing.xxl + AppSpacing.md,
                            top: AppSpacing.xs,
                          ),
                          child: MedicationActionTrailWidget(
                            action: act,
                            compact: true,
                          ),
                        ),
                    ],
                  ),
                  ),
                );
              },
            ),
        ],
      ),
    );
  }

  /// The workspace footer: what is staged, Hold, Save as Template, Discard
  /// and Save.
  Widget _buildFooter() {
    final colors = context.colors;
    return LayoutBuilder(builder: (context, footer) {
      final stagedBesideForm = footer.maxWidth >= AppBreakpoints.split;
      final empty = _stagedActions.isEmpty;
      final hue = _selectedPlanType.color;
      return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.card,
        border: Border(top: BorderSide(color: colors.border)),
      ),
      child: Padding(
      padding: EdgeInsets.symmetric(
        horizontal: footer.maxWidth < AppBreakpoints.compact
            ? AppSpacing.pageCompact
            : AppSpacing.page,
        vertical: AppSpacing.mdPlus,
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          // On a phone or at a large text size the buttons go under the
          // summary and wrap, where in one row they ran off the screen.
          final narrow = constraints.maxWidth / AppDimensions.textFactor(context) < 640;
          // Tapping it brings the staged list into view: on a phone it is
          // under the form, out of sight after an Add.
          final summary = SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: InkWell(
                key: const Key('staged-summary'),
                onTap: empty ? null : _revealStaged,
                borderRadius: AppRadius.buttonAll,
                child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.smPlus,
                  vertical: AppSpacing.xs,
                ),
                  decoration: BoxDecoration(
                    color: empty ? colors.fill : AppColors.tint(hue),
                    borderRadius: AppRadius.buttonAll,
                    border: Border.all(
                      color: empty ? colors.borderStrong : AppColors.tintBorder(hue),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        empty ? LucideIcons.info : LucideIcons.listChecks,
                        size: AppDimensions.iconSm,
                        color: empty ? colors.textMuted : hue,
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Text(
                        empty
                            ? 'No actions staged yet'
                            : '${_stagedActions.length} action${_stagedActions.length == 1 ? '' : 's'} staged',
                        style: context.text.label.copyWith(
                          color: empty ? null : hue,
                        ),
                      ),
                      if (!empty && !stagedBesideForm) ...[
                        const SizedBox(width: AppSpacing.xs),
                        Icon(
                          LucideIcons.chevronDown,
                          size: AppDimensions.iconXs,
                          color: hue,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              );
          // Post-op orders written in theatre wait for the patient. What
          // they wait for wraps rather than being cut off.
          final hold = _hasHoldableOrders
              ? InputChip(
                  key: const Key('plan-hold-toggle'),
                  avatar: const Icon(LucideIcons.pauseCircle, size: AppDimensions.iconSm),
                  label: Text(
                    _holdUntil == null ? 'Hold until released' : 'Held: $_holdUntil',
                  ),
                  selected: _holdUntil != null,
                  onPressed: _isSaving ? null : _chooseHold,
                  onDeleted: _holdUntil == null || _isSaving
                      ? null
                      : () => setState(() => _holdUntil = null),
                )
              : null;
          final buttons = <Widget>[
          if (_stagedActions.isNotEmpty)
            OutlinedButton.icon(
              onPressed: _isSaving ? null : _saveAsTemplate,
              icon: const Icon(LucideIcons.bookmarkPlus, size: AppDimensions.iconSm),
              label: const Text('Save as Template'),
            ),
          // Discard, not Cancel: closing already keeps the draft, so
          // this button is the one that throws it away.
          TextButton(
            key: const Key('plan-discard'),
            onPressed: _isSaving ? null : _confirmDiscard,
            child: const Text('Discard'),
          ),
          FilledButton.icon(
            onPressed: _isSaving ? null : _savePlan,
            icon: _isSaving
                ? SizedBox(
                    width: AppDimensions.iconSm,
                    height: AppDimensions.iconSm,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: colors.onAccent,
                    ),
                  )
                : const Icon(LucideIcons.check, size: AppDimensions.iconMd),
            label: Text(
              widget.outsidePlan
                  ? (_isSaving ? 'Placing...' : 'Place orders')
                  : widget.addingTo == null
                      ? (_isSaving ? 'Dispatching Plan...' : 'Save & Dispatch Plan')
                      : (_isSaving ? 'Adding...' : 'Add to plan'),
            ),
            style: AppButtonStyles.filledIn(_formHue),
          ),
          ];
          if (narrow) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                summary,
                const SizedBox(height: AppSpacing.sm),
                SizedBox(
                  width: double.infinity,
                  child: Wrap(
                    alignment: WrapAlignment.end,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: AppSpacing.sm,
                    runSpacing: AppSpacing.sm,
                    children: [?hold, ...buttons],
                  ),
                ),
              ],
            );
          }
          return Row(
            children: [
              Expanded(child: summary),
              if (hold != null) ...[
                const SizedBox(width: AppSpacing.sm),
                Flexible(child: hold),
              ],
              for (final b in buttons) ...[
                const SizedBox(width: AppSpacing.sm),
                b,
              ],
            ],
          );
        },
      ),
      ),
      );
    });
  }
}
