import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/models/clinical_action_models.dart';
import '../../../../data/models/imaging_models.dart';
import '../../../design_system/design_system.dart';
import '../../patient/controllers/patient_controller.dart';

/// The imaging catalog as the ordering screens read it: the site's, once it
/// has loaded, or the built-in list until then and where there is no
/// controller (a widget under test).
List<ImagingStudy> imagingCatalogNow() {
  if (Get.isRegistered<PatientController>()) {
    final site = Get.find<PatientController>().imagingCatalog;
    if (site.isNotEmpty) return site.toList();
  }
  return BuiltInImagingCatalog.standard;
}

/// The active study [code] names, or null when the catalog has none or it
/// has been taken off: a preset of a withdrawn study is not offered.
ImagingStudy? imagingStudyFor(String code) {
  for (final s in imagingCatalogNow()) {
    if (s.code == code) return s.isActive ? s : null;
  }
  return null;
}

/// The studies a clinician may request, in catalog order: the active ones
/// not recorded by the examining doctor at the bedside (eFAST), which are
/// recorded rather than asked for.
List<ImagingStudy> requestableImagingStudies() =>
    imagingCatalogNow().where((s) => s.isActive && !s.pointOfCare).toList()
      ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));

/// [orders], each imaging order written by modality and site - from a plan
/// template, a preset of before the catalog - given the catalog study they
/// name, so it goes where that study goes: a template's "CT Abdomen &
/// Pelvis" is a referral here. One the catalog has no study for is left as
/// it was.
List<ClinicalAction> attachImagingStudies(List<ClinicalAction> orders) {
  if (!orders.any((a) => a is RadiologyActionOrder && a.studyCode == null)) return orders;
  final catalog = imagingCatalogNow();
  return [
    for (final a in orders)
      if (a is RadiologyActionOrder && a.studyCode == null)
        switch (ImagingStudy.matchLegacy(a.modality, a.bodySite, catalog)) {
          final study? when study.isActive => parseClinicalActionFromMap({
              ...a.toMap(),
              ...a.carriedDetails,
              'studyCode': study.code,
              'performedBy': study.performedBy.dbValue,
              'availability': study.availability.dbValue,
              'referralFacility': ?study.referralFacility,
              'contrast': a.contrast && study.contrastAvailable,
              'tests': [study.name],
            }),
          _ => a,
        }
      else
        a,
  ];
}

/// Where a one-tap preset's study is done, when the catalog has it available
/// at the bedside: asked as the order form asks with its Bedside checkbox, so
/// no preset decides it alone. True at the bedside, false in the
/// department, null when the orderer backs out - nothing is placed then.
Future<bool?> askBedside(BuildContext context, ImagingStudy study, {String? forWhom}) =>
    showDialog<bool>(
      context: context,
      builder: (ctx) => AppDialog(
        key: const Key('bedside-choice'),
        title: 'Where is ${study.name} done?',
        subtitle: forWhom,
        icon: LucideIcons.bed,
        maxWidth: AppDimensions.dialogMedium,
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Cancel')),
          OutlinedButton(
            key: const Key('bedside-choice-department'),
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('In the department'),
          ),
          FilledButton.icon(
            key: const Key('bedside-choice-bedside'),
            icon: const Icon(LucideIcons.bed, size: AppDimensions.iconSm),
            onPressed: () => Navigator.of(ctx).pop(true),
            label: const Text('At the bedside'),
          ),
        ],
        child: Text(
          "At the patient's bed with the portable machine, booked for a time - or in the "
          'department, as the patient arrives.',
          style: ctx.text.body,
        ),
      ),
    );

/// "X-ray · radiographer · available bedside": where an order of [s] goes.
String imagingStudyRoute(ImagingStudy s) => [
      s.modality.label,
      if (s.isReferral)
        'referred${s.referralFacility == null ? '' : ' to ${s.referralFacility}'}'
      else if (s.isDoctorPerformed)
        'performed by a doctor'
      else
        'radiographer',
      if (s.portableCapable) 'available bedside',
    ].join(' · ');

/// Picks a study from the catalog by typing any part of its name, region or
/// modality. Each suggestion says who performs the study and whether it is
/// referred, so the choice is made knowing where the order will go.
class ImagingStudyPicker extends StatelessWidget {
  const ImagingStudyPicker({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.onPicked,
    this.studies,
    this.fieldKey = const Key('imaging-study'),
    this.errorText,
    this.label = 'Study *',
    this.onChanged,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final ValueChanged<ImagingStudy> onPicked;

  /// What is offered; the requestable studies when null.
  final List<ImagingStudy>? studies;
  final Key fieldKey;
  final String? errorText;
  final String label;

  /// Called as the field is typed in, before anything is picked.
  final ValueChanged<String>? onChanged;

  static bool _matches(ImagingStudy s, String q) =>
      s.name.toLowerCase().contains(q) ||
      s.modality.label.toLowerCase().contains(q) ||
      (s.bodyRegion?.toLowerCase().contains(q) ?? false) ||
      s.code.contains(q);

  @override
  Widget build(BuildContext context) {
    final options = studies ?? requestableImagingStudies();
    return LayoutBuilder(
      builder: (context, constraints) => RawAutocomplete<ImagingStudy>(
        textEditingController: controller,
        focusNode: focusNode,
        displayStringForOption: (s) => s.name,
        optionsBuilder: (value) {
          final q = value.text.trim().toLowerCase();
          return q.isEmpty ? options : options.where((s) => _matches(s, q));
        },
        onSelected: onPicked,
        fieldViewBuilder: (context, controller, focusNode, _) => TextField(
          key: fieldKey,
          controller: controller,
          focusNode: focusNode,
          onChanged: onChanged,
          decoration: InputDecoration(
            labelText: label,
            hintText: 'Type a study, region or modality',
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
                maxHeight: AppDimensions.scaled(context, 320),
              ),
              child: ListView(
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
                shrinkWrap: true,
                children: [
                  for (final s in shown)
                    ListTile(
                      key: Key('imaging-study-option-${s.code}'),
                      dense: true,
                      title: Text(s.name),
                      subtitle: Text(imagingStudyRoute(s), style: context.text.caption),
                      onTap: () => onSelected(s),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The choices an order of [study] still needs: the side, bedside or
/// department, contrast, and - for a referral - the receiving hospital. Only
/// what the study allows is shown.
class ImagingStudyOptions extends StatelessWidget {
  const ImagingStudyOptions({
    super.key,
    required this.study,
    required this.laterality,
    required this.onLaterality,
    required this.portable,
    required this.onPortable,
    required this.contrast,
    required this.onContrast,
    required this.facilityController,
    this.lateralityError,
  });

  final ImagingStudy study;
  final String? laterality;
  final ValueChanged<String?> onLaterality;
  final bool portable;
  final ValueChanged<bool> onPortable;
  final bool contrast;
  final ValueChanged<bool> onContrast;
  final TextEditingController facilityController;
  final String? lateralityError;

  static const sides = ['Left', 'Right', 'Bilateral'];

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final s = study;
    final where = s.isReferral
        ? 'Not done here: the patient is referred to another hospital for it.'
        : s.isDoctorPerformed
            ? 'Performed by a doctor, not the radiology department.'
            : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (where != null)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.sm),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  s.isReferral ? LucideIcons.truck : LucideIcons.stethoscope,
                  size: AppDimensions.iconSm,
                  color: s.isReferral ? colors.warningStrong : colors.info,
                ),
                const SizedBox(width: AppSpacing.xs),
                Expanded(
                  child: Text(where, key: const Key('imaging-study-route'), style: context.text.bodySmall),
                ),
              ],
            ),
          ),
        if (s.instructions != null)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.sm),
            child: Text(s.instructions!, style: context.text.helper),
          ),
        if (s.requiresLaterality) ...[
          Text('Side *', style: context.text.label),
          const SizedBox(height: AppSpacing.xs),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              for (final side in sides)
                ChoiceChip(
                  key: Key('imaging-side-$side'),
                  label: Text(side, softWrap: true),
                  selected: laterality == side,
                  showCheckmark: false,
                  onSelected: (on) => onLaterality(on ? side : null),
                ),
            ],
          ),
          if (lateralityError != null)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.xs),
              child: Text(lateralityError!, style: context.text.error),
            ),
          const SizedBox(height: AppSpacing.sm),
        ],
        // Asked only of a study the catalog has available at the bedside:
        // done at the patient's bed, or in the department. Unticked, it is
        // the department's.
        if (s.portableCapable)
          // Its own surface: the order forms set this on a tinted card,
          // which would hide the tile's ink.
          Material(
            type: MaterialType.transparency,
            child: CheckboxListTile(
            key: const Key('imaging-portable'),
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            secondary: const Icon(LucideIcons.bed, size: AppDimensions.iconSm),
            title: const Text('Bedside'),
            subtitle: Text(
              "Done at the patient's bed, and booked for a time; otherwise in the department.",
              style: context.text.helper,
            ),
            value: portable,
            onChanged: (v) => onPortable(v ?? false),
          ),
          ),
        if (s.contrastAvailable)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: FilterChip(
              key: const Key('imaging-contrast'),
              label: const Text('With contrast', softWrap: true),
              selected: contrast,
              onSelected: onContrast,
            ),
          ),
        if (s.isReferral) ...[
          const SizedBox(height: AppSpacing.md),
          TextField(
            key: const Key('imaging-referral-facility'),
            controller: facilityController,
            decoration: const InputDecoration(
              labelText: 'Referred to',
              hintText: 'The hospital that will do the study',
              isDense: true,
            ),
          ),
        ],
      ],
    );
  }
}
