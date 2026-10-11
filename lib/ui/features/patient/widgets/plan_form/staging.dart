part of '../clinical_plan_form.dart';

/// Staging an order: checking the section's fields, building the order, and editing one staged.
extension _PlanFormStaging on _ClinicalPlanFormState {
  void _clearCategoryInputs(ActionCategory category) {
    switch (category) {
      case ActionCategory.laboratory:
        _selectedLabTests.clear();
        _labNotesController.clear();
        _labTiming = LabDrawTiming.now;
        break;
      case ActionCategory.radiology:
        _imagingIndicationController.clear();
        _imagingBodySiteController.clear();
        _imagingFacilityController.clear();
        _imagingStudy = null;
        _imagingSide = null;
        _imagingPortable = false;
        _imagingContrast = false;
        break;
      case ActionCategory.procedure:
        _procNameController.clear();
        _procIndicationController.clear();
        break;
      case ActionCategory.bedsideIntervention:
        _bedsideNameController.clear();
        _bedsideInstructionsController.clear();
        break;
      case ActionCategory.consultation:
        _consultReasonController.clear();
        break;
      case ActionCategory.monitoring:
        _monParamController.clear();
        _monFreqController.clear();
        break;
      case ActionCategory.nursingInstruction:
        _nursingInstructionController.clear();
        _nursingNotesController.clear();
        _nursingFreqController.clear();
        _careSpec = _careKind == null ? null : CareSpec(_careKind!);
        break;
      case ActionCategory.followUp:
        _followUpTitleController.clear();
        _followUpTargetDate = null;
        break;
      case ActionCategory.surgery:
        _surgeryProcedureController.clear();
        _surgeryAssistantSurgeonController.clear();
        _assistantSurgeonId = null;
        _showAssistantSurgeonField = false;
        _surgeryNotesController.clear();
        break;
      case ActionCategory.disposition:
      case ActionCategory.referral:
        _dispositionInstructionsCtrl.clear();
        _dispositionSummaryCtrl.clear();
        _dispositionHospitalCtrl.clear();
        _dispositionDeptCtrl.clear();
        _dispositionReasonCtrl.clear();
        _dispositionTransferReasonCtrl.clear();
        _dispositionBedCtrl.clear();
        _takeHomeMeds.clear();
        break;
      case ActionCategory.medication:
        break;
    }
  }

  void _cancelEditingAction() {
    setState(() {
      _clearAddError();
      final cat = _selectedCategory;
      _editingActionIndex = null;
      _editingSurgeryId = null;
      _clearCategoryInputs(cat);
    });
  }

  void _editStagedAction(int idx) {
    if (idx < 0 || idx >= _stagedActions.length) return;
    final act = _stagedActions[idx];

    if (act is MedicationActionOrder) {
      _editStagedMedication(act, idx);
      return;
    }

    setState(() {
      _clearAddError();
      _editingActionIndex = idx;
      _selectedCategory = act.actionCategory;
      if (act is DispositionActionOrder) {
        _autoSelectDispositionPlan();
      }

      if (act is LabActionOrder) {
        _labPriority = act.priority;
        _selectedLabTests.clear();
        _selectedLabTests.addAll(act.tests);
        _labNotesController.text = act.clinicalNotes ?? '';
        _labTiming = LabDrawTiming.of(act);
      } else if (act is RadiologyActionOrder) {
        _imagingPriority = act.priority;
        final study = act.studyCode == null ? null : imagingStudyFor(act.studyCode!);
        _imagingStudy = study;
        _imagingBodySiteController.text = study?.name ?? act.title;
        _imagingSide = act.laterality;
        _imagingPortable = act.portable;
        _imagingFacilityController.text = act.referralFacility ?? '';
        _imagingIndicationController.text = act.clinicalIndication ?? '';
        _imagingContrast = act.contrast;
      } else if (act is ProcedureActionOrder) {
        _procPriority = act.priority;
        _procNameController.text = act.procedureName;
        _procIndicationController.text = act.indication ?? '';
      } else if (act is BedsideActionOrder) {
        _bedsidePriority = act.priority;
        _bedsideNameController.text = act.interventionName;
        _bedsideInstructionsController.text = act.instructions ?? '';
      } else if (act is ConsultationActionOrder) {
        _consultSpecialty = act.specialty;
        _consultPriority = act.priority;
        _consultReasonController.text = act.reason;
      } else if (act is SurgeryActionOrder) {
        _editingSurgeryId = act.id;
        _surgeryProcedureController.text = act.procedureName;
        _surgerySurgeonController.text =
            act.operatingSurgeon ?? act.surgeonName;
        _surgeryAssistantSurgeonController.text =
            act.assistantSurgeon ??
            (act.operativeReport?.assistantSurgeon ?? '');
        _leadSurgeonId = act.operativeReport?.primarySurgeonId;
        _assistantSurgeonId = act.operativeReport?.assistantSurgeonId;
        _showAssistantSurgeonField = _surgeryAssistantSurgeonController.text
            .trim()
            .isNotEmpty;
        _surgeryNotesController.text = act.surgicalNotes ?? '';
        _surgeryRoom =
            (act.operatingRoom != null && act.operatingRoom!.isNotEmpty)
            ? act.operatingRoom!
            : 'TBD';
        _surgeryUrgency = act.urgency.isNotEmpty ? act.urgency.toLowerCase() : null;
        final when = act.preferredDate;
        _surgeryScheduledDate = when == null ? null : DateTime(when.year, when.month, when.day);
        _surgeryIsTimeTBD = act.isTimeTBD;
        _surgeryTime = when == null || act.isTimeTBD ? null : TimeOfDay.fromDateTime(when);
        final primary = act.procedures.firstWhereOrNull((p) => p.isPrimary) ??
            act.procedures.firstOrNull;
        _surgeryRegion = primary?.anatomicalRegion;
        _surgerySpecialtyController.text = primary?.specialty ?? '';
        _selectedSurgeryDiagnoses.clear();
        // The order's own diagnoses, not the encounter's on top of them.
        _hasInitialSurgeryDiagnosisPopulated = true;
        if (act.preOpDiagnosis != null && act.preOpDiagnosis!.isNotEmpty) {
          final split = act.preOpDiagnosis!.split(RegExp(r'[,;]\s*'));
          for (final s in split) {
            if (s.trim().isNotEmpty) {
              _selectedSurgeryDiagnoses.add(s.trim());
            }
          }
        }
      } else if (act is MonitoringActionOrder) {
        _monParamController.text = act.parameter;
        _monFreqController.text = act.frequency;
      } else if (act is NursingInstructionActionOrder) {
        _nursingInstructionController.text = act.instruction;
        _nursingNotesController.text = act.notes ?? '';
        _nursingFreqController.text = act.frequency ?? '';
        _careKind = act.careKind;
        _careSpec = act.careSpec;
      } else if (act is FollowUpActionOrder) {
        _followUpTitleController.text = act.followUpTitle;
        _followUpTargetDate = act.targetDate;
      } else if (act is DispositionActionOrder) {
        _selectedDisposition = act.disposition;
        _dispositionCondition = act.conditionAtDisposition;
        _dispositionIsImmediate = act.isImmediate;
        _dispositionViaTheatre = act.viaTheatre;
        _dispositionIsDaycare = act.isDaycare ?? false;
        if (act.scheduledDate != null) {
          _dispositionScheduledAdmDate = act.scheduledDate!;
          _dispositionOpdDate = act.scheduledDate!;
        }
        _dispositionWardId = act.targetWardId;
        if (act.targetClinicId != null && Get.isRegistered<PatientController>()) {
          _dispositionClinic = Get.find<PatientController>()
              .outpatientClinics
              .firstWhereOrNull((c) => c.id == act.targetClinicId);
        }
        _dispositionBedCtrl.text = act.bedNumber ?? '';
        _dispositionInstructionsCtrl.text = act.instructions ?? '';
        _dispositionSummaryCtrl.text = act.dischargeSummary ?? '';
        _dispositionHospitalCtrl.text = act.receivingFacility ?? '';
        _dispositionDeptCtrl.text = act.targetDepartment ?? '';
        _dispositionReasonCtrl.text = act.transferReason ?? '';
        _dispositionTransferReasonCtrl.text = act.transferReason ?? '';
        _dispositionTransportMode = act.transportMode;
        _dispositionEscort = act.escortPersonnel;
        _dispositionEnRouteSupportCtrl.text = act.enRouteSupport ?? '';
        _dispositionReceivingDoctorCtrl.text = act.receivingPhysician ?? '';
        _dispositionReceivingPhoneCtrl.text = act.receivingContact ?? '';
        _takeHomeMeds.clear();
        if (act.takeHomeMedications != null) {
          // Lines the prescriptions wrote are shown by the prescriptions themselves.
          final prescribed = _currentPrescriptionLines().toSet();
          _takeHomeMeds.addAll(act.takeHomeMedications!.where((m) => !prescribed.contains(m)));
        }
        _chkDischargeVitalsStable =
            act.checklistItems?.contains('Vitals Stable (<2h)') ?? false;
        _chkDischargeLinesRemoved =
            act.checklistItems?.contains('Lines / Cannulas Removed') ?? false;
        _chkDischargeMedsExplained =
            act.checklistItems?.contains('Take-Home Meds Explained') ?? false;
        _chkDischargeFollowUpCommunicated =
            act.checklistItems?.contains('Follow-up Plan Communicated') ?? false;
      }
    });
  }

  /// Stages [action] unless the form already holds it (stageOrder): an
  /// order picked twice, or one an order set repeats, is left out; a lab
  /// request keeps only its tests not yet staged; a second change to the
  /// same medicine on the chart replaces the first. Call inside setState.
  /// Returns what to tell the clinician instead of the usual "staged", or
  /// null when [action] was staged as given.
  String? _stageAction(ClinicalAction action, {int? editingIndex}) {
    final staging = stageOrder(_stagedActions, action, skipIndex: editingIndex);
    final add = staging.add;
    if (add != null) {
      if (editingIndex != null) {
        _stagedActions[editingIndex] = add;
      } else if (staging.replaces != null) {
        _stagedActions[staging.replaces!] = add;
      } else {
        _stagedActions.add(add);
      }
      _updateGeneratedNarrative();
    }
    if (staging.alreadyStaged.isEmpty) {
      return staging.replaces == null
          ? null
          : '${add!.title}: replaces the change staged for it earlier.';
    }
    final names = staging.alreadyStaged.join(', ');
    return add == null
        ? '$names ${staging.alreadyStaged.length == 1 ? 'is' : 'are'} already in this '
            '${widget.outsidePlan ? 'order' : 'plan'}, so nothing was added.'
        : '$names ${staging.alreadyStaged.length == 1 ? 'is' : 'are'} already in this '
            '${widget.outsidePlan ? 'order' : 'plan'}; added ${add.title}.';
  }

  /// Says what [_stageAction] did instead of staging as given; true when it
  /// said something, so the caller's own "staged" message is not shown too.
  bool _toldAboutStaging(String? note) {
    if (note == null) return false;
    AppToast.snackbar('Already staged', note, snackPosition: SnackPosition.BOTTOM);
    return true;
  }

  /// Says what an order still needs before it can be added: [message] at
  /// [field], when there is one, and a toast naming [what] is missing; the
  /// toast says it in full where there is no field to mark.
  void _missing(
    String message, {
    required String what,
    String? field,
    TextEditingController? watch,
  }) {
    setState(() {
      _clearAddError();
      if (field != null) _addError = (field: field, message: message);
    });
    if (field != null && watch != null) {
      _addErrorWatch = watch..addListener(_onErroredFieldEdited);
    }
    AppToast.snackbar(
      'Not added: $what missing',
      field == null ? message : 'Fill in the field marked in red, then add it again.',
    );
  }

  /// Forgets [_addError]. Call inside setState, or before one.
  void _clearAddError() {
    _addErrorWatch?.removeListener(_onErroredFieldEdited);
    _addErrorWatch = null;
    _addError = null;
  }

  /// [field]'s message for an InputDecoration's errorText, while it is
  /// [stillMissing].
  String? _errorText(String field, {bool stillMissing = true}) =>
      stillMissing && _addError?.field == field ? _addError!.message : null;

  /// [field]'s message under a group of chips, while it is [stillMissing].
  Widget _fieldError(String field, {bool stillMissing = true}) {
    final message = _errorText(field, stillMissing: stillMissing);
    if (message == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.xs),
      child: Text(message, key: Key('add-error-$field'), style: context.text.error),
    );
  }

  /// Stages the order filled in on the section on screen. [confirm] says
  /// so where the staged list is out of sight; Save, which stages what was
  /// left filled in, does not.
  void _addCurrentAction({bool confirm = true}) {
    final authCtrl = Get.find<AuthController>();
    final clinicianName = authCtrl.user.value?.name ?? 'Clinician';
    final clinicianId = authCtrl.user.value?.uid;
    final now = DateTime.now();

    final ClinicalAction newAction;

    switch (_selectedCategory) {
      case ActionCategory.laboratory:
        if (_selectedLabTests.isEmpty) {
          _missing('Choose at least one laboratory test.', what: 'test', field: 'lab-tests');
          return;
        }
        final labPriority = _labPriority;
        if (labPriority == null) {
          _missing('Choose the priority of the lab request.', what: 'priority', field: 'lab-priority');
          return;
        }
        newAction = LabActionOrder(
          id: '',
          patientId: widget.patientId,
          encounterId: widget.encounterId,
          planId: '',
          requestedBy: clinicianName,
          requestedById: clinicianId,
          createdAt: now,
          updatedAt: now,
          priority: labPriority,
          tests: List.from(_selectedLabTests),
          clinicalNotes: _labNotesController.text.trim().isEmpty
              ? null
              : _labNotesController.text.trim(),
          drawAt: _labTiming.drawAt,
          seriesCount: _labTiming.repeats ? _labTiming.boundedCount : null,
          seriesEveryHours: _labTiming.everyHours,
        );
        _selectedLabTests.clear();
        _labNotesController.clear();
        _labTiming = LabDrawTiming.now;
        break;

      case ActionCategory.radiology:
        final imagingPriority = _imagingPriority;
        final study = _pickedImagingStudy;
        if (imagingPriority == null) {
          _missing('Choose the priority of the imaging request.', what: 'priority', field: 'imaging-priority');
          return;
        }
        if (study == null) {
          _missing(
            'Choose the study from the imaging catalog.',
            what: 'study',
            field: 'imaging-study',
            watch: _imagingBodySiteController,
          );
          return;
        }
        if (study.requiresLaterality && _imagingSide == null) {
          _missing('Choose the side to image.', what: 'side', field: 'imaging-side');
          return;
        }
        newAction = RadiologyActionOrder.fromStudy(
          study,
          patientId: widget.patientId,
          encounterId: widget.encounterId,
          requestedBy: clinicianName,
          requestedById: clinicianId,
          createdAt: now,
          priority: imagingPriority,
          clinicalIndication: _imagingIndicationController.text,
          contrast: _imagingContrast,
          portable: _imagingPortable,
          laterality: study.requiresLaterality ? _imagingSide : null,
          referralFacility: _imagingFacilityController.text,
        );
        _imagingIndicationController.clear();
        break;

      case ActionCategory.medication:
        AppToast.snackbar(
          'Select Order Action',
          'Please click one of the Order Action buttons (ADD, ADJUST, HOLD, RESUME, STOP) above to add a medication action.',
          snackPosition: SnackPosition.BOTTOM,
        );
        return;

      case ActionCategory.procedure:
        if (_procNameController.text.trim().isEmpty) {
          _missing(
            'Choose or type the procedure.',
            what: 'procedure',
            field: 'procedure-name',
            watch: _procNameController,
          );
          return;
        }
        final procPriority = _procPriority;
        if (procPriority == null) {
          _missing('Choose the priority of the procedure.', what: 'priority', field: 'procedure-priority');
          return;
        }
        newAction = ProcedureActionOrder(
          id: '',
          patientId: widget.patientId,
          encounterId: widget.encounterId,
          planId: '',
          requestedBy: clinicianName,
          requestedById: clinicianId,
          createdAt: now,
          updatedAt: now,
          priority: procPriority,
          procedureName: _procNameController.text.trim(),
          indication: _procIndicationController.text.trim().isEmpty
              ? null
              : _procIndicationController.text.trim(),
        );
        _procNameController.clear();
        _procIndicationController.clear();
        break;

      case ActionCategory.bedsideIntervention:
        if (_bedsideNameController.text.trim().isEmpty) {
          _missing(
            'Choose or type the intervention.',
            what: 'intervention',
            field: 'bedside-name',
            watch: _bedsideNameController,
          );
          return;
        }
        final bedsidePriority = _bedsidePriority;
        if (bedsidePriority == null) {
          _missing(
            'Choose the priority of the bedside intervention.',
            what: 'priority',
            field: 'bedside-priority',
          );
          return;
        }
        newAction = BedsideActionOrder(
          id: '',
          patientId: widget.patientId,
          encounterId: widget.encounterId,
          planId: '',
          requestedBy: clinicianName,
          requestedById: clinicianId,
          createdAt: now,
          updatedAt: now,
          priority: bedsidePriority,
          interventionName: _bedsideNameController.text.trim(),
          instructions: _bedsideInstructionsController.text.trim().isEmpty
              ? null
              : _bedsideInstructionsController.text.trim(),
        );
        _bedsideNameController.clear();
        _bedsideInstructionsController.clear();
        break;

      case ActionCategory.consultation:
        if (_consultReasonController.text.trim().isEmpty) {
          _missing(
            'Give the question for the specialist.',
            what: 'reason for consultation',
            field: 'consult-reason',
            watch: _consultReasonController,
          );
          return;
        }
        final consultPriority = _consultPriority;
        final specialty = _consultSpecialty;
        if (specialty == null) {
          _missing('Choose the specialty to consult.', what: 'specialty', field: 'consult-specialty');
          return;
        }
        if (consultPriority == null) {
          _missing('Choose how soon the consult is wanted.', what: 'priority', field: 'consult-priority');
          return;
        }
        newAction = ConsultationActionOrder(
          id: '',
          patientId: widget.patientId,
          encounterId: widget.encounterId,
          planId: '',
          requestedBy: clinicianName,
          requestedById: clinicianId,
          createdAt: now,
          updatedAt: now,
          // As chosen. It used to be Urgent unless STAT, so a routine
          // consult went to the top of the orders as needing attention.
          priority: consultPriority,
          specialty: specialty,
          reason: _consultReasonController.text.trim(),
          urgency: consultPriority.name,
        );
        _consultReasonController.clear();
        break;

      case ActionCategory.monitoring:
        if (_monParamController.text.trim().isEmpty) {
          _missing(
            'Choose or type what to monitor.',
            what: 'parameter',
            field: 'monitoring-parameter',
            watch: _monParamController,
          );
          return;
        }
        if (_monFreqController.text.trim().isEmpty) {
          _missing(
            'Say how often to monitor ${_monParamController.text.trim()}.',
            what: 'frequency',
            field: 'monitoring-frequency',
            watch: _monFreqController,
          );
          return;
        }
        newAction = MonitoringActionOrder(
          id: '',
          patientId: widget.patientId,
          encounterId: widget.encounterId,
          planId: '',
          requestedBy: clinicianName,
          requestedById: clinicianId,
          createdAt: now,
          updatedAt: now,
          parameter: _monParamController.text.trim(),
          frequency: _monFreqController.text.trim(),
        );
        break;

      case ActionCategory.nursingInstruction:
        final care = _careKind == null ? null : (_careSpec ?? CareSpec(_careKind!));
        if (care != null) {
          if (care.missing.isNotEmpty) {
            _missing(care.missing.first, what: 'detail');
            return;
          }
          newAction = careOrder(
            care,
            patientId: widget.patientId,
            encounterId: widget.encounterId,
            requestedBy: clinicianName,
            requestedById: clinicianId,
            now: now,
            notes: _nursingNotesController.text.trim().isEmpty
                ? null
                : _nursingNotesController.text.trim(),
            frequency: _nursingFreqController.text.trim().isEmpty
                ? null
                : _nursingFreqController.text.trim(),
          );
          _nursingNotesController.clear();
          _nursingFreqController.clear();
          _careSpec = CareSpec(care.kind);
          break;
        }
        if (_nursingInstructionController.text.trim().isEmpty) {
          _missing(
            'Choose or type the instruction.',
            what: 'instruction',
            field: 'nursing-instruction',
            watch: _nursingInstructionController,
          );
          return;
        }
        newAction = NursingInstructionActionOrder(
          id: '',
          patientId: widget.patientId,
          encounterId: widget.encounterId,
          planId: '',
          requestedBy: clinicianName,
          requestedById: clinicianId,
          createdAt: now,
          updatedAt: now,
          instruction: _nursingInstructionController.text.trim(),
          notes: _nursingNotesController.text.trim().isEmpty
              ? null
              : _nursingNotesController.text.trim(),
          frequency: _nursingFreqController.text.trim().isEmpty
              ? null
              : _nursingFreqController.text.trim(),
        );
        _nursingNotesController.clear();
        _nursingFreqController.clear();
        break;

      case ActionCategory.followUp:
        if (_followUpTitleController.text.trim().isEmpty) {
          _missing(
            'Say what to follow up.',
            what: 'follow-up',
            field: 'followup-title',
            watch: _followUpTitleController,
          );
          return;
        }
        newAction = FollowUpActionOrder(
          id: '',
          patientId: widget.patientId,
          encounterId: widget.encounterId,
          planId: '',
          requestedBy: clinicianName,
          requestedById: clinicianId,
          createdAt: now,
          updatedAt: now,
          followUpTitle: _followUpTitleController.text.trim(),
          targetDate: _followUpTargetDate,
        );
        _followUpTitleController.clear();
        break;

      // External referral is a disposition order to referToHospital. The
      // referral chip opens the disposition form, so the section never
      // arrives here on its own.
      case ActionCategory.referral:
      case ActionCategory.disposition:
        String? text(TextEditingController c) =>
            c.text.trim().isNotEmpty ? c.text.trim() : null;
        final disposition = _selectedDisposition;
        if (disposition == null) {
          _missing(
            'Choose the outcome: discharge, admission, transfer, clinic or referral.',
            what: 'outcome',
            field: 'disposition-outcome',
          );
          return;
        }
        final condition = _dispositionCondition;
        if (condition == null &&
            (disposition == EncounterDisposition.dischargeHome ||
                disposition == EncounterDisposition.leftAgainstMedicalAdvice)) {
          _missing(
            'Choose the condition the patient is leaving in.',
            what: 'condition',
            field: 'disposition-condition',
          );
          return;
        }
        final isReferral = disposition == EncounterDisposition.referToHospital;
        if (isReferral && text(_dispositionHospitalCtrl) == null) {
          _missing(
            'Name the receiving facility for the referral.',
            what: 'receiving facility',
            field: 'disposition-facility',
            watch: _dispositionHospitalCtrl,
          );
          return;
        }
        String? receivingFacility;
        String? transferReason;
        String? targetDepartment;
        String? wardNumber;
        String? bedNumber;
        String? clinicId;
        String? clinicName;
        DateTime? followUpDate;
        String? instructions =
            _dispositionInstructionsCtrl.text.trim().isNotEmpty
            ? _dispositionInstructionsCtrl.text.trim()
            : null;
        String? summary = _dispositionSummaryCtrl.text.trim().isNotEmpty
            ? _dispositionSummaryCtrl.text.trim()
            : null;

        switch (disposition) {
          case EncounterDisposition.dischargeHome:
          case EncounterDisposition.leftAgainstMedicalAdvice:
          case EncounterDisposition.deceased:
            break;
          case EncounterDisposition.inpatientAdmission:
            final ward = _dispositionWard?.name ?? _dispositionWardId;
            if (ward == null) {
              _missing('Choose the ward to admit to.', what: 'ward');
              return;
            }
            final immediate = _dispositionIsImmediate;
            if (immediate == null) {
              _missing('Choose whether to admit now or on a later date.', what: 'admission time');
              return;
            }
            if (!immediate && _dispositionScheduledAdmDate == null) {
              _missing('Choose the date and time of the admission.', what: 'admission date');
              return;
            }
            wardNumber = ward;
            targetDepartment = ward;
            bedNumber = _dispositionBedCtrl.text.trim().isNotEmpty
                ? _dispositionBedCtrl.text.trim()
                : null;
            followUpDate = !immediate ? _dispositionScheduledAdmDate : null;
            break;
          case EncounterDisposition.internalTransfer:
            final ward = _dispositionWard?.name ?? _dispositionWardId;
            if (ward == null) {
              _missing('Choose the ward or unit to transfer to.', what: 'ward');
              return;
            }
            wardNumber = ward;
            targetDepartment = ward;
            bedNumber = _dispositionBedCtrl.text.trim().isNotEmpty
                ? _dispositionBedCtrl.text.trim()
                : null;
            break;
          case EncounterDisposition.referToHospital:
            // Facility and department are separate fields now; the
            // department used to stand in for a missing facility.
            receivingFacility = text(_dispositionHospitalCtrl);
            targetDepartment = text(_dispositionDeptCtrl);
            transferReason = text(_dispositionReasonCtrl);
            break;
          case EncounterDisposition.scheduleOpd:
            final clinic = _dispositionClinic;
            if (clinic == null) {
              _missing('Choose the clinic for the follow-up visit.', what: 'clinic');
              return;
            }
            if (_dispositionOpdDate == null) {
              _missing('Choose the date of the clinic visit.', what: 'visit date');
              return;
            }
            clinicId = clinic.id;
            clinicName = clinic.name;
            followUpDate = _dispositionOpdDate;
            if (_dispositionOpdReasonCtrl.text.trim().isNotEmpty) {
              instructions =
                  '${instructions != null ? "$instructions\n" : ""}Follow-up Reason: ${_dispositionOpdReasonCtrl.text.trim()}';
            }
            break;
        }

        newAction = DispositionActionOrder(
          id: '',
          patientId: widget.patientId,
          encounterId: widget.encounterId,
          planId: '',
          requestedBy: clinicianName,
          requestedById: clinicianId,
          createdAt: now,
          updatedAt: now,
          disposition: disposition,
          // A patient moved now is not routine: it read "Routine" on the
          // immediate admission of a RED patient.
          priority: (disposition == EncounterDisposition.inpatientAdmission &&
                      _dispositionIsImmediate == true) ||
                  disposition == EncounterDisposition.internalTransfer
              ? ActionPriority.urgent
              : ActionPriority.routine,
          viaTheatre: disposition == EncounterDisposition.inpatientAdmission && _dispositionViaTheatre,
          isImmediate: disposition == EncounterDisposition.inpatientAdmission
              ? _dispositionIsImmediate
              : null,
          isDaycare: _dispositionIsDaycare,
          scheduledDate: followUpDate,
          targetDepartment: targetDepartment,
          targetWardId: _dispositionWard?.id ?? _dispositionWardId,
          targetWardName: wardNumber,
          bedNumber: bedNumber,
          transferReason:
              transferReason ?? text(_dispositionTransferReasonCtrl),
          targetClinicId: clinicId,
          targetClinicName: clinicName,
          followUpDate: followUpDate,
          instructions: instructions,
          conditionAtDisposition: condition,
          dischargeSummary: summary,
          // Only what was ticked: an unticked item was not confirmed.
          // The visit's prescriptions as lines, then anything else to take.
          takeHomeMedications: () {
            final lines = {..._currentPrescriptionLines(), ..._takeHomeMeds}.toList();
            return lines.isEmpty ? null : lines;
          }(),
          checklistItems: [
            if (_chkDischargeVitalsStable) 'Vitals Stable (<2h)',
            if (_chkDischargeLinesRemoved) 'Lines / Cannulas Removed',
            if (_chkDischargeMedsExplained) 'Take-Home Meds Explained',
            if (_chkDischargeFollowUpCommunicated) 'Follow-up Plan Communicated',
          ],
          receivingFacility: receivingFacility,
          transportMode: isReferral ? _dispositionTransportMode : null,
          escortPersonnel: isReferral ? _dispositionEscort : null,
          enRouteSupport:
              isReferral ? text(_dispositionEnRouteSupportCtrl) : null,
          receivingPhysician:
              isReferral ? text(_dispositionReceivingDoctorCtrl) : null,
          receivingContact:
              isReferral ? text(_dispositionReceivingPhoneCtrl) : null,
        );
        break;

      case ActionCategory.surgery:
        final procName = _surgeryProcedureController.text.trim();
        if (procName.isEmpty) {
          _missing(
            'Choose or type the operation.',
            what: 'procedure',
            field: 'surgery-procedure',
            watch: _surgeryProcedureController,
          );
          return;
        }
        final urgency = _surgeryUrgency;
        if (urgency == null) {
          _missing('Choose the urgency of the operation.', what: 'urgency', field: 'surgery-urgency');
          return;
        }
        final region = _surgeryRegion;
        if (region == null) {
          _missing('Choose the region being operated on.', what: 'region', field: 'surgery-region');
          return;
        }
        final day = _surgeryScheduledDate;
        if (day == null) {
          _missing('Choose the day of the operation.', what: 'day', field: 'surgery-date');
          return;
        }
        final time = _surgeryIsTimeTBD ? null : _surgeryTime;
        if (!_surgeryIsTimeTBD && time == null) {
          _missing(
            'Choose a session or a time for the operation, or queue it.',
            what: 'time',
            field: 'surgery-session',
          );
          return;
        }
        final leadSurgeon = _surgerySurgeonController.text.trim();
        if (leadSurgeon.isEmpty) {
          _missing(
            'Name the lead surgeon, or choose To be assigned.',
            what: 'lead surgeon',
            field: 'surgery-surgeon',
            watch: _surgerySurgeonController,
          );
          return;
        }
        final specialty = _surgerySpecialtyController.text.trim();
        final preferredDate = DateTime(
          day.year,
          day.month,
          day.day,
          time?.hour ?? 0,
          time?.minute ?? 0,
        );
        final assistantSurgeon =
            _surgeryAssistantSurgeonController.text.trim().isNotEmpty
            ? _surgeryAssistantSurgeonController.text.trim()
            : null;

        // Collect all selected encounter diagnoses plus any custom diagnosis entered
        final diagParts = <String>[];
        diagParts.addAll(_selectedSurgeryDiagnoses);
        if (_surgeryPreOpDiagController.text.trim().isNotEmpty &&
            !diagParts.contains(_surgeryPreOpDiagController.text.trim())) {
          diagParts.add(_surgeryPreOpDiagController.text.trim());
        }
        final preOpDiagnosis = diagParts.isNotEmpty
            ? diagParts.join(', ')
            : null;
        final surgicalNotes = _surgeryNotesController.text.trim().isNotEmpty
            ? _surgeryNotesController.text.trim()
            : null;

        final surgeryId =
            _editingSurgeryId ??
            'surg_${DateTime.now().millisecondsSinceEpoch}';

        newAction = SurgeryActionOrder(
          id: surgeryId,
          patientId: widget.patientId,
          encounterId: widget.encounterId,
          planId: '',
          // The pre-op diagnosis chosen above; none taken from elsewhere.
          diagnosisId: diagParts.isNotEmpty ? diagParts.first : null,
          requestedBy: clinicianName,
          requestedById: clinicianId,
          createdAt: now,
          updatedAt: now,
          status: 'pending',
          procedureName: procName,
          procedures: [
            SurgicalProcedure(
              id: '',
              surgeryId: surgeryId,
              patientId: widget.patientId,
              encounterId: widget.encounterId,
              procedureName: procName,
              anatomicalRegion: region,
              laterality: _lateralityOf(region),
              specialty: specialty.isEmpty ? null : specialty,
              isPrimary: true,
              surgeonName: leadSurgeon,
              surgeonId: _leadSurgeonId,
              procedureDescription: surgicalNotes,
              createdBy: clinicianName,
              createdById: clinicianId,
              createdAt: now,
              updatedAt: now,
            ),
          ],
          urgency: urgency,
          sequence: 0,
          preferredDate: preferredDate,
          isTimeTBD: _surgeryIsTimeTBD,
          operativeReport: OperativeReport(
            primarySurgeon: leadSurgeon,
            primarySurgeonId: _leadSurgeonId,
            assistantSurgeon: assistantSurgeon,
            assistantSurgeonId: _assistantSurgeonId,
            preOpDiagnosis: preOpDiagnosis,
            surgicalNotes: surgicalNotes,
          ),
          operatingRoom: _surgeryRoom,
        );

        _surgeryProcedureController.clear();
        _surgeryAssistantSurgeonController.clear();
        _assistantSurgeonId = null;
        _showAssistantSurgeonField = false;
        _surgeryNotesController.clear();
        break;
    }

    // An encounter holds one open disposition order, so a plan carries one.
    if (newAction is DispositionActionOrder &&
        _editingActionIndex == null &&
        _stagedActions.any((a) => a is DispositionActionOrder)) {
      AppToast.snackbar(
        'Disposition not added',
        'This ${widget.outsidePlan ? 'order' : 'plan'} already has a disposition. '
            'Remove it to choose another.',
      );
      return;
    }

    final editing = _editingActionIndex != null &&
            _editingActionIndex! >= 0 &&
            _editingActionIndex! < _stagedActions.length
        ? _editingActionIndex
        : null;
    // The same order is not staged twice: "CBC" picked again, a follow-up
    // typed in twice. A lab request keeps the tests not yet staged.
    final staging = stageOrder(_stagedActions, newAction, skipIndex: editing);
    if (staging.add == null) {
      _toldAboutStaging(
        '${staging.alreadyStaged.join(', ')} '
        '${staging.alreadyStaged.length == 1 ? 'is' : 'are'} already in this '
        '${widget.outsidePlan ? 'order' : 'plan'}, so nothing was added.',
      );
      return;
    }

    String? note;
    setState(() {
      note = _stageAction(newAction, editingIndex: editing);
      _clearAddError();
      if (editing != null) {
        _editingActionIndex = null;
        _editingSurgeryId = null;
        if (note == null) {
          AppToast.snackbar(
            'Action Updated',
            '${newAction.title} updated in clinical plan',
            snackPosition: SnackPosition.BOTTOM,
          );
        }
      }
      if (newAction is DispositionActionOrder) {
        _autoSelectDispositionPlan();
      }
    });
    if (_toldAboutStaging(note)) return;
    // On a phone the staged list is under the form, out of sight: nothing
    // said the order was added.
    if (editing == null && confirm && !_stagedListBesideForm) {
      final count = _stagedActions.length;
      AppToast.success(
        'Order staged',
        'Added ${newAction.title} — $count staged',
        actionLabel: 'View',
        onAction: _revealStaged,
      );
    }
  }

  /// The side a limb region names; none for the others.
  static Laterality _lateralityOf(AnatomicalRegion region) => switch (region) {
        AnatomicalRegion.upperExtremityLeft || AnatomicalRegion.lowerExtremityLeft => Laterality.left,
        AnatomicalRegion.upperExtremityRight || AnatomicalRegion.lowerExtremityRight => Laterality.right,
        _ => Laterality.na,
      };
}
