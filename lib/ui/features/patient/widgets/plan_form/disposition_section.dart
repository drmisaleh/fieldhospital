part of '../clinical_plan_form.dart';

/// The disposition section: discharge, admission, transfer, referral and clinic visits.
extension _DispositionSection on _ClinicalPlanFormState {
  /// The visit's current prescriptions, as the lines a disposition keeps.
  Iterable<String> _currentPrescriptionLines() => PatientScope.medicationsFor(widget.patientId)
      .orders
      .where((o) => o.encounterId == widget.encounterId && o.isPrescription && o.isLive)
      .map(Prescriptions.takeHomeLine);
  void _autoSelectDispositionPlan() {
    if (_selectedPlanType != PlanType.dispositionPlan) {
      final oldDefaultTitle = _selectedPlanType.displayName;
      _selectedPlanType = PlanType.dispositionPlan;
      if (_titleController.text.isEmpty || _titleController.text == oldDefaultTitle) {
        _titleController.text = PlanType.dispositionPlan.displayName;
      }
    }
  }

  /// The wards this patient may be admitted or transferred to, ranked by
  /// CareUnitRouter: their service line's wards, its overflow, then the rest.
  List<WardOption> _dispositionWardOptions(PatientController? ctrl) {
    if (ctrl == null) return const [];
    final patient = widget.patient ??
        ctrl.patients.firstWhereOrNull((p) => p.id == widget.patientId);
    return CareUnitRouter.wardOptions(
      gender: patient?.gender ?? Gender.other,
      // A visit on no line is placed by the line its modules suggest: a
      // trauma patient's admission offered the medical ward first.
      serviceLineId: widget.encounter?.serviceLineId ??
          (patient == null || widget.encounter == null
              ? null
              : CareUnitRouter.lineForModules(
                  CareUnitRouter.eligibleLines(patient, ctrl.serviceLines),
                  ctrl.modulesFor(widget.encounter!, patient),
                )?.id),
      wards: ctrl.wards,
      occupancy: CareUnitRouter.wardOccupancy(ctrl.allEncounters, ctrl.wards),
    );
  }

  /// The first ward with a free bed, else the first on offer.
  Ward? _suggestedDispositionWard(PatientController? ctrl) {
    final options = _dispositionWardOptions(ctrl);
    return (CareUnitRouter.suggestWard(options) ?? (options.isEmpty ? null : options.first))?.ward;
  }

  Widget _buildDispositionForm() {
    final colors = context.colors;
    final patientCtrl = Get.isRegistered<PatientController>()
        ? Get.find<PatientController>()
        : null;
    final clinics = patientCtrl?.outpatientClinics ?? <OutpatientClinic>[];
    final wards =
        patientCtrl?.wards.where((w) => w.isActive).toList() ?? <Ward>[];
    final wardOptions = _dispositionWardOptions(patientCtrl);
    final lineName =
        patientCtrl?.serviceLineById(widget.encounter?.serviceLineId)?.name;

    // Each outcome in its own hue, the one it carries across the app.
    final dispositionOptions = [
      (
        EncounterDisposition.dischargeHome,
        LucideIcons.home,
        'Discharge Home',
        'Discharge with home care instructions & take-home medications',
        EncounterDisposition.dischargeHome.color,
        false,
      ),
      (
        EncounterDisposition.inpatientAdmission,
        LucideIcons.hotel,
        'Inpatient Admission',
        'Immediate or scheduled admission (inpatient or daycare)',
        EncounterDisposition.inpatientAdmission.color,
        false,
      ),
      // The commonest end of an ER visit for a war wound: surgery first,
      // then the ward. An immediate admission, with the theatre on the way.
      (
        EncounterDisposition.inpatientAdmission,
        LucideIcons.scissors,
        'To Theatre',
        'To the operating theatre now, then admitted to the ward chosen below',
        EncounterDisposition.inpatientAdmission.color,
        true,
      ),
      (
        EncounterDisposition.internalTransfer,
        LucideIcons.arrowRightLeft,
        'Internal Transfer',
        'Transfer between ICU, HDU, or other inpatient wards',
        EncounterDisposition.internalTransfer.color,
        false,
      ),
      (
        EncounterDisposition.scheduleOpd,
        LucideIcons.clipboardList,
        'Schedule OPD',
        'Book outpatient clinic follow-up appointment',
        EncounterDisposition.scheduleOpd.color,
        false,
      ),
      (
        EncounterDisposition.referToHospital,
        LucideIcons.landmark,
        'Refer to Hospital',
        'Transfer care to outside specialized hospital / facility',
        EncounterDisposition.referToHospital.color,
        false,
      ),
      (
        EncounterDisposition.leftAgainstMedicalAdvice,
        LucideIcons.alertOctagon,
        'LAMA',
        'Left against medical advice / refusal of care',
        EncounterDisposition.leftAgainstMedicalAdvice.color,
        false,
      ),
      // The carry-out form has always had the death's own checklist; the
      // order form never offered it.
      (
        EncounterDisposition.deceased,
        LucideIcons.heartOff,
        'Death',
        'The patient died: the time of death, next of kin and the body are recorded when it is carried out',
        EncounterDisposition.deceased.color,
        false,
      ),
    ];

    void chooseOutcome(EncounterDisposition outcome, {bool viaTheatre = false}) => setState(() {
          _selectedDisposition = outcome;
          _dispositionViaTheatre = viaTheatre;
          // Theatre is now.
          if (viaTheatre) _dispositionIsImmediate = true;
          _autoSelectDispositionPlan();
          // The clinic is chosen, not the first on the list.
          if ((outcome == EncounterDisposition.inpatientAdmission ||
                  outcome == EncounterDisposition.internalTransfer) &&
              _dispositionWard == null &&
              wards.isNotEmpty) {
            _dispositionWard = _suggestedDispositionWard(patientCtrl);
            _dispositionWardId = _dispositionWard?.id;
          }
        });
    bool isChosen(EncounterDisposition d, bool viaTheatre) =>
        _selectedDisposition == d && _dispositionViaTheatre == viaTheatre;
    final chosen = dispositionOptions.firstWhereOrNull((o) => isChosen(o.$1, o.$6));
    final conditions = [
      ('Stable', colors.success),
      ('Improved', colors.info),
      ('Good', AppPalette.teal600),
      ('Guarded', colors.warning),
      ('Critical', colors.danger),
    ];
    final checklist = [
      ('Vitals Stable (<2h)', _chkDischargeVitalsStable,
          (bool v) => _chkDischargeVitalsStable = v),
      ('Lines / Cannulas Removed', _chkDischargeLinesRemoved,
          (bool v) => _chkDischargeLinesRemoved = v),
      ('Meds & Wound Care Explained', _chkDischargeMedsExplained,
          (bool v) => _chkDischargeMedsExplained = v),
      ('Follow-up / Alarms Communicated', _chkDischargeFollowUpCommunicated,
          (bool v) => _chkDischargeFollowUpCommunicated = v),
    ];
    void addTakeHome() {
      final val = _takeHomeMedInputCtrl.text.trim();
      if (val.isNotEmpty && !_takeHomeMeds.contains(val)) {
        setState(() {
          _takeHomeMeds.add(val);
          _takeHomeMedInputCtrl.clear();
        });
      }
    }

    // The outcome, the patient's condition, then what that outcome needs,
    // each a labelled group: these were six fixed-width cards in 10-12pt
    // print, bordered boxes inside the form's own, and dense fields - the
    // referral's transport and escort ran off the side even on a desktop.
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _formGroup('Outcome', first: true, [
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              for (final opt in dispositionOptions)
                ChoiceChip(
                  key: Key('disposition-${opt.$1.name}${opt.$6 ? '-theatre' : ''}'),
                  avatar: Icon(opt.$2, size: AppDimensions.iconSm, color: opt.$5),
                  label: Text(opt.$3),
                  tooltip: opt.$4,
                  selected: isChosen(opt.$1, opt.$6),
                  showCheckmark: false,
                  color: AppChip.fill(context, selected: AppColors.tint(opt.$5)),
                  side: BorderSide(
                    color: isChosen(opt.$1, opt.$6) ? opt.$5 : colors.borderStrong,
                  ),
                  labelStyle: isChosen(opt.$1, opt.$6)
                      ? TextStyle(color: opt.$5, fontWeight: FontWeight.w600)
                      : null,
                  onSelected: (_) => chooseOutcome(opt.$1, viaTheatre: opt.$6),
                ),
            ],
          ),
          _fieldError('disposition-outcome', stillMissing: _selectedDisposition == null),
          // What the chosen outcome means, in full, under the choices.
          if (chosen != null)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.sm),
              child: Text(chosen.$4, style: context.text.bodySmall),
            ),
        ]),
        _formGroup(
            _selectedDisposition == EncounterDisposition.dischargeHome ||
                    _selectedDisposition == EncounterDisposition.leftAgainstMedicalAdvice
                ? 'Condition at disposition *'
                : 'Condition at disposition', [
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              for (final (cond, hue) in conditions)
                ChoiceChip(
                  key: Key('disposition-condition-$cond'),
                  label: Text(cond),
                  selected: _dispositionCondition == cond,
                  showCheckmark: false,
                  color: AppChip.fill(context, selected: AppColors.tint(hue)),
                  side: BorderSide(
                    color: _dispositionCondition == cond ? hue : colors.borderStrong,
                  ),
                  labelStyle: _dispositionCondition == cond
                      ? TextStyle(color: hue, fontWeight: FontWeight.w600)
                      : null,
                  onSelected: (_) => setState(() => _dispositionCondition = cond),
                ),
            ],
          ),
          _fieldError('disposition-condition', stillMissing: _dispositionCondition == null),
        ]),

        if (_selectedDisposition == EncounterDisposition.dischargeHome ||
            _selectedDisposition == EncounterDisposition.scheduleOpd) ...[
          _formGroup('Take-home medicines', [
            // Medicines go home as prescriptions, which the pharmacy can
            // supply; the field below is for anything else.
            TakeHomePrescriptionsPanel(
              patientId: widget.patientId,
              encounterId: widget.encounterId,
            ),
            const SizedBox(height: AppSpacing.md),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const Key('disposition-take-home-other'),
                    controller: _takeHomeMedInputCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Other take-home item',
                      hintText: 'Not a medicine - e.g. wound dressing kit',
                    ),
                    onSubmitted: (_) => addTakeHome(),
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                IconButton.filledTonal(
                  tooltip: 'Add the item',
                  onPressed: addTakeHome,
                  icon: const Icon(LucideIcons.plus, size: AppDimensions.iconSm),
                ),
              ],
            ),
            if (_takeHomeMeds.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.sm),
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.sm,
                children: [
                  for (final med in _takeHomeMeds)
                    InputChip(
                      label: Text(med),
                      deleteButtonTooltipMessage: 'Remove $med',
                      onDeleted: () => setState(() => _takeHomeMeds.remove(med)),
                    ),
                ],
              ),
            ],
          ]),
          _formGroup('Before discharge', [
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [
                for (final (label, done, set) in checklist)
                  FilterChip(
                    label: Text(label),
                    selected: done,
                    onSelected: (v) => setState(() => set(v)),
                  ),
              ],
            ),
          ]),
        ],

        if (_selectedDisposition == EncounterDisposition.dischargeHome ||
            _selectedDisposition == EncounterDisposition.leftAgainstMedicalAdvice)
          _formGroup('Summary and instructions', [
            TextField(
              controller: _dispositionSummaryCtrl,
              minLines: 2,
              maxLines: 6,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Discharge Summary / Clinical Course',
                hintText: 'e.g. Managed and stabilised. Tolerating oral intake.',
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            TextField(
              controller: _dispositionInstructionsCtrl,
              minLines: 2,
              maxLines: 6,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Home Care Instructions & Warning Signs for Patient',
                hintText: 'e.g. Keep the dressing dry. Return at once with redness or fever.',
              ),
            ),
          ])
        else if (_selectedDisposition == EncounterDisposition.referToHospital) ...[
          _formGroup('Receiving facility', [
            _fieldsSideBySide(
              TextField(
                controller: _dispositionHospitalCtrl,
                decoration: InputDecoration(
                  labelText: 'Receiving Facility / Hospital Name *',
                  hintText: 'e.g. Regional trauma centre',
                  errorText: _errorText('disposition-facility'),
                ),
              ),
              TextField(
                controller: _dispositionDeptCtrl,
                decoration: const InputDecoration(
                  labelText: 'Target Department / Specialty',
                  hintText: 'e.g. Trauma ICU',
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            TextField(
              controller: _dispositionReasonCtrl,
              minLines: 1,
              maxLines: 4,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Transfer Indication / Clinical Reason *',
                hintText: 'e.g. Needs neurosurgery not available here',
              ),
            ),
          ]),
          _formGroup('Transport and escort', [
            _fieldsSideBySide(
              DropdownButtonFormField<String>(
                key: const Key('disposition-transport'),
                // Follows the state, as an edited referral's must.
                // ignore: deprecated_member_use
                value: kReferralTransportModes.contains(_dispositionTransportMode)
                    ? _dispositionTransportMode
                    : null,
                isExpanded: true,
                hint: const Text('Choose'),
                decoration: const InputDecoration(labelText: 'Transport Mode'),
                items: [
                  for (final mode in kReferralTransportModes)
                    DropdownMenuItem(
                      value: mode,
                      child: Text(mode, overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: (val) => setState(() => _dispositionTransportMode = val),
              ),
              DropdownButtonFormField<String>(
                key: const Key('disposition-escort'),
                // ignore: deprecated_member_use
                value: kReferralEscorts.contains(_dispositionEscort)
                    ? _dispositionEscort
                    : null,
                isExpanded: true,
                hint: const Text('Choose'),
                decoration: const InputDecoration(labelText: 'Medical Escort'),
                items: [
                  for (final escort in kReferralEscorts)
                    DropdownMenuItem(
                      value: escort,
                      child: Text(escort, overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: (val) => setState(() => _dispositionEscort = val),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            _fieldsSideBySide(
              TextField(
                controller: _dispositionReceivingDoctorCtrl,
                decoration: const InputDecoration(labelText: 'Receiving Physician Name'),
              ),
              TextField(
                controller: _dispositionReceivingPhoneCtrl,
                decoration: const InputDecoration(labelText: 'Receiving Contact / Radio Frequency'),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            TextField(
              controller: _dispositionEnRouteSupportCtrl,
              decoration: const InputDecoration(
                labelText: 'En Route Life Support & Equipment',
                hintText: 'e.g. O2, monitor, infusions',
              ),
            ),
          ]),
        ] else if (_selectedDisposition == EncounterDisposition.scheduleOpd)
          _formGroup('Clinic appointment', [
            _fieldsSideBySide(
              DropdownButtonFormField<OutpatientClinic>(
                // ignore: deprecated_member_use
                value: _dispositionClinic,
                isExpanded: true,
                hint: const Text('Choose the clinic'),
                decoration: const InputDecoration(labelText: 'Target OPD Clinic *'),
                // The closed field is one line high; the menu shows each
                // clinic's whole name, wrapped.
                selectedItemBuilder: (_) => [
                  for (final c in clinics)
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: Text(
                        '${c.name} (${c.code})',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                items: [
                  for (final c in clinics)
                    DropdownMenuItem<OutpatientClinic>(
                      value: c,
                      child: Text('${c.name} (${c.code})'),
                    ),
                ],
                onChanged: (val) => setState(() => _dispositionClinic = val),
              ),
              InkWell(
                onTap: () async {
                  final picked = await showBoardDateTimePicker(
                    context: context,
                    pickerType: DateTimePickerType.date,
                    initialDate: _dispositionOpdDate ?? DateTime.now(),
                  );
                  if (picked != null && mounted) {
                    setState(() => _dispositionOpdDate = picked);
                  }
                },
                borderRadius: AppRadius.inputAll,
                child: InputDecorator(
                  decoration: const InputDecoration(
                    labelText: 'Follow-up Date *',
                    prefixIcon: Icon(LucideIcons.calendar, size: AppDimensions.iconMd),
                  ),
                  child: _dispositionOpdDate == null
                      ? Text('Choose the date', style: context.text.body.copyWith(color: context.colors.textFaint))
                      : Text(DateFormat('EEE d MMM yyyy').format(_dispositionOpdDate!)),
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            TextField(
              controller: _dispositionOpdReasonCtrl,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Clinic Visit Purpose / Specific Task *',
                hintText: 'e.g. Wound check, suture removal, post-op X-ray',
              ),
            ),
          ])
        else if (_selectedDisposition == EncounterDisposition.inpatientAdmission)
          _formGroup('Admission', [
            // Now or later is chosen: a segmented control always shows
            // one of its sides picked.
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [
                for (final (now, label, icon) in const [
                  (true, 'Admit Now (Immediate)', LucideIcons.bedSingle),
                  (false, 'Schedule for Later Date', LucideIcons.calendarDays),
                ])
                  ChoiceChip(
                    key: Key(now ? 'disposition-admit-now' : 'disposition-admit-later'),
                    avatar: Icon(icon, size: AppDimensions.iconSm),
                    label: Text(label),
                    selected: _dispositionIsImmediate == now,
                    showCheckmark: false,
                    onSelected: (_) => setState(() => _dispositionIsImmediate = now),
                  ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            // A list tile paints its ink on the Material behind it.
            Material(
              type: MaterialType.transparency,
              child: CheckboxListTile(
                title: const Text('Daycare / Ambulatory Admission'),
                subtitle: const Text('For day procedures or short-stay observation'),
                value: _dispositionIsDaycare,
                onChanged: (val) => setState(() => _dispositionIsDaycare = val ?? false),
                controlAffinity: ListTileControlAffinity.leading,
                contentPadding: EdgeInsets.zero,
              ),
            ),
            if (_dispositionIsImmediate == false) ...[
              const SizedBox(height: AppSpacing.sm),
              InkWell(
                onTap: () async {
                  final picked = await showBoardDateTimePicker(
                    context: context,
                    pickerType: DateTimePickerType.datetime,
                    initialDate: _dispositionScheduledAdmDate ?? DateTime.now(),
                  );
                  if (picked != null && mounted) {
                    setState(() => _dispositionScheduledAdmDate = picked);
                  }
                },
                borderRadius: AppRadius.inputAll,
                child: InputDecorator(
                  decoration: const InputDecoration(
                    labelText: 'Scheduled Admission Date & Time *',
                    prefixIcon: Icon(LucideIcons.calendarCheck, size: AppDimensions.iconMd),
                  ),
                  child: _dispositionScheduledAdmDate == null
                      ? Text('Choose the date and time', style: context.text.body.copyWith(color: context.colors.textFaint))
                      : Text(DateFormat('EEE d MMM yyyy • HH:mm').format(_dispositionScheduledAdmDate!)),
                ),
              ),
            ],
            const SizedBox(height: AppSpacing.md),
            _fieldsSideBySide(
              WardPicker(
                label: 'Target Inpatient Ward *',
                options: wardOptions,
                lineName: lineName,
                value: _dispositionWard?.id ?? _dispositionWardId,
                onChanged: (val) => setState(() {
                  _dispositionWard = val;
                  _dispositionWardId = val?.id;
                }),
              ),
              TextField(
                controller: _dispositionBedCtrl,
                decoration: const InputDecoration(
                  labelText: 'Bed Number (Optional)',
                  hintText: 'e.g. Bed 04-A',
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            TextField(
              controller: _dispositionInstructionsCtrl,
              minLines: 2,
              maxLines: 6,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Inpatient Handover & Admission Instructions',
                hintText: 'e.g. Continuous cardiac monitoring, maintenance fluids',
              ),
            ),
          ])
        else if (_selectedDisposition == EncounterDisposition.internalTransfer)
          _formGroup('Transfer', [
            Text(
              'Moves the patient between ICU, HDU or other units; the encounter stays open.',
              style: context.text.bodySmall,
            ),
            const SizedBox(height: AppSpacing.md),
            _fieldsSideBySide(
              WardPicker(
                label: 'Destination Ward / Unit *',
                options: wardOptions,
                lineName: lineName,
                value: _dispositionWard?.id ?? _dispositionWardId,
                onChanged: (val) => setState(() {
                  _dispositionWard = val;
                  _dispositionWardId = val?.id;
                }),
              ),
              TextField(
                controller: _dispositionBedCtrl,
                decoration: const InputDecoration(labelText: 'Target Bed'),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            TextField(
              controller: _dispositionTransferReasonCtrl,
              minLines: 2,
              maxLines: 6,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Clinical Transfer Indication & Handover Notes *',
                hintText: 'e.g. Step-down from ICU after extubation',
              ),
            ),
          ]),
      ],
    );
  }
}
