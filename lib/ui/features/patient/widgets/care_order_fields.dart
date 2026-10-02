import 'package:flutter/material.dart';

import '../../../../app/theme/app_theme.dart';
import '../../../../data/models/care_order_kind.dart';

/// Which care order a nursing instruction is - code status, diet, a device -
/// or a plain instruction ([kind] null). [kinds] are the ones this user may
/// order; the rest are left out rather than refused on save.
class CareKindChips extends StatelessWidget {
  final CareOrderKind? kind;
  final Iterable<CareOrderKind> kinds;
  final ValueChanged<CareOrderKind?> onChanged;

  const CareKindChips({
    super.key,
    required this.kind,
    required this.onChanged,
    this.kinds = CareOrderKind.values,
  });

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: AppSpacing.sm,
      runSpacing: AppSpacing.sm,
      children: [
        for (final k in kinds)
          ChoiceChip(
            key: Key('care-kind-${k.wire}'),
            label: Text(k.label),
            selected: kind == k,
            onSelected: (_) => onChanged(k),
          ),
        ChoiceChip(
          key: const Key('care-kind-other'),
          label: const Text('Other instruction'),
          selected: kind == null,
          onSelected: (_) => onChanged(null),
        ),
      ],
    );
  }
}

/// What one care order says, for its kind. Reports every change as the
/// whole spec; the order's title is built from it (CareSpec.title).
class CareOrderFields extends StatelessWidget {
  final CareSpec spec;
  final ValueChanged<CareSpec> onChanged;

  const CareOrderFields({super.key, required this.spec, required this.onChanged});

  CareSpec _with({
    String? choice,
    List<String>? extras,
    String? limb,
    String? site,
    DateTime? from,
    bool clearFrom = false,
    DateTime? reviewBy,
    int? fluidRestrictionMl,
    bool clearRestriction = false,
    double? flowLpm,
    bool clearFlow = false,
    int? fio2Percent,
    bool clearFio2 = false,
    (int, int)? target,
  }) =>
      CareSpec(
        spec.kind,
        choice: choice ?? spec.choice,
        extras: extras ?? spec.extras,
        limb: limb ?? spec.limb,
        site: site ?? spec.site,
        from: clearFrom ? null : from ?? spec.from,
        reviewBy: reviewBy ?? spec.reviewBy,
        fluidRestrictionMl: clearRestriction ? null : fluidRestrictionMl ?? spec.fluidRestrictionMl,
        flowLpm: clearFlow ? null : flowLpm ?? spec.flowLpm,
        fio2Percent: clearFio2 ? null : fio2Percent ?? spec.fio2Percent,
        spo2Low: target?.$1 ?? spec.spo2Low,
        spo2High: target?.$2 ?? spec.spo2High,
      );

  static const _targets = [(88, 92), (92, 96), (94, 98)];

  @override
  Widget build(BuildContext context) {
    final kind = spec.kind;
    final theme = Theme.of(context);
    final missing = spec.missing;
    final now = DateTime.now();

    Widget section(String label, Widget child) => Padding(
          padding: const EdgeInsets.only(top: AppSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: context.text.label),
              const SizedBox(height: AppSpacing.sm),
              child,
            ],
          ),
        );

    Widget chips(List<Widget> children) =>
        Wrap(spacing: AppSpacing.sm, runSpacing: AppSpacing.sm, children: children);

    Widget reviewChips(String label) => section(
          label,
          chips([
            for (final hours in const [2, 4, 24, 48])
              ChoiceChip(
                key: Key('care-review-$hours'),
                label: Text(hours < 24 ? 'In $hours h' : 'In ${hours ~/ 24} day${hours == 24 ? '' : 's'}'),
                selected: spec.reviewBy != null &&
                    (spec.reviewBy!.difference(now).inMinutes - hours * 60).abs() < 30,
                onSelected: (_) => onChanged(_with(reviewBy: now.add(Duration(hours: hours)))),
              ),
          ]),
        );

    final nextMidnight = DateTime(now.year, now.month, now.day + 1);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (kind.choices.isNotEmpty)
          section(
            kind.label,
            chips([
              for (final o in kind.choices)
                ChoiceChip(
                  key: Key('care-choice-${o.wire}'),
                  label: Text(o.label),
                  selected: spec.choice == o.wire,
                  onSelected: (_) => onChanged(_with(choice: o.wire)),
                ),
            ]),
          ),
        if (kind.extras.isNotEmpty)
          section(
            switch (kind) {
              CareOrderKind.codeStatus => 'Limitations',
              CareOrderKind.isolation => 'Type',
              _ => 'Therapeutic and texture',
            },
            chips([
              for (final o in kind.extras)
                FilterChip(
                  key: Key('care-extra-${o.wire}'),
                  label: Text(o.label),
                  selected: spec.extras.contains(o.wire),
                  onSelected: (on) => onChanged(_with(
                    extras: on
                        ? [...spec.extras, o.wire]
                        : spec.extras.where((e) => e != o.wire).toList(),
                  )),
                ),
            ]),
          ),
        if (kind == CareOrderKind.weightBearing)
          section(
            'Limb',
            chips([
              for (final o in CareOrderKind.limbs)
                ChoiceChip(
                  key: Key('care-limb-${o.wire}'),
                  label: Text(o.label),
                  selected: spec.limb == o.wire,
                  onSelected: (_) => onChanged(_with(limb: o.wire)),
                ),
            ]),
          ),
        if (kind == CareOrderKind.diet && spec.choice == 'npo')
          section(
            'From',
            chips([
              ChoiceChip(
                key: const Key('care-npo-now'),
                label: const Text('Now'),
                selected: spec.from == null,
                onSelected: (_) => onChanged(_with(clearFrom: true)),
              ),
              ChoiceChip(
                key: const Key('care-npo-midnight'),
                label: const Text('Midnight'),
                selected: spec.from == nextMidnight,
                onSelected: (_) => onChanged(_with(from: nextMidnight)),
              ),
            ]),
          ),
        if (kind == CareOrderKind.diet && spec.choice != null && spec.choice != 'npo')
          section(
            'Fluid restriction',
            SizedBox(
              width: 200,
              child: TextFormField(
                key: const Key('care-fluid-restriction-field'),
                initialValue: spec.fluidRestrictionMl?.toString() ?? '',
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(isDense: true, suffixText: 'mL/day', hintText: 'None'),
                onChanged: (v) {
                  final ml = int.tryParse(v.trim());
                  onChanged(ml == null ? _with(clearRestriction: true) : _with(fluidRestrictionMl: ml));
                },
              ),
            ),
          ),
        if (kind == CareOrderKind.oxygen) ...[
          section(
            'Setting',
            Wrap(
              spacing: 12,
              children: [
                SizedBox(
                  width: 140,
                  child: TextFormField(
                    key: const Key('care-flow-field'),
                    initialValue: spec.flowLpm == null ? '' : '${spec.flowLpm}',
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(isDense: true, suffixText: 'L/min', labelText: 'Flow'),
                    onChanged: (v) {
                      final flow = double.tryParse(v.trim());
                      onChanged(flow == null ? _with(clearFlow: true) : _with(flowLpm: flow));
                    },
                  ),
                ),
                SizedBox(
                  width: 120,
                  child: TextFormField(
                    key: const Key('care-fio2-field'),
                    initialValue: spec.fio2Percent?.toString() ?? '',
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(isDense: true, suffixText: '%', labelText: 'FiO2'),
                    onChanged: (v) {
                      final fio2 = int.tryParse(v.trim());
                      onChanged(fio2 == null ? _with(clearFio2: true) : _with(fio2Percent: fio2));
                    },
                  ),
                ),
              ],
            ),
          ),
          section(
            'Target SpO2',
            chips([
              for (final (low, high) in _targets)
                ChoiceChip(
                  key: Key('care-target-$low-$high'),
                  label: Text('$low-$high%'),
                  selected: spec.spo2Low == low && spec.spo2High == high,
                  onSelected: (_) => onChanged(_with(target: (low, high))),
                ),
            ]),
          ),
        ],
        if (kind == CareOrderKind.device)
          section(
            'Where',
            TextFormField(
              key: const Key('care-site-field'),
              initialValue: spec.site ?? '',
              decoration: const InputDecoration(isDense: true, hintText: 'e.g. left forearm'),
              onChanged: (v) => onChanged(_with(site: v)),
            ),
          ),
        if (kind == CareOrderKind.restraint) reviewChips('Review by'),
        if (kind == CareOrderKind.device) reviewChips('Review by (optional)'),
        const SizedBox(height: AppSpacing.md),
        Text(
          missing.isEmpty ? 'Orders: ${spec.title}' : missing.first,
          key: const Key('care-order-preview'),
          style: theme.textTheme.bodySmall?.copyWith(
            color: missing.isEmpty ? null : const Color(0xFFD97706),
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }
}
