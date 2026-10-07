part of '../clinical_plan_form.dart';

/// The imaging section: modality, site, indication and contrast.
extension _ImagingSection on _ClinicalPlanFormState {
  static const _imagingModalities = [
    'X-ray',
    'CT',
    'Ultrasound / FAST',
    'MRI',
    'Echocardiography',
  ];

  static const _commonBodySites = [
    'Chest (AP/Lat)',
    'Abdomen Acute',
    'Pelvis',
    'Head / Brain',
    'Cervical Spine',
    'T/L Spine',
    'Right Upper Extremity',
    'Left Upper Extremity',
    'Right Lower Extremity',
    'Left Lower Extremity',
    'FAST Protocol',
  ];

  /// The body site, from the common sites or typed.
  Widget _imagingBodySiteField() => _suggestingField(
        fieldKey: const Key('imaging-body-site'),
        optionKeyPrefix: 'imaging-site',
        controller: _imagingBodySiteController,
        focusNode: _imagingBodySiteFocus,
        label: 'Body Site / Region',
        hint: 'Pick a common site or type one',
        options: _commonBodySites,
        errorText: _errorText('imaging-body-site'),
      );

  Widget _buildImagingForm() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _priorityChoice(
          'imaging',
          _imagingPriority,
          (p) => setState(() => _imagingPriority = p),
        ),
        const SizedBox(height: AppSpacing.md),
        // What kind of image: a handful of choices, all in view.
        Text('Imaging Modality *', style: context.text.label),
        const SizedBox(height: AppSpacing.xs),
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.sm,
          children: [
            for (final m in [
              ..._imagingModalities,
              if (_imagingModality != null && !_imagingModalities.contains(_imagingModality))
                _imagingModality!,
            ])
              ChoiceChip(
                key: Key('imaging-modality-$m'),
                // Wraps rather than fading, as a chip's label would.
                label: Text(m, softWrap: true, maxLines: 2, overflow: TextOverflow.ellipsis),
                selected: _imagingModality == m,
                showCheckmark: false,
                color: AppChip.fill(context, selected: AppColors.tint(ActionCategory.radiology.color)),
                side: BorderSide(
                  color: _imagingModality == m
                      ? ActionCategory.radiology.color
                      : context.colors.borderStrong,
                ),
                onSelected: (_) => setState(() => _imagingModality = m),
              ),
          ],
        ),
        _fieldError('imaging-modality', stillMissing: _imagingModality == null),
        const SizedBox(height: AppSpacing.md),
        // Where: the common sites offered as the field is used, any
        // other typed in. They were a wall of eleven chips.
        _imagingBodySiteField(),
        const SizedBox(height: AppSpacing.md),

        _fieldBeside(
          TextField(
                controller: _imagingIndicationController,
                decoration: InputDecoration(
                  labelText: 'Clinical Indication / Reason for Imaging',
                  hintText:
                      'e.g. Evaluate for pneumothorax, Rule out fracture',
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
              ),
          FilterChip(
            key: const Key('imaging-contrast'),
            label: const Text(
              'IV / Oral Contrast',
              softWrap: true,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            selected: _imagingContrast,
            onSelected: (v) => setState(() => _imagingContrast = v),
          ),
        ),
      ],
    );
  }
}
