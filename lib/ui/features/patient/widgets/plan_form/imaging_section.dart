part of '../clinical_plan_form.dart';

/// The imaging section: a study from the imaging catalog, then what that
/// study still needs - the side, bedside or department, contrast, and the
/// receiving hospital of a referral - and why it is asked for.
///
/// The modalities and body sites were two hard-coded lists, and nothing said
/// who would do the study or whether it was done here at all.
extension _ImagingSection on _ClinicalPlanFormState {
  /// The study picked, while the field still names it: typed over, it is no
  /// longer the one chosen, and nothing is staged until one is picked again.
  ImagingStudy? get _pickedImagingStudy {
    final study = _imagingStudy;
    return study != null && _imagingBodySiteController.text.trim() == study.name ? study : null;
  }

  void _pickImagingStudy(ImagingStudy study) => setState(() {
        _imagingStudy = study;
        _imagingBodySiteController.text = study.name;
        if (!study.requiresLaterality) _imagingSide = null;
        if (!study.portableCapable) _imagingPortable = false;
        if (!study.contrastAvailable) _imagingContrast = false;
        _imagingFacilityController.text = study.referralFacility ?? '';
        _clearAddError();
      });

  Widget _buildImagingForm() {
    final study = _pickedImagingStudy;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _priorityChoice(
          'imaging',
          _imagingPriority,
          (p) => setState(() => _imagingPriority = p),
        ),
        // eFAST is recorded by the doctor who performs it, not requested.
        if (mayRecordEfast() && imagingStudyFor('us_efast') != null) ...[
          const SizedBox(height: AppSpacing.sm),
          OutlinedButton.icon(
            key: const Key('imaging-record-efast'),
            icon: const Icon(LucideIcons.scanLine, size: AppDimensions.iconSm),
            label: const Text('Record eFAST findings', softWrap: true),
            onPressed: () => recordEfast(context, patientId: widget.patientId, encounterId: widget.encounterId),
          ),
        ],
        const SizedBox(height: AppSpacing.md),
        ImagingStudyPicker(
          controller: _imagingBodySiteController,
          focusNode: _imagingBodySiteFocus,
          onPicked: _pickImagingStudy,
          onChanged: (_) => setState(() {}),
          errorText: _errorText('imaging-study'),
        ),
        if (study != null) ...[
          const SizedBox(height: AppSpacing.md),
          ImagingStudyOptions(
            key: ValueKey('imaging-options-${study.code}'),
            study: study,
            laterality: _imagingSide,
            onLaterality: (side) => setState(() {
              _imagingSide = side;
              if (side != null && _addError?.field == 'imaging-side') _clearAddError();
            }),
            lateralityError: _errorText('imaging-side'),
            portable: _imagingPortable,
            onPortable: (v) => setState(() => _imagingPortable = v),
            contrast: _imagingContrast,
            onContrast: (v) => setState(() => _imagingContrast = v),
            facilityController: _imagingFacilityController,
          ),
        ],
        const SizedBox(height: AppSpacing.md),
        TextField(
          key: const Key('imaging-indication'),
          controller: _imagingIndicationController,
          decoration: InputDecoration(
            labelText: 'Clinical Indication / Reason for Imaging',
            hintText: 'e.g. Evaluate for pneumothorax, Rule out fracture',
            isDense: true,
            contentPadding: AppInsets.field,
          ),
        ),
      ],
    );
  }
}
