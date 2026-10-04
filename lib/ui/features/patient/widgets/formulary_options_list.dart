import 'package:flutter/material.dart';

import '../../../../data/models/drug_product.dart';
import '../../../design_system/design_system.dart';

/// The formulary's matches under a medicine name field, as
/// [DrugFormulary.search] returns them: each drug once, as a heading, and
/// under it the forms to pick from - Paracetamol, then 500 mg tablet and
/// 1 g/100 mL infusion.
class FormularyOptionsList extends StatelessWidget {
  final Iterable<DrugProduct> options;
  final ValueChanged<DrugProduct> onSelected;

  /// The routes to show for a form; all of its routes by default.
  final List<String> Function(DrugProduct)? routesOf;

  const FormularyOptionsList({super.key, required this.options, required this.onSelected, this.routesOf});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final rows = <Widget>[];
    String? drug;
    for (final p in options) {
      if (p.drugKey != drug) {
        drug = p.drugKey;
        rows.add(Padding(
          key: ValueKey('drug-option-heading-$drug'),
          padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.md, AppSpacing.lg, AppSpacing.xxs),
          child: Text(p.genericName.trim(), style: context.text.cardTitle),
        ));
      }
      rows.add(ListTile(
        key: ValueKey('drug-option-${p.id}'),
        dense: true,
        contentPadding: const EdgeInsets.only(left: AppSpacing.xl, right: AppSpacing.lg),
        title: Text(p.formulation.isEmpty ? p.label : p.formulation, style: context.text.clinicalValue),
        subtitle: Text(
          [
            (routesOf?.call(p) ?? p.routes).join(', '),
            if (p.isControlled) 'Controlled',
            if (p.isHighAlert) 'High alert',
            if (p.brandName != null) p.brandName!,
          ].join(' · '),
          style: context.text.caption,
        ),
        onTap: () => onSelected(p),
      ));
    }
    return Align(
      alignment: Alignment.topLeft,
      child: Material(
        elevation: 4,
        color: colors.card,
        borderRadius: BorderRadius.circular(AppRadius.md),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 360, maxWidth: AppDimensions.dialogMedium),
          child: ListView(
            padding: const EdgeInsets.only(bottom: AppSpacing.sm),
            shrinkWrap: true,
            children: rows,
          ),
        ),
      ),
    );
  }
}
