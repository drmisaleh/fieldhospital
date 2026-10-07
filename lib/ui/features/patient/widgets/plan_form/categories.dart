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
  Widget _buildActionCategoryMenuButton(bool isDark, {bool iconOnly = false}) {
    return Theme(
      data: Theme.of(context).copyWith(
        popupMenuTheme: PopupMenuThemeData(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(
              color: isDark
                  ? const Color(0xFF334155)
                  : const Color(0xFFCBD5E1),
            ),
          ),
          color: isDark ? const Color(0xFF1E293B) : Colors.white,
          elevation: 8,
        ),
      ),
      child: PopupMenuButton<ActionCategory>(
        tooltip: 'Quick Action Menu - Select any clinical action category',
        offset: const Offset(0, 46),
        onSelected: (cat) => _selectCategory(cat),
        child: Container(
          constraints: const BoxConstraints(minHeight: 40),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: _selectedCategory.color.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: _selectedCategory.color.withValues(alpha: 0.55),
              width: 1.5,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                LucideIcons.layoutGrid,
                size: 16,
                color: _selectedCategory.color,
              ),
              if (!iconOnly) ...[
                const SizedBox(width: 8),
                Text(
                  'Quick Select',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                    color: _selectedCategory.color,
                  ),
                ),
              ],
              const SizedBox(width: 4),
              Icon(
                LucideIcons.chevronDown,
                size: 14,
                color: _selectedCategory.color,
              ),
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
            return PopupMenuItem<ActionCategory>(
              value: cat,
              height: 44,
              child: Row(
                children: [
                  Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      color: cat.color.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Icon(cat.icon, color: cat.color, size: 15),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      cat.displayName,
                      style: TextStyle(
                        fontWeight:
                            isCurrent ? FontWeight.bold : FontWeight.w500,
                        fontSize: 13,
                        color: isCurrent ? cat.color : null,
                      ),
                    ),
                  ),
                  if (count > 0) ...[
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: cat.color.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        '$count staged',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                          color: cat.color,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                  ],
                  if (isCurrent)
                    Icon(LucideIcons.check, size: 16, color: cat.color)
                  else
                    const SizedBox(width: 16),
                ],
              ),
            );
          }).toList();
        },
      ),
    );
  }

  Widget _buildActionCategorySelector(bool isDark) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Flexible(
              child: Text(
                'Add Clinical Actions to Plan',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Flexible(
              child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: _selectedCategory.color.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    _selectedCategory.icon,
                    size: 13,
                    color: _selectedCategory.color,
                  ),
                  const SizedBox(width: 5),
                  Flexible(
                    child: Text(
                      _selectedCategory.displayName,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: _selectedCategory.color,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        LayoutBuilder(
          builder: (context, constraints) => Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            // Fixed quick action menu button
            _buildActionCategoryMenuButton(
              isDark,
              iconOnly: constraints.maxWidth / AppDimensions.textFactor(context) < 480,
            ),
            const SizedBox(width: 10),
            // Scrollable action category chips
            Expanded(
              child: SizedBox(
                // A horizontal list needs a height; the chips' label is 14pt.
                height: AppDimensions.forText(context, 40, fontSize: 14),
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
                      padding: const EdgeInsets.only(right: 8),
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
                          size: 15,
                          color: isSelected ? onCategory : cat.color,
                        ),
                        label: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(cat.displayName),
                            if (stagedCount > 0) ...[
                              const SizedBox(width: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 5,
                                  vertical: 1,
                                ),
                                decoration: BoxDecoration(
                                  color: isSelected
                                      ? onCategory.withValues(alpha: 0.3)
                                      : cat.color.withValues(alpha: 0.15),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  '$stagedCount',
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.bold,
                                    color: isSelected
                                        ? onCategory
                                        : cat.color,
                                  ),
                                ),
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

  Widget _buildCategoryFormContainer(bool isDark) {
    final isEditing = _editingActionIndex != null;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: _selectedCategory.color.withValues(
            alpha: isEditing ? 0.6 : 0.35,
          ),
          width: isEditing ? 2 : 1.5,
        ),
        boxShadow: [
          BoxShadow(
            color: _selectedCategory.color.withValues(
              alpha: isEditing ? 0.1 : 0.05,
            ),
            blurRadius: isEditing ? 12 : 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (isEditing) ...[
            Container(
              margin: const EdgeInsets.only(bottom: 14),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: _selectedCategory.color.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: _selectedCategory.color.withValues(alpha: 0.4),
                  width: 1.5,
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    LucideIcons.pencil,
                    size: 16,
                    color: _selectedCategory.color,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Editing Staged ${_selectedCategory.displayName} Action',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                            color: _selectedCategory.color,
                          ),
                        ),
                        Text(
                          'Modify fields below and tap Update to save changes to this staged action.',
                          style: TextStyle(
                            fontSize: 11,
                            color: isDark ? Colors.grey[400] : Colors.grey[600],
                          ),
                        ),
                      ],
                    ),
                  ),
                  OutlinedButton.icon(
                    onPressed: _cancelEditingAction,
                    icon: const Icon(LucideIcons.x, size: 14),
                    label: const Text(
                      'Cancel Edit',
                      style: TextStyle(fontSize: 12),
                    ),
                    style: OutlinedButton.styleFrom(
                      foregroundColor:
                          isDark ? Colors.grey[300] : Colors.grey[700],
                      side: BorderSide(
                        color: isDark
                            ? Colors.grey[600]!
                            : Colors.grey[400]!,
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          _buildCategoryForm(isDark),
          if (_selectedCategory != ActionCategory.medication) ...[
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                if (isEditing) ...[
                  TextButton(
                    onPressed: _cancelEditingAction,
                    child: const Text('Cancel Edit'),
                  ),
                  const SizedBox(width: 8),
                ],
                // Its label wraps on a phone at a large text size.
                Flexible(
                  child: ElevatedButton.icon(
                    onPressed: _addCurrentAction,
                    icon: Icon(
                      isEditing ? LucideIcons.check : LucideIcons.plus,
                      size: 16,
                    ),
                    label: Text(
                      isEditing
                          ? 'Update ${_selectedCategory.displayName} Action'
                          : 'Add ${_selectedCategory.displayName} Action',
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _selectedCategory.color,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 12,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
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

  Widget _buildCategoryForm(bool isDark) {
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
        return _buildDispositionForm(isDark);
    }
  }
}
