part of '../clinical_plan_form.dart';

/// [value] as JSON can carry it: a date as UTC ISO text, an enum by name, a
/// set as a list. Anything else JSON cannot carry becomes null rather than
/// costing the whole draft (DraftPersistence drops a value it cannot encode).
Object? _draftJson(Object? value) {
  if (value == null || value is String || value is bool) return value;
  if (value is num) return value.isFinite ? value : null;
  if (value is DateTime) return value.toUtc().toIso8601String();
  if (value is Enum) return value.name;
  if (value is Map) {
    return <String, Object?>{
      for (final e in value.entries) e.key.toString(): _draftJson(e.value),
    };
  }
  if (value is Iterable) return [for (final e in value) _draftJson(e)];
  return null;
}

DateTime? _draftDate(Object? value) =>
    value is String ? DateTime.tryParse(value)?.toLocal() : null;

T? _draftEnum<T extends Enum>(List<T> values, Object? value) =>
    value is String ? values.asNameMap()[value] : null;

/// A staged order as the plan form's draft keeps it: JSON, so a refresh or a
/// restart brings it back. Its own [ClinicalAction.toMap], what every order
/// carries beside it, and the few fields a staged medicine has that its map
/// leaves out.
Map<String, Object?> stagedActionToDraft(ClinicalAction action) {
  final map = _draftJson({...action.toMap(), ...action.carriedDetails}) as Map<String, Object?>;
  if (action is MedicationActionOrder) {
    map['draft.actionChanges'] = _draftJson(action.actionChanges);
    map['draft.originStartedById'] = action.originStartedById;
    map['draft.actionLogId'] = action.actionLogId;
  }
  return map;
}

/// The order [stagedActionToDraft] wrote, or null when [raw] is not one.
ClinicalAction? stagedActionFromDraft(Object? raw) {
  if (raw is! Map) return null;
  try {
    final map = Map<String, dynamic>.from(raw);
    final action = parseClinicalActionFromMap(map);
    if (action is! MedicationActionOrder) return action;
    final changes = map['draft.actionChanges'];
    return MedicationActionOrder(
      id: action.id,
      patientId: action.patientId,
      encounterId: action.encounterId,
      planId: action.planId,
      diagnosisId: action.diagnosisId,
      requestedBy: action.requestedBy,
      requestedById: action.requestedById,
      createdAt: action.createdAt,
      updatedAt: action.updatedAt,
      priority: action.priority,
      status: action.status,
      orderType: action.orderType,
      medication: action.medication,
      dose: action.dose,
      route: action.route,
      frequency: action.frequency,
      duration: action.duration,
      indication: action.indication,
      instructions: action.instructions,
      actionLogId: map['draft.actionLogId'] as String?,
      originPlanId: action.originPlanId,
      originPlanTitle: action.originPlanTitle,
      originStartedAt: action.originStartedAt,
      originStartedBy: action.originStartedBy,
      originStartedById: map['draft.originStartedById'] as String?,
      actionReason: action.actionReason,
      actionChanges: changes is Map
          ? {
              for (final e in changes.entries)
                if (e.value is Map)
                  e.key.toString(): {
                    for (final f in (e.value as Map).entries) f.key.toString(): '${f.value}',
                  },
            }
          : null,
      therapyCategory: action.therapyCategory,
      fluidProfile: action.fluidProfile,
      underlyingOrder: action.underlyingOrder,
    );
  } catch (e) {
    // One unreadable order is dropped rather than the whole draft.
    debugPrint('A staged order in the plan draft could not be read: $e');
    return null;
  }
}

/// The form's draft: what it mirrors into the chart's draft store, and puts back.
extension _PlanFormDraft on _ClinicalPlanFormState {
  Map<String, TextEditingController> get _textFields => {
        'title': _titleController,
        'narrative': _narrativeController,
        'labNotes': _labNotesController,
        'imagingBodySite': _imagingBodySiteController,
        'imagingIndication': _imagingIndicationController,
        'imagingFacility': _imagingFacilityController,
        'procName': _procNameController,
        'procIndication': _procIndicationController,
        'bedsideName': _bedsideNameController,
        'bedsideInstructions': _bedsideInstructionsController,
        'consultReason': _consultReasonController,
        'surgeryProcedure': _surgeryProcedureController,
        'surgerySurgeon': _surgerySurgeonController,
        'surgeryAssistantSurgeon': _surgeryAssistantSurgeonController,
        'surgeryPreOpDiag': _surgeryPreOpDiagController,
        'surgeryNotes': _surgeryNotesController,
        'surgerySpecialty': _surgerySpecialtyController,
        'monParam': _monParamController,
        'monFreq': _monFreqController,
        'nursingInstruction': _nursingInstructionController,
        'nursingNotes': _nursingNotesController,
        'nursingFreq': _nursingFreqController,
        'followUpTitle': _followUpTitleController,
        'dispositionInstructions': _dispositionInstructionsCtrl,
        'dispositionSummary': _dispositionSummaryCtrl,
        'dispositionHospital': _dispositionHospitalCtrl,
        'dispositionDept': _dispositionDeptCtrl,
        'dispositionReason': _dispositionReasonCtrl,
        'dispositionTransferReason': _dispositionTransferReasonCtrl,
        'dispositionOpdReason': _dispositionOpdReasonCtrl,
        'dispositionBed': _dispositionBedCtrl,
        'takeHomeMedInput': _takeHomeMedInputCtrl,
        'dispositionEnRouteSupport': _dispositionEnRouteSupportCtrl,
        'dispositionReceivingDoctor': _dispositionReceivingDoctorCtrl,
        'dispositionReceivingPhone': _dispositionReceivingPhoneCtrl,
      };

  /// Everything the clinician can change, except the section (the URL's), as
  /// plain JSON: the store's disk copy keeps only what JSON carries, and a
  /// value it cannot carry was dropped there without a word - every staged
  /// order lost to a refresh.
  Map<String, Object?> _snapshot() => {
        for (final field in _textFields.entries)
          'text.${field.key}': field.value.text,
        'planType': _selectedPlanType.name,
        'narrativeCustomized': _isNarrativeCustomized,
        'stagedActions': [for (final a in _stagedActions) stagedActionToDraft(a)],
        'holdUntil': _holdUntil,
        'placeIntoPlanId': _placeIntoPlanId,
        'labTests': List.of(_selectedLabTests),
        'labPriority': _labPriority?.name,
        'labTiming': {
          'choice': _labTiming.choice,
          'drawAt': _draftJson(_labTiming.drawAt),
          'everyHours': _labTiming.everyHours,
          'count': _labTiming.count,
        },
        'imagingStudy': _imagingStudy?.code,
        'imagingSide': _imagingSide,
        'imagingPortable': _imagingPortable,
        'imagingContrast': _imagingContrast,
        'imagingPriority': _imagingPriority?.name,
        'procPriority': _procPriority?.name,
        'bedsidePriority': _bedsidePriority?.name,
        'consultSpecialty': _consultSpecialty,
        'consultPriority': _consultPriority?.name,
        'surgeryRoom': _surgeryRoom,
        'surgeryUrgency': _surgeryUrgency,
        'surgeryScheduledDate': _draftJson(_surgeryScheduledDate),
        'surgeryTime': _surgeryTime == null
            ? null
            : {'hour': _surgeryTime!.hour, 'minute': _surgeryTime!.minute},
        'surgeryRegion': _surgeryRegion?.name,
        'surgeryIsTimeTBD': _surgeryIsTimeTBD,
        'editingActionIndex': _editingActionIndex,
        'editingSurgeryId': _editingSurgeryId,
        'leadSurgeonId': _leadSurgeonId,
        'assistantSurgeonId': _assistantSurgeonId,
        'showAssistantSurgeonField': _showAssistantSurgeonField,
        'surgeryDiagnoses': List.of(_selectedSurgeryDiagnoses),
        'surgeryDiagnosesPopulated': _hasInitialSurgeryDiagnosisPopulated,
        'careKind': _careKind?.name,
        'careSpec': _careSpec == null ? null : _draftJson(_careSpec!.toMap()),
        'followUpTargetDate': _draftJson(_followUpTargetDate),
        'disposition': _selectedDisposition?.name,
        'dispositionIsImmediate': _dispositionIsImmediate,
        'dispositionViaTheatre': _dispositionViaTheatre,
        'dispositionCondition': _dispositionCondition,
        'dispositionClinicId': _dispositionClinic?.id,
        'dispositionOpdDate': _draftJson(_dispositionOpdDate),
        'dispositionWardId': _dispositionWard?.id ?? _dispositionWardId,
        'dispositionScheduledAdmDate': _draftJson(_dispositionScheduledAdmDate),
        'dispositionIsDaycare': _dispositionIsDaycare,
        'takeHomeMeds': List.of(_takeHomeMeds),
        'transportMode': _dispositionTransportMode,
        'escort': _dispositionEscort,
        'chkVitalsStable': _chkDischargeVitalsStable,
        'chkLinesRemoved': _chkDischargeLinesRemoved,
        'chkMedsExplained': _chkDischargeMedsExplained,
        'chkFollowUpCommunicated': _chkDischargeFollowUpCommunicated,
      };

  /// Puts back what [_snapshot] wrote. A key that is missing, or holds
  /// something else, leaves its field as it is.
  void _apply(Map<String, Object?> draft) {
    T read<T>(String key, T current) {
      if (!draft.containsKey(key)) return current;
      final value = draft[key];
      return value is T ? value : current;
    }

    List<String> strings(String key, List<String> current) {
      final value = draft[key];
      return value is List ? [for (final s in value) if (s is String) s] : current;
    }

    // A nullable choice, by name: present and null is "not chosen".
    T? choice<T extends Enum>(String key, List<T> values, T? current) =>
        draft.containsKey(key) ? _draftEnum(values, draft[key]) : current;

    DateTime? date(String key, DateTime? current) =>
        draft.containsKey(key) ? _draftDate(draft[key]) : current;

    for (final field in _textFields.entries) {
      field.value.text = read('text.${field.key}', field.value.text);
    }
    _selectedPlanType = _draftEnum(PlanType.values, draft['planType']) ?? _selectedPlanType;
    if (_hasInitialManagementPlan) _leaveInitialPlanType();
    _isNarrativeCustomized = read('narrativeCustomized', _isNarrativeCustomized);
    final staged = draft['stagedActions'];
    if (staged is List) {
      _stagedActions
        ..clear()
        ..addAll([for (final raw in staged) ?stagedActionFromDraft(raw)]);
    }
    _holdUntil = read<String?>('holdUntil', _holdUntil);
    _placeIntoPlanId = read<String?>('placeIntoPlanId', _placeIntoPlanId);
    final labTests = strings('labTests', List.of(_selectedLabTests));
    _selectedLabTests
      ..clear()
      ..addAll(labTests);
    _labPriority = choice('labPriority', ActionPriority.values, _labPriority);
    final timing = draft['labTiming'];
    if (timing is Map) {
      _labTiming = LabDrawTiming(
        choice: timing['choice'] is String ? timing['choice'] as String : 'now',
        drawAt: _draftDate(timing['drawAt']),
        everyHours: (timing['everyHours'] as num?)?.toInt(),
        count: (timing['count'] as num?)?.toInt() ?? LabDrawTiming.now.count,
      );
    }
    final studyCode = read<String?>('imagingStudy', _imagingStudy?.code);
    _imagingStudy = studyCode == null ? null : imagingStudyFor(studyCode);
    _imagingSide = read<String?>('imagingSide', _imagingSide);
    _imagingPortable = read('imagingPortable', _imagingPortable);
    _imagingContrast = read('imagingContrast', _imagingContrast);
    _imagingPriority = choice('imagingPriority', ActionPriority.values, _imagingPriority);
    _procPriority = choice('procPriority', ActionPriority.values, _procPriority);
    _bedsidePriority = choice('bedsidePriority', ActionPriority.values, _bedsidePriority);
    _consultSpecialty = read<String?>('consultSpecialty', _consultSpecialty);
    _consultPriority = choice('consultPriority', ActionPriority.values, _consultPriority);
    _surgeryRoom = read('surgeryRoom', _surgeryRoom);
    _surgeryUrgency = read<String?>('surgeryUrgency', _surgeryUrgency);
    _surgeryScheduledDate = date('surgeryScheduledDate', _surgeryScheduledDate);
    if (draft.containsKey('surgeryTime')) {
      final t = draft['surgeryTime'];
      _surgeryTime = t is Map && t['hour'] is num && t['minute'] is num
          ? TimeOfDay(hour: (t['hour'] as num).toInt(), minute: (t['minute'] as num).toInt())
          : null;
    }
    _surgeryRegion = choice('surgeryRegion', AnatomicalRegion.values, _surgeryRegion);
    _surgeryIsTimeTBD = read('surgeryIsTimeTBD', _surgeryIsTimeTBD);
    _editingActionIndex = read<int?>('editingActionIndex', _editingActionIndex);
    _editingSurgeryId = read<String?>('editingSurgeryId', _editingSurgeryId);
    _leadSurgeonId = read<String?>('leadSurgeonId', _leadSurgeonId);
    _assistantSurgeonId = read<String?>('assistantSurgeonId', _assistantSurgeonId);
    _showAssistantSurgeonField = read('showAssistantSurgeonField', _showAssistantSurgeonField);
    final surgeryDiagnoses = strings('surgeryDiagnoses', List.of(_selectedSurgeryDiagnoses));
    _selectedSurgeryDiagnoses
      ..clear()
      ..addAll(surgeryDiagnoses);
    _hasInitialSurgeryDiagnosisPopulated = read('surgeryDiagnosesPopulated', _hasInitialSurgeryDiagnosisPopulated);
    _careKind = choice('careKind', CareOrderKind.values, _careKind);
    if (draft.containsKey('careSpec')) {
      final spec = draft['careSpec'];
      _careSpec = _careKind != null && spec is Map ? CareSpec.fromMap(_careKind!, spec) : null;
    }
    _followUpTargetDate = date('followUpTargetDate', _followUpTargetDate);
    if (draft.containsKey('disposition')) {
      final name = draft['disposition'];
      _selectedDisposition = _draftEnum(EncounterDisposition.values, name) ??
          (name is String ? EncounterDisposition.fromString(name) : null);
    }
    _dispositionIsImmediate = read<bool?>('dispositionIsImmediate', _dispositionIsImmediate);
    _dispositionViaTheatre = read<bool?>('dispositionViaTheatre', _dispositionViaTheatre) ?? false;
    _dispositionCondition = read<String?>('dispositionCondition', _dispositionCondition);
    final patientCtrl = Get.isRegistered<PatientController>() ? Get.find<PatientController>() : null;
    if (draft.containsKey('dispositionClinicId')) {
      final id = draft['dispositionClinicId'];
      // The list's own instance: the clinic dropdown matches by identity.
      _dispositionClinic = id is String
          ? patientCtrl?.outpatientClinics.firstWhereOrNull((c) => c.id == id)
          : null;
    }
    _dispositionOpdDate = date('dispositionOpdDate', _dispositionOpdDate);
    if (draft.containsKey('dispositionWardId')) {
      _dispositionWardId = read<String?>('dispositionWardId', null);
      _dispositionWard = _dispositionWardId == null
          ? null
          : patientCtrl?.wards.firstWhereOrNull((w) => w.id == _dispositionWardId);
    }
    _dispositionScheduledAdmDate = date('dispositionScheduledAdmDate', _dispositionScheduledAdmDate);
    _dispositionIsDaycare = read('dispositionIsDaycare', _dispositionIsDaycare);
    final takeHome = strings('takeHomeMeds', List.of(_takeHomeMeds));
    _takeHomeMeds
      ..clear()
      ..addAll(takeHome);
    _dispositionTransportMode = read<String?>('transportMode', _dispositionTransportMode);
    _dispositionEscort = read<String?>('escort', _dispositionEscort);
    _chkDischargeVitalsStable = read('chkVitalsStable', _chkDischargeVitalsStable);
    _chkDischargeLinesRemoved = read('chkLinesRemoved', _chkDischargeLinesRemoved);
    _chkDischargeMedsExplained = read('chkMedsExplained', _chkDischargeMedsExplained);
    _chkDischargeFollowUpCommunicated = read('chkFollowUpCommunicated', _chkDischargeFollowUpCommunicated);
  }

  bool _isPristine(Map<String, Object?> snapshot) =>
      const DeepCollectionEquality().equals(snapshot, _pristine);

  /// Mirror it now: leaving, closing, and before a save.
  void _flushDraft() {
    _draftTimer?.cancel();
    _draftTimer = null;
    _syncDraft();
  }

  /// Mirror the form into the draft store.
  void _syncDraft() {
    _draftTimer = null;
    if (_finished) return;
    final snapshot = _snapshot();
    _pendingDraft = _isPristine(snapshot) ? null : snapshot;
    // The store drives the tab strip's unsaved marker through an observable.
    // Writing it mid-frame - text set by a builder, the final sync from
    // dispose during tree finalisation - would dirty widgets during build, so
    // those writes wait for the frame to end.
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      if (_draftWriteScheduled) return;
      _draftWriteScheduled = true;
      SchedulerBinding.instance.addPostFrameCallback((_) {
        _draftWriteScheduled = false;
        if (!_finished) _draft.setValue('state', _pendingDraft);
      });
      return;
    }
    _draft.setValue('state', _pendingDraft);
  }

  /// A change the form makes by itself - diagnoses arriving from the
  /// database, a default filled in while building. It must not count as the
  /// clinician's work: on an untouched form it becomes part of the baseline.
  /// Safe to call during build; it does not write the store.
  void _autoFill(VoidCallback change) {
    final untouched = _isPristine(_snapshot());
    change();
    if (untouched) _pristine = _snapshot();
  }

  /// Whether anything is staged or filled in: what Discard would throw away.
  bool get _hasWork => _stagedActions.isNotEmpty || !_isPristine(_snapshot());

  /// Discard, after asking when there is anything to lose. It sits beside
  /// Save, and one slip used to throw away a whole plan's orders.
  Future<void> _confirmDiscard() async {
    if (_hasWork) {
      final staged = _stagedActions.length;
      final discard = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          key: const Key('discard-plan-dialog'),
          title: Text(widget.outsidePlan ? 'Discard these orders?' : 'Discard this plan?'),
          content: Text(
            staged == 0
                ? 'What you entered will be lost.'
                : '$staged staged order${staged == 1 ? '' : 's'} and what you '
                    'entered will be lost.',
          ),
          actions: [
            TextButton(
              key: const Key('discard-plan-keep'),
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Keep editing'),
            ),
            FilledButton(
              key: const Key('discard-plan-confirm'),
              style: AppButtonStyles.destructive(ctx),
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Discard'),
            ),
          ],
        ),
      );
      if (discard != true || !mounted) return;
    }
    _finish(PlanFormExit.discarded);
  }

  /// Leave through the header or footer. Closing keeps the draft; Discard
  /// throws it away. Save has its own path in [_savePlan].
  void _finish(PlanFormExit exit) {
    if (exit == PlanFormExit.keptDraft) {
      _flushDraft();
    } else {
      _draftTimer?.cancel();
      _finished = true;
      _draft.discard();
    }
    widget.onExit?.call(exit);
  }
}
