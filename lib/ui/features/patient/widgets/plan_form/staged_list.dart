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
    final colors = context.colors;
    final text = context.text;
    Widget option(String? planId, String label) => ChoiceChip(
          key: Key('place-into-${planId ?? 'outside'}'),
          label: Text(label),
          selected: _placeIntoPlanId == planId,
          onSelected: _isSaving
              ? null
              : (_) => setState(() => _placeIntoPlanId = planId),
        );
    return Container(
      key: const Key('place-into-choice'),
      width: double.infinity,
      padding: AppInsets.cardDense,
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: AppRadius.cardAll,
        border: Border.all(color: colors.border),
      ),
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
    );
  }

  Widget _buildStagedActionsList(bool isDark) {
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
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: Row(
                  children: [
                    const Icon(LucideIcons.listChecks, size: 16),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        widget.outsidePlan
                            ? 'Orders (${_stagedActions.length})'
                            : 'Actions in this Plan (${_stagedActions.length})',
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 14,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (_stagedActions.isNotEmpty)
                TextButton.icon(
                  onPressed: () => setState(() {
                    _stagedActions.clear();
                    _updateGeneratedNarrative();
                  }),
                  icon: const Icon(
                    LucideIcons.trash2,
                    size: 14,
                    color: Colors.red,
                  ),
                  label: const Text(
                    'Clear All',
                    style: TextStyle(color: Colors.red, fontSize: 12),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          if (_stagedActions.isEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: isDark
                    ? const Color(0xFF0F172A)
                    : const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: isDark
                      ? const Color(0xFF334155)
                      : const Color(0xFFE2E8F0),
                ),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    LucideIcons.clipboardList,
                    size: 28,
                    color: isDark ? Colors.grey[500] : Colors.grey[400],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'No actions added yet',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: isDark ? Colors.grey[300] : Colors.grey[700],
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Choose a category, fill in the order and add it, or use an order set.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 12,
                      color: isDark ? Colors.grey[400] : Colors.grey[600],
                    ),
                  ),
                ],
              ),
            )
          else
            ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: _stagedActions.length,
              separatorBuilder: (_, _) => const SizedBox(height: 8),
              itemBuilder: (context, idx) {
                final act = _stagedActions[idx];
                final isMedAction = act is MedicationActionOrder;
                final isCurrentlyEditing = _editingActionIndex == idx;
                return Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: isCurrentlyEditing
                        ? act.actionCategory.color.withValues(
                            alpha: isDark ? 0.16 : 0.08,
                          )
                        : (isDark
                            ? const Color(0xFF0F172A)
                            : const Color(0xFFF8FAFC)),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: isCurrentlyEditing
                          ? act.actionCategory.color
                          : (isDark
                              ? const Color(0xFF334155)
                              : const Color(0xFFE2E8F0)),
                      width: isCurrentlyEditing ? 1.5 : 1.0,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: act.actionCategory.color.withValues(
                                alpha: 0.15,
                              ),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Icon(
                              act.actionCategory.icon,
                              color: act.actionCategory.color,
                              size: 16,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment:
                                  CrossAxisAlignment.start,
                              children: [
                                Text(
                                  act.title,
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 13,
                                    color: isCurrentlyEditing
                                        ? act.actionCategory.color
                                        : null,
                                  ),
                                ),
                                if (act.description != null &&
                                    act.description!.isNotEmpty)
                                  Text(
                                    act.description!,
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: isDark
                                          ? Colors.grey[400]
                                          : Colors.grey[600],
                                    ),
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
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 6,
                                            vertical: 2,
                                          ),
                                          decoration: BoxDecoration(
                                            color: act.actionCategory.color.withValues(
                                              alpha: 0.2,
                                            ),
                                            borderRadius: BorderRadius.circular(4),
                                            border: Border.all(
                                              color: act.actionCategory.color,
                                              width: 0.8,
                                            ),
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Icon(
                                                LucideIcons.pencil,
                                                size: 10,
                                                color: act.actionCategory.color,
                                              ),
                                              const SizedBox(width: 3),
                                              Text(
                                                'Editing',
                                                style: TextStyle(
                                                  color: act.actionCategory.color,
                                                  fontSize: 10,
                                                  fontWeight: FontWeight.bold,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 3,
                                        ),
                                        decoration: BoxDecoration(
                                          color: act.priority.color.withValues(
                                            alpha: 0.15,
                                          ),
                                          borderRadius: BorderRadius.circular(6),
                                        ),
                                        child: Text(
                                          act.priority.displayName,
                                          style: TextStyle(
                                            color: act.priority.color,
                                            fontSize: 10,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 4),
                          IconButton(
                            icon: Icon(
                              isCurrentlyEditing
                                  ? LucideIcons.x
                                  : LucideIcons.pencil,
                              size: 15,
                              color: isCurrentlyEditing
                                  ? Colors.orange
                                  : (isDark
                                      ? const Color(0xFF94A3B8)
                                      : const Color(0xFF64748B)),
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
                            icon: const Icon(
                              LucideIcons.trash2,
                              size: 15,
                              color: Colors.grey,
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
                          padding: const EdgeInsets.only(left: 44, top: 4),
                          child: MedicationActionTrailWidget(
                            action: act,
                            compact: true,
                          ),
                        ),
                    ],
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
  Widget _buildFooter(bool isDark) {
    return LayoutBuilder(builder: (context, footer) {
      final stagedBesideForm = footer.maxWidth >= AppBreakpoints.split;
      return Container(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        border: Border(
          top: BorderSide(
            color: isDark
                ? const Color(0xFF334155)
                : const Color(0xFFE2E8F0),
          ),
        ),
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
                onTap: _stagedActions.isEmpty ? null : _revealStaged,
                borderRadius: AppRadius.buttonAll,
                child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                  decoration: BoxDecoration(
                    color: _stagedActions.isEmpty
                        ? (isDark
                            ? const Color(0xFF334155)
                            : const Color(0xFFF1F5F9))
                        : _selectedPlanType.color.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: _stagedActions.isEmpty
                          ? (isDark
                              ? const Color(0xFF475569)
                              : const Color(0xFFCBD5E1))
                          : _selectedPlanType.color.withValues(alpha: 0.4),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        _stagedActions.isEmpty
                            ? LucideIcons.info
                            : LucideIcons.listChecks,
                        size: 15,
                        color: _stagedActions.isEmpty
                            ? Colors.grey
                            : _selectedPlanType.color,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        _stagedActions.isEmpty
                            ? 'No actions staged yet'
                            : '${_stagedActions.length} action${_stagedActions.length == 1 ? '' : 's'} staged',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: _stagedActions.isEmpty
                              ? (isDark
                                  ? Colors.grey[400]
                                  : Colors.grey[600])
                              : _selectedPlanType.color,
                        ),
                      ),
                      if (_stagedActions.isNotEmpty && !stagedBesideForm) ...[
                        const SizedBox(width: AppSpacing.xs),
                        Icon(
                          LucideIcons.chevronDown,
                          size: AppDimensions.iconXs,
                          color: _selectedPlanType.color,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              );
          final actions = <Widget>[
          // Post-op orders written in theatre wait for the patient.
          if (_hasHoldableOrders)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: InputChip(
                key: const Key('plan-hold-toggle'),
                avatar: const Icon(LucideIcons.pauseCircle, size: 16),
                label: Text(
                  _holdUntil == null ? 'Hold until released' : 'Held: $_holdUntil',
                  overflow: TextOverflow.ellipsis,
                ),
                selected: _holdUntil != null,
                onPressed: _isSaving ? null : _chooseHold,
                onDeleted: _holdUntil == null || _isSaving
                    ? null
                    : () => setState(() => _holdUntil = null),
              ),
            ),
          if (_stagedActions.isNotEmpty) ...[
            OutlinedButton.icon(
              onPressed: _isSaving ? null : _saveAsTemplate,
              icon: const Icon(LucideIcons.bookmarkPlus, size: 16),
              label: const Text('Save as Template'),
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
              ),
            ),
            const SizedBox(width: 8),
          ],
          // Discard, not Cancel: closing already keeps the draft, so
          // this button is the one that throws it away.
          TextButton(
            key: const Key('plan-discard'),
            onPressed: _isSaving ? null : _confirmDiscard,
            child: const Text('Discard'),
          ),
          const SizedBox(width: 12),
          ElevatedButton.icon(
            onPressed: _isSaving ? null : _savePlan,
            icon: _isSaving
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Icon(LucideIcons.check, size: 18),
            label: Text(
              widget.outsidePlan
                  ? (_isSaving ? 'Placing...' : 'Place orders')
                  : widget.addingTo == null
                      ? (_isSaving ? 'Dispatching Plan...' : 'Save & Dispatch Plan')
                      : (_isSaving ? 'Adding...' : 'Add to plan'),
            ),
            style: ElevatedButton.styleFrom(
              backgroundColor: _formHue,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(
                horizontal: 20,
                vertical: 12,
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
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
                    children: [
                      for (final w in actions)
                        if (w is! SizedBox) w,
                    ],
                  ),
                ),
              ],
            );
          }
          return Row(
            children: [
              Expanded(child: summary),
              ...actions,
            ],
          );
        },
      ),
      );
    });
  }
}
