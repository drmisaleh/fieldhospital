import 'package:flutter/material.dart';

import '../../app/theme/app_theme.dart';

/// One pick from a few options, as wrapping chips: every option visible at
/// once, which a dropdown is not, and nothing to scroll at large text.
class AppChoiceGroup<T> extends StatelessWidget {
  final String label;
  final List<T> options;
  final T? value;
  final String Function(T) labelOf;

  /// Null makes the group read-only.
  final ValueChanged<T?>? onChanged;

  /// Whether tapping the picked option clears it.
  final bool clearable;
  final String? keyPrefix;

  const AppChoiceGroup({
    super.key,
    required this.label,
    required this.options,
    required this.value,
    required this.labelOf,
    required this.onChanged,
    this.clearable = false,
    this.keyPrefix,
  });

  @override
  Widget build(BuildContext context) {
    final onChanged = this.onChanged;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: context.text.label),
        const SizedBox(height: AppSpacing.xs),
        Wrap(
          spacing: AppSpacing.xs,
          runSpacing: AppSpacing.xs,
          children: [
            for (final o in options)
              ChoiceChip(
                key: keyPrefix == null
                    ? null
                    : ValueKey('$keyPrefix-${o is Enum ? o.name : o}'),
                label: Text(labelOf(o)),
                selected: o == value,
                onSelected: onChanged == null
                    ? null
                    : (on) => onChanged(on ? o : (clearable ? null : value)),
              ),
          ],
        ),
      ],
    );
  }
}

/// Any number of picks from a few options, as wrapping chips, in the order
/// the options are listed.
class AppMultiChoiceGroup<T> extends StatelessWidget {
  final String label;
  final List<T> options;
  final List<T> values;
  final String Function(T) labelOf;

  /// Null makes the group read-only.
  final ValueChanged<List<T>>? onChanged;
  final String? keyPrefix;

  const AppMultiChoiceGroup({
    super.key,
    required this.label,
    required this.options,
    required this.values,
    required this.labelOf,
    required this.onChanged,
    this.keyPrefix,
  });

  @override
  Widget build(BuildContext context) {
    final onChanged = this.onChanged;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: context.text.label),
        const SizedBox(height: AppSpacing.xs),
        Wrap(
          spacing: AppSpacing.xs,
          runSpacing: AppSpacing.xs,
          children: [
            for (final o in options)
              FilterChip(
                key: keyPrefix == null
                    ? null
                    : ValueKey('$keyPrefix-${o is Enum ? o.name : o}'),
                label: Text(labelOf(o)),
                selected: values.contains(o),
                onSelected: onChanged == null
                    ? null
                    : (on) => onChanged([
                        for (final x in options)
                          if (x == o ? on : values.contains(x)) x,
                      ]),
              ),
          ],
        ),
      ],
    );
  }
}
