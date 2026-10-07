part of '../clinical_plan_form.dart';

/// Choosing the order section, and the card that holds its form.
extension _OrderCategories on _ClinicalPlanFormState {
  void _selectCategory(ActionCategory cat) {
    setState(() {
      _clearAddError();
      _selectedCategory = cat;
      if (cat == ActionCategory.disposition) {
        _autoSelectDispositionPlan();
      }
    });
    widget.onSectionChanged?.call(cat);
  }

  /// [iconOnly] on a phone or at a large text size: the menu's icon, which
  /// its tooltip names, leaves the category chips room beside it.
  Widget _buildActionCategoryMenuButton({bool iconOnly = false}) {
    final hue = _selectedCategory.color;
    return PopupMenuButton<ActionCategory>(
      tooltip: 'Quick Action Menu - Select any clinical action category',
      // Under the button, however tall the text makes it.
      position: PopupMenuPosition.under,
      offset: const Offset(0, AppSpacing.xsPlus),
      onSelected: (cat) => _selectCategory(cat),
      child: Container(
        constraints: const BoxConstraints(minHeight: AppDimensions.minControlHeight),
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
        decoration: BoxDecoration(
          color: AppColors.tint(hue),
          borderRadius: AppRadius.buttonAll,
          border: Border.all(color: AppColors.tintBorder(hue), width: 1.5),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(LucideIcons.layoutGrid, size: AppDimensions.iconSm, color: hue),
            if (!iconOnly) ...[
              const SizedBox(width: AppSpacing.sm),
              Text(
                'Quick Select',
                style: context.text.cardTitle.copyWith(color: hue),
              ),
            ],
            const SizedBox(width: AppSpacing.xs),
            Icon(LucideIcons.chevronDown, size: AppDimensions.iconXs, color: hue),
          ],
        ),
      ),
      itemBuilder: (context) {
        final categories = ActionCategory.values
            .where((cat) => cat != ActionCategory.referral)
            .toList();
        return categories.map((cat) {
          final isCurrent = cat == _selectedCategory;
          final count = _stagedActions
              .where((a) => a.actionCategory == cat)
              .length;
          // No fixed height: the row grows with the text.
          return PopupMenuItem<ActionCategory>(
            value: cat,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
              child: Row(
                children: [
                  AppIconTile(
                    icon: cat.icon,
                    color: cat.color,
                    size: AppIconTileSize.small,
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Text(
                      cat.displayName,
                      style: context.text.body.copyWith(
                        fontWeight: isCurrent ? FontWeight.bold : FontWeight.w500,
                        color: isCurrent ? cat.color : null,
                      ),
                    ),
                  ),
                  if (count > 0) ...[
                    const SizedBox(width: AppSpacing.xsPlus),
                    Flexible(
                      child: AppBadge(label: '$count staged', color: cat.color),
                    ),
                    const SizedBox(width: AppSpacing.xsPlus),
                  ],
                  if (isCurrent)
                    Icon(LucideIcons.check, size: AppDimensions.iconSm, color: cat.color)
                  else
                    const SizedBox(width: AppDimensions.iconSm),
                ],
              ),
            ),
          );
        }).toList();
      },
    );
  }

  Widget _buildActionCategorySelector() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Add Clinical Actions to Plan',
                style: context.text.cardTitle,
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Flexible(
              child: AppBadge(
                label: _selectedCategory.displayName,
                color: _selectedCategory.color,
                icon: _selectedCategory.icon,
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.smPlus),
        LayoutBuilder(
          builder: (context, constraints) => Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            // Fixed quick action menu button
            _buildActionCategoryMenuButton(
              iconOnly: constraints.maxWidth / AppDimensions.textFactor(context) < 480,
            ),
            const SizedBox(width: AppSpacing.smPlus),
            // Scrollable action category chips
            Expanded(
              child: SizedBox(
                // A horizontal list needs a height; the chips' label is body
                // text, forText's default.
                height: AppDimensions.forText(context, AppDimensions.minControlHeight),
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  // External referral is a disposition order to
                  // referToHospital, chosen inside the Disposition /
                  // Referral form, so it has no chip of its own.
                  children: ActionCategory.values
                      .where((cat) => cat != ActionCategory.referral)
                      .map((cat) {
                    final isSelected = cat == _selectedCategory;
                    final onCategory = context.colors.onAccent;
                    final stagedCount = _stagedActions
                        .where((a) => a.actionCategory == cat)
                        .length;
                    return Padding(
                      padding: const EdgeInsets.only(right: AppSpacing.sm),
                      child: ChoiceChip(
                        color: AppChip.fill(context, selected: cat.color),
                        // On the category's fill the label is light, as its
                        // icon is: the theme's dark label vanished on the
                        // slate of Disposition.
                        labelStyle: isSelected
                            ? TextStyle(color: onCategory)
                            : null,
                        avatar: Icon(
                          cat.icon,
                          size: AppDimensions.iconSm,
                          color: isSelected ? onCategory : cat.color,
                        ),
                        label: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(cat.displayName),
                            if (stagedCount > 0) ...[
                              const SizedBox(width: AppSpacing.xsPlus),
                              AppBadge(
                                label: '$stagedCount',
                                color: isSelected ? onCategory : cat.color,
                              ),
                            ],
                          ],
                        ),
                        selected: isSelected,
                        onSelected: (_) => _selectCategory(cat),
                      ),
                    );
                  }).toList(),
                ),
              ),
            ),
          ],
          ),
        ),
      ],
    );
  }

  Widget _buildCategoryFormContainer() {
    final isEditing = _editingActionIndex != null;
    final hue = _selectedCategory.color;
    return AppCard(
      // The section's hue frames its form; stronger while a staged order is
      // being edited in it.
      borderColor: isEditing ? hue : AppColors.tintBorder(hue),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (isEditing) ...[
            DecoratedBox(
              decoration: BoxDecoration(
                color: AppColors.tint(hue),
                borderRadius: AppRadius.insetAll,
                border: Border.all(color: AppColors.tintBorder(hue)),
              ),
              child: Padding(
                padding: AppInsets.cardDense,
                child: Row(
                  children: [
                    Icon(LucideIcons.pencil, size: AppDimensions.iconSm, color: hue),
                    const SizedBox(width: AppSpacing.smPlus),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Editing Staged ${_selectedCategory.displayName} Action',
                            style: context.text.cardTitle.copyWith(color: hue),
                          ),
                          Text(
                            'Modify fields below and tap Update to save changes to this staged action.',
                            style: context.text.caption,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    // Its label wraps beside the text at a large text size.
                    Flexible(
                      child: OutlinedButton.icon(
                        onPressed: _cancelEditingAction,
                        icon: const Icon(LucideIcons.x, size: AppDimensions.iconXs),
                        label: const Text('Cancel Edit'),
                        style: AppButtonStyles.dense(),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.mdPlus),
          ],
          _buildCategoryForm(),
          if (_selectedCategory != ActionCategory.medication) ...[
            const SizedBox(height: AppSpacing.lg),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                if (isEditing) ...[
                  TextButton(
                    onPressed: _cancelEditingAction,
                    child: const Text('Cancel Edit'),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                ],
                // Its label wraps on a phone at a large text size.
                Flexible(
                  child: FilledButton.icon(
                    onPressed: _addCurrentAction,
                    icon: Icon(
                      isEditing ? LucideIcons.check : LucideIcons.plus,
                      size: AppDimensions.iconSm,
                    ),
                    label: Text(
                      isEditing
                          ? 'Update ${_selectedCategory.displayName} Action'
                          : 'Add ${_selectedCategory.displayName} Action',
                    ),
                    style: AppButtonStyles.filledIn(hue),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  /// The order form's hue: the accent for orders, the plan type's for a plan.
  Color get _formHue =>
      widget.outsidePlan ? context.colors.accent : _selectedPlanType.color;

  Widget _buildCategoryForm() {
    switch (_selectedCategory) {
      case ActionCategory.laboratory:
        return _buildLabForm();

      case ActionCategory.radiology:
        return _buildImagingForm();

      case ActionCategory.medication:
        return _buildMedicationForm();

      case ActionCategory.procedure:
        return _buildProcedureForm();

      case ActionCategory.bedsideIntervention:
        return _buildBedsideForm();

      case ActionCategory.consultation:
        return _buildConsultForm();

      case ActionCategory.surgery:
        return _buildSurgeryForm();

      case ActionCategory.monitoring:
        return _buildMonitoringForm();

      case ActionCategory.nursingInstruction:
        return _buildNursingForm();

      case ActionCategory.followUp:
        return _buildFollowUpForm();

      // The referral chip opens the disposition form (referToHospital).
      case ActionCategory.referral:
      case ActionCategory.disposition:
        return _buildDispositionForm();
    }
  }
}
