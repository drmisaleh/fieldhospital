part of '../clinical_plan_form.dart';

/// Field layouts the order sections share.
extension _PlanFormFields on _ClinicalPlanFormState {
  /// One priority choice for an order: every level in view, at a size that
  /// reads, the chosen one in its colour. Laboratory and imaging each had
  /// their own small-print row of the same chips. None is chosen until the
  /// clinician picks one, and the order is not added without it.
  Widget _priorityChoice(
    String keyPrefix,
    ActionPriority? value,
    ValueChanged<ActionPriority> onChanged,
  ) =>
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Priority *', style: context.text.label),
          // What Add found missing, in place of the hint.
          if (_errorText('$keyPrefix-priority', stillMissing: value == null) case final error?)
            Text(error, key: Key('add-error-$keyPrefix-priority'), style: context.text.error)
          else if (value == null)
            Text(
              'Choose one',
              key: Key('$keyPrefix-priority-unset'),
              style: context.text.helper,
            ),
          const SizedBox(height: AppSpacing.xs),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              for (final p in ActionPriority.values)
                ChoiceChip(
                  key: Key('$keyPrefix-priority-${p.name}'),
                  label: Text(p.displayName),
                  selected: value == p,
                  showCheckmark: false,
                  color: AppChip.fill(context, selected: AppColors.tint(p.color)),
                  side: BorderSide(color: value == p ? p.color : context.colors.borderStrong),
                  labelStyle: value == p
                      ? TextStyle(color: p.color, fontWeight: FontWeight.w600)
                      : null,
                  onSelected: (_) => onChanged(p),
                ),
            ],
          ),
        ],
      );

  /// A field that lists [options] as it is used and narrows them as it is
  /// typed in, and keeps anything else as typed: Enter does not swap what was
  /// typed for a suggestion.
  Widget _suggestingField({
    required Key fieldKey,
    String optionKeyPrefix = 'suggestion',
    required TextEditingController controller,
    required FocusNode focusNode,
    required String label,
    required String hint,
    required List<String> options,
    ValueChanged<String>? onPicked,
    String? errorText,
  }) =>
      LayoutBuilder(
        builder: (context, constraints) => RawAutocomplete<String>(
          textEditingController: controller,
          focusNode: focusNode,
          optionsBuilder: (value) {
            final q = value.text.trim().toLowerCase();
            if (q.isEmpty) return options;
            return options.where((o) => o.toLowerCase().contains(q));
          },
          onSelected: (picked) => setState(() => onPicked?.call(picked)),
          fieldViewBuilder: (context, controller, focusNode, _) => TextField(
            key: fieldKey,
            controller: controller,
            focusNode: focusNode,
            decoration: InputDecoration(
              labelText: label,
              hintText: hint,
              errorText: errorText,
              suffixIcon: const Icon(LucideIcons.chevronDown, size: AppDimensions.iconSm),
            ),
          ),
          optionsViewBuilder: (context, onSelected, shown) => Align(
            alignment: Alignment.topLeft,
            child: Material(
              elevation: 4,
              color: context.colors.card,
              borderRadius: AppRadius.inputAll,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: constraints.maxWidth,
                  maxHeight: AppDimensions.scaled(context, 280),
                ),
                child: ListView(
                  padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
                  shrinkWrap: true,
                  children: [
                    for (final o in shown)
                      ListTile(
                        key: Key('$optionKeyPrefix-$o'),
                        dense: true,
                        title: Text(o),
                        onTap: () => onSelected(o),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );

  /// A titled group of a section's fields, set apart by space and its
  /// title rather than a bordered box of its own; [trailing] beside the
  /// title, as a Select all.
  Widget _formGroup(
    String title,
    List<Widget> children, {
    Widget? trailing,
    bool first = false,
  }) =>
      Padding(
        padding: EdgeInsets.only(top: first ? 0 : AppSpacing.xl),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // The title, and what goes with it beside it or - with no room
            // left for the title - under it.
            SizedBox(
              width: double.infinity,
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: AppSpacing.sm,
                children: [Text(title, style: context.text.label), ?trailing],
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            ...children,
          ],
        ),
      );

  /// Two fields side by side where they fit, one under the other on a
  /// phone or at a large text size. [besideFlex] false keeps the second at
  /// its own width - a button beside a field.
  Widget _fieldsSideBySide(Widget first, Widget second, {bool besideFlex = true}) =>
      LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth / AppDimensions.textFactor(context) < 480) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [first, const SizedBox(height: AppSpacing.sm), second],
            );
          }
          return Row(
            children: [
              Expanded(child: first),
              const SizedBox(width: AppSpacing.md),
              besideFlex ? Expanded(child: second) : second,
            ],
          );
        },
      );

  /// A field and what goes beside it - a checkbox, a chip: side by side
  /// where they fit, the second under the first on a phone or at a large
  /// text size, where beside it the field had no room left.
  Widget _fieldBeside(Widget field, Widget beside) => LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth / AppDimensions.textFactor(context) < 420) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [field, const SizedBox(height: AppSpacing.sm), beside],
            );
          }
          return Row(
            children: [
              Expanded(child: field),
              const SizedBox(width: AppSpacing.sm),
              // Bounded, so what is beside the field may wrap its own label.
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: constraints.maxWidth / 2),
                child: beside,
              ),
            ],
          );
        },
      );
}
