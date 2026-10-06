import '../models/clinical_action_models.dart';
import '../models/clinical_plan_model.dart';
import '../models/staged_medication_change.dart';
import '../models/clinical_module.dart';

import '../models/clinical_plan_template.dart';

class OrderSetTemplate {
  final String title;
  final String description;
  final PlanType planType;
  final List<String> matchingDiagnoses;

  /// The module whose charts are offered this set first, or null.
  final ClinicalModule? module;
  final List<ClinicalAction> Function({
    required String patientId,
    required String encounterId,
    required String planId,
    required String clinicianName,
  }) actionBuilder;

  OrderSetTemplate({
    required this.title,
    required this.description,
    required this.planType,
    required this.matchingDiagnoses,
    required this.actionBuilder,
    this.module,
  });

  /// The same set, offered first on charts that carry [module].
  OrderSetTemplate forModule(ClinicalModule module) => OrderSetTemplate(
        title: title,
        description: description,
        planType: planType,
        matchingDiagnoses: matchingDiagnoses,
        actionBuilder: actionBuilder,
        module: module,
      );

  factory OrderSetTemplate.fromPlanTemplate(ClinicalPlanTemplate t) {
    return OrderSetTemplate(
      title: t.title,
      description: t.description ?? '',
      planType: t.planType,
      matchingDiagnoses: t.matchingDiagnoses,
      module: t.clinicalModule,
      actionBuilder: ({
        required patientId,
        required encounterId,
        required planId,
        required clinicianName,
      }) => t.instantiateActions(
        patientId: patientId,
        encounterId: encounterId,
        planId: planId,
        clinicianName: clinicianName,
      ),
    );
  }

  static List<Map<String, dynamic>> actionsToTemplateJson(List<ClinicalAction> actions) {
    return actions.map((a) {
      final map = a.toMap();
      map.remove('id');
      map.remove('patientId');
      map.remove('encounterId');
      map.remove('planId');
      map.remove('createdAt');
      map.remove('updatedAt');
      return map;
    }).toList();
  }
}

class ClinicalPlanTemplates {
  /// Generate concise clinical narrative text from structured actions.
  static String generateNarrativeSummary(List<ClinicalAction> actions) {
    if (actions.isEmpty) return 'Plan formulated with no active orders.';

    final List<String> sentences = [];

    // Labs
    final labs = actions.whereType<LabActionOrder>().toList();
    if (labs.isNotEmpty) {
      final allTests = labs.expand((l) => l.tests).toSet().toList();
      if (allTests.isNotEmpty) {
        sentences.add('Laboratory tests requested: ${allTests.join(", ")}.');
      }
    }

    // Imaging
    final rads = actions.whereType<RadiologyActionOrder>().toList();
    if (rads.isNotEmpty) {
      final radList = rads.map((r) => '${r.modality} ${r.bodySite}').join(', ');
      sentences.add('Imaging ordered: $radList.');
    }

    // Meds
    final meds = actions.whereType<MedicationActionOrder>().toList();
    if (meds.isNotEmpty) {
      final medList = meds.map((m) => '${m.orderType.toUpperCase()} ${m.medication} ${m.dose} ${m.route} ${m.frequency}').join('; ');
      sentences.add('Medication orders: $medList.');
    }

    // Procedures
    final procs = actions.whereType<ProcedureActionOrder>().toList();
    if (procs.isNotEmpty) {
      final procList = procs.map((p) => p.procedureName).join(', ');
      sentences.add('Procedures planned: $procList.');
    }

    // Bedside Interventions
    final bedside = actions.whereType<BedsideActionOrder>().toList();
    if (bedside.isNotEmpty) {
      final bedList = bedside.map((b) => b.interventionName).join(', ');
      sentences.add('Bedside interventions: $bedList.');
    }

    // Consultations
    final consults = actions.whereType<ConsultationActionOrder>().toList();
    if (consults.isNotEmpty) {
      final consultList = consults.map((c) => '${c.specialty} (${c.urgency})').join(', ');
      sentences.add('Consultations requested: $consultList.');
    }

    // Surgery
    final surgeries = actions.whereType<SurgeryActionOrder>().toList();
    if (surgeries.isNotEmpty) {
      final surgList = surgeries.map((s) => '${s.procedureName} (${s.urgency})').join(', ');
      sentences.add('Surgical requests: $surgList.');
    }

    // Nursing & Monitoring
    final monitoring = actions.whereType<MonitoringActionOrder>().toList();
    if (monitoring.isNotEmpty) {
      final monList = monitoring.map((m) => '${m.parameter} ${m.frequency}').join(', ');
      sentences.add('Monitoring: $monList.');
    }

    final nursing = actions.whereType<NursingInstructionActionOrder>().toList();
    if (nursing.isNotEmpty) {
      final nursList = nursing.map((n) => n.instruction).join(', ');
      sentences.add('Nursing instructions: $nursList.');
    }

    // FollowUp, Referral & Disposition
    final followUps = actions.whereType<FollowUpActionOrder>().toList();
    if (followUps.isNotEmpty) {
      final fList = followUps.map((f) => f.followUpTitle).join(', ');
      sentences.add('Follow-up plan: $fList.');
    }

    final referrals = actions.whereType<ReferralActionOrder>().toList();
    final dispositions = actions.whereType<DispositionActionOrder>().toList();
    if (referrals.isNotEmpty || dispositions.isNotEmpty) {
      final parts = <String>[];
      for (final r in referrals) {
        final trans = r.transportMode != null ? ' via ${r.transportMode}' : '';
        parts.add('Referral to ${r.targetFacility}${r.targetDepartment.isNotEmpty ? " (${r.targetDepartment})" : ""}$trans');
      }
      for (final d in dispositions) {
        final cond = d.conditionAtDisposition != null && d.conditionAtDisposition!.isNotEmpty
            ? ' (Condition: ${d.conditionAtDisposition})'
            : '';
        switch (d.disposition) {
          case EncounterDisposition.dischargeHome:
            final medsStr = d.takeHomeMedications != null && d.takeHomeMedications!.isNotEmpty
                ? ' [${d.takeHomeMedications!.length} take-home Rx]'
                : '';
            parts.add('Discharge Home$cond$medsStr${d.instructions != null && d.instructions!.isNotEmpty ? " with instructions: ${d.instructions}" : ""}');
            break;
          case EncounterDisposition.inpatientAdmission:
            if (d.isImmediate != false) {
              parts.add('${d.isDaycare == true ? "Daycare" : "Inpatient"} Admission to ${d.targetWardName ?? d.targetDepartment ?? "Ward"}${d.bedNumber != null ? " (Bed ${d.bedNumber})" : ""}$cond');
            } else {
              parts.add('Scheduled ${d.isDaycare == true ? "Daycare" : "Inpatient"} Admission${d.scheduledDate != null ? " on ${d.scheduledDate!.toLocal().toString().split(" ")[0]}" : ""}$cond');
            }
            break;
          case EncounterDisposition.internalTransfer:
            parts.add('Internal Transfer to ${d.targetWardName ?? d.targetDepartment ?? "Unit"}${d.bedNumber != null ? " (Bed ${d.bedNumber})" : ""}${d.transferReason != null && d.transferReason!.isNotEmpty ? " [Reason: ${d.transferReason}]" : ""}$cond');
            break;
          case EncounterDisposition.referToHospital:
            final dept = d.targetDepartment != null ? ' (${d.targetDepartment})' : '';
            final via = d.transportMode != null ? ' via ${d.transportMode}' : '';
            parts.add('Referral to ${d.receivingFacility ?? "External Facility"}$dept$via$cond');
            break;
          case EncounterDisposition.scheduleOpd:
            parts.add('OPD Follow-up at ${d.targetClinicName ?? "Outpatient Clinic"}${d.scheduledDate != null ? " on ${d.scheduledDate!.toLocal().toString().split(" ")[0]}" : (d.followUpDate != null ? " on ${d.followUpDate!.toLocal().toString().split(" ")[0]}" : "")}$cond');
            break;
          case EncounterDisposition.leftAgainstMedicalAdvice:
            parts.add('Left Against Medical Advice (LAMA)$cond');
            break;
          case EncounterDisposition.deceased:
            parts.add('Deceased$cond');
            break;
        }
      }
      sentences.add('Disposition / Referral: ${parts.join("; ")}.');
    }

    return 'Plan: ${sentences.join(" ")}';
  }

  /// Generate concise clinical narrative text from staged medication changes (Medication Center).
  static String generateMedicationNarrativeSummary(List<StagedMedicationChange> changes) {
    if (changes.isEmpty) return 'Plan formulated with no active orders.';

    final medList = changes.map((c) {
      switch (c.changeType) {
        case StagedMedicationChangeType.add:
          final o = c.newOrder;
          if (o != null) {
            final isPrn = o.schedule.kind == ScheduleKind.prn;
            final isCont = o.schedule.kind == ScheduleKind.continuous;
            final freqOrPrn = isPrn
                ? 'PRN'
                : (isCont
                    ? 'Continuous @ ${o.currentInfusionRate ?? o.infusionRate ?? o.schedule.infusionRate ?? "Rate TBD"}'
                    : o.frequency);
            final ind = (isPrn && o.schedule.prnIndication != null && o.schedule.prnIndication!.isNotEmpty)
                ? 'for ${o.schedule.prnIndication}'
                : (o.indication != null && o.indication!.isNotEmpty ? 'for ${o.indication}' : '');
            final carrier = (isCont && o.carrierFluid != null && o.carrierFluid!.isNotEmpty)
                ? 'in ${o.carrierFluid}'
                : '';
            final details = [o.dose, o.unit, carrier, o.route, freqOrPrn, ind].where((s) => s.isNotEmpty).join(' ');
            return 'ADD ${o.medicationName} $details'.replaceAll(RegExp(r'\s+'), ' ').trim();
          }
          return 'ADD ${c.medicationName}';
        case StagedMedicationChangeType.adjust:
          final o = c.newOrder;
          if (o != null) {
            final isPrn = o.schedule.kind == ScheduleKind.prn;
            final freqOrPrn = isPrn ? 'PRN' : o.frequency;
            final ind = (isPrn && o.schedule.prnIndication != null && o.schedule.prnIndication!.isNotEmpty)
                ? 'for ${o.schedule.prnIndication}'
                : (o.indication != null && o.indication!.isNotEmpty ? 'for ${o.indication}' : '');
            final details = [o.dose, o.unit, o.route, freqOrPrn, ind].where((s) => s.isNotEmpty).join(' ');
            return 'ADJUST ${o.medicationName} to $details'.replaceAll(RegExp(r'\s+'), ' ').trim();
          }
          return 'ADJUST ${c.medicationName}';
        case StagedMedicationChangeType.hold:
          final reasonStr = c.reason != null && c.reason!.isNotEmpty ? ' (${c.reason})' : '';
          return 'HOLD ${c.medicationName}$reasonStr';
        case StagedMedicationChangeType.resume:
          return 'RESUME ${c.medicationName}';
        case StagedMedicationChangeType.stop:
          final reasonStr = c.reason != null && c.reason!.isNotEmpty ? ' (${c.reason})' : '';
          return 'STOP ${c.medicationName}$reasonStr';
      }
    }).join('; ');

    return 'Plan: Medication orders: $medList.';
  }

  /// Order sets a clinical module brings to a chart.
  ///
  /// Kept out of [getAvailableOrderSets] on purpose. That one falls back to
  /// returning everything when no diagnosis matches, which would put a labour
  /// bundle in front of a man with a fracture. A module set is offered only
  /// when its module is actually attached, so it is gated here instead.
  ///
  /// [matchingDiagnoses] is empty throughout: the module IS the statement
  /// about what this patient is, so there is nothing for a diagnosis to add.
  ///
  /// [saved] are the hospital's own sets (clinical_plan_templates); those
  /// tagged with one of [modules] join that module's built-in ones, which is
  /// how a module an administrator added gets order sets at all.
  static List<OrderSetTemplate> getModuleOrderSets(
    Iterable<ClinicalModule> modules, {
    Iterable<OrderSetTemplate> saved = const [],
  }) {
    final wanted = modules.toSet();
    return [
      for (final module in ClinicalModule.values)
        if (wanted.contains(module)) ...[
          for (final set in _moduleOrderSets[module] ?? const <OrderSetTemplate>[])
            set.forModule(module),
          for (final set in saved)
            if (set.module == module) set,
        ],
    ];
  }

  static Map<ClinicalModule, List<OrderSetTemplate>> get _moduleOrderSets => {
        ClinicalModule.maternity: [_activeLabourBundle()],
        ClinicalModule.stomaClosure: [_loopogramWorkup()],
        ClinicalModule.stumpRevision: [_stumpWrappingProtocol()],
        ClinicalModule.burns: [_burnContracturePhysiotherapy()],
        ClinicalModule.physiotherapy: [_postOperativeChest()],
      };

  static OrderSetTemplate _activeLabourBundle() => OrderSetTemplate(
        title: 'Active Labour Admission Bundle',
        description:
            'Admission bloods and the observations the partograph is plotted from',
        planType: PlanType.initialManagement,
        matchingDiagnoses: const [],
        actionBuilder: ({
          required patientId,
          required encounterId,
          required planId,
          required clinicianName,
        }) {
          // Taken at apply time, not when the catalogue was built.
          final now = DateTime.now();
          LabActionOrder lab(List<String> tests, ActionPriority priority) =>
              LabActionOrder(
                id: '',
                patientId: patientId,
                encounterId: encounterId,
                planId: planId,
                requestedBy: clinicianName,
                createdAt: now,
                updatedAt: now,
                priority: priority,
                tests: tests,
              );
          MonitoringActionOrder watch(
                  String parameter, String frequency, String? instructions) =>
              MonitoringActionOrder(
                id: '',
                patientId: patientId,
                encounterId: encounterId,
                planId: planId,
                requestedBy: clinicianName,
                createdAt: now,
                updatedAt: now,
                priority: ActionPriority.urgent,
                parameter: parameter,
                frequency: frequency,
                instructions: instructions,
              );
          NursingInstructionActionOrder nurse(String instruction) =>
              NursingInstructionActionOrder(
                id: '',
                patientId: patientId,
                encounterId: encounterId,
                planId: planId,
                requestedBy: clinicianName,
                createdAt: now,
                updatedAt: now,
                instruction: instruction,
              );

          return [
            lab([
              'CBC',
              'Blood Group & Rh',
              'HIV Rapid Test',
              'Syphilis Rapid Test',
              'Urinalysis (Dipstick)',
            ], ActionPriority.urgent),
            // Every 30 minutes matches the partograph's own interval.
            watch('Fetal heart rate', 'Every 30 minutes',
                'Auscultate for a full minute immediately after a contraction. '
                'Escalate outside 110-160/min.'),
            watch('Maternal pulse', 'Every 30 minutes', null),
            watch('Blood pressure and temperature', 'Every 4 hours', null),
            watch('Cervical dilatation (vaginal examination)', 'Every 4 hours',
                'Plot on the partograph and review against the alert and '
                'action lines.'),
            nurse('Start the partograph and record every observation on it'),
            nurse('Prepare the delivery pack and the newborn resuscitation area'),
            nurse('Encourage upright position, oral fluids and bladder '
                'emptying every 2 hours'),
          ];
        },
      );

  static OrderSetTemplate _loopogramWorkup() => OrderSetTemplate(
        title: 'Distal Contrast Loopogram Workup',
        description:
            'The study and bloods a stoma needs before its takedown can be booked',
        planType: PlanType.initialManagement,
        matchingDiagnoses: const [],
        actionBuilder: ({
          required patientId,
          required encounterId,
          required planId,
          required clinicianName,
        }) {
          final now = DateTime.now();
          return [
            RadiologyActionOrder(
              id: '',
              patientId: patientId,
              encounterId: encounterId,
              planId: planId,
              requestedBy: clinicianName,
              createdAt: now,
              updatedAt: now,
              priority: ActionPriority.routine,
              modality: 'Fluoroscopy',
              bodySite: 'Distal loop / rectum',
              clinicalIndication:
                  'Water-soluble contrast study of the distal loop before '
                  'takedown: assess for stricture, leak and distal patency.',
              contrast: true,
            ),
            LabActionOrder(
              id: '',
              patientId: patientId,
              encounterId: encounterId,
              planId: planId,
              requestedBy: clinicianName,
              createdAt: now,
              updatedAt: now,
              priority: ActionPriority.routine,
              tests: const [
                'CBC',
                'Albumin',
                'Electrolytes (Na, K, Cl)',
                'Blood Group & Crossmatch',
              ],
            ),
            NursingInstructionActionOrder(
              id: '',
              patientId: patientId,
              encounterId: encounterId,
              planId: planId,
              requestedBy: clinicianName,
              createdAt: now,
              updatedAt: now,
              instruction:
                  'Check the appliance fit and peristomal skin, and record '
                  'output and consistency each shift',
            ),
            ConsultationActionOrder(
              id: '',
              patientId: patientId,
              encounterId: encounterId,
              planId: planId,
              requestedBy: clinicianName,
              createdAt: now,
              updatedAt: now,
              specialty: 'Surgery',
              reason:
                  'Review for takedown once the contrast study is reported',
            ),
          ];
        },
      );

  static OrderSetTemplate _stumpWrappingProtocol() => OrderSetTemplate(
        title: 'Stump Wrapping & Desensitization Protocol',
        description:
            'Shaping, desensitisation and the measurements a socket is cast from',
        planType: PlanType.initialManagement,
        matchingDiagnoses: const [],
        actionBuilder: ({
          required patientId,
          required encounterId,
          required planId,
          required clinicianName,
        }) {
          final now = DateTime.now();
          NursingInstructionActionOrder nurse(String instruction) =>
              NursingInstructionActionOrder(
                id: '',
                patientId: patientId,
                encounterId: encounterId,
                planId: planId,
                requestedBy: clinicianName,
                createdAt: now,
                updatedAt: now,
                instruction: instruction,
              );
          MonitoringActionOrder watch(
                  String parameter, String frequency, String? instructions) =>
              MonitoringActionOrder(
                id: '',
                patientId: patientId,
                encounterId: encounterId,
                planId: planId,
                requestedBy: clinicianName,
                createdAt: now,
                updatedAt: now,
                priority: ActionPriority.routine,
                parameter: parameter,
                frequency: frequency,
                instructions: instructions,
              );

          return [
            nurse('Figure-of-eight elastic stump wrapping, reapplied '
                '4-hourly and overnight'),
            nurse('Desensitisation - tapping, textures and massage - three '
                'times daily'),
            watch('Stump circumference', 'Weekly',
                'Measure at a fixed distance from the scar and record that '
                'distance: a trend means nothing without it.'),
            watch('Phantom pain score', 'Daily', 'Record 0-10.'),
            ConsultationActionOrder(
              id: '',
              patientId: patientId,
              encounterId: encounterId,
              planId: planId,
              requestedBy: clinicianName,
              createdAt: now,
              updatedAt: now,
              specialty: ConsultSpecialty.physiotherapy.wire,
              reason:
                  'Contracture prevention and pre-prosthetic conditioning',
            ),
          ];
        },
      );

  /// Chest physiotherapy after a laparotomy or a thoracotomy.
  ///
  /// Held back when the physiotherapy referral first shipped, because it had
  /// no module to hang off: a burn belongs to the burns module, but "had an
  /// upper abdominal incision and is not breathing deeply" belongs to no
  /// anatomy in this app. It hangs off the physiotherapy module itself, so it
  /// appears once a course is actually being carried.
  static OrderSetTemplate _postOperativeChest() => OrderSetTemplate(
        title: 'Post-operative Chest Physiotherapy',
        description:
            'Breathing exercises, sitting out and the analgesia that makes '
            'both possible',
        planType: PlanType.initialManagement,
        matchingDiagnoses: const [],
        actionBuilder: ({
          required patientId,
          required encounterId,
          required planId,
          required clinicianName,
        }) {
          final now = DateTime.now();
          NursingInstructionActionOrder nurse(String instruction) =>
              NursingInstructionActionOrder(
                id: '',
                patientId: patientId,
                encounterId: encounterId,
                planId: planId,
                requestedBy: clinicianName,
                createdAt: now,
                updatedAt: now,
                instruction: instruction,
              );
          MonitoringActionOrder watch(
                  String parameter, String frequency, String? instructions) =>
              MonitoringActionOrder(
                id: '',
                patientId: patientId,
                encounterId: encounterId,
                planId: planId,
                requestedBy: clinicianName,
                createdAt: now,
                updatedAt: now,
                priority: ActionPriority.routine,
                parameter: parameter,
                frequency: frequency,
                instructions: instructions,
              );

          return [
            nurse('Deep breathing and supported cough hourly while awake, '
                'with a folded towel held over the wound.'),
            nurse('Sit out of bed from the first post-operative day unless '
                'the surgeon has said otherwise.'),
            // The order that makes the other four possible. A patient who
            // cannot take a deep breath because it hurts will not, and no
            // amount of encouragement substitutes for analgesia given before
            // the session rather than after it.
            nurse('Give analgesia 30 minutes before each physiotherapy '
                'session, not afterwards.'),
            nurse('Walk to the end of the bay and back twice daily once '
                'standing is tolerated.'),
            watch('Oxygen saturation', 'Every 4 hours',
                'Record on air, and say so if oxygen is running.'),
            watch('Respiratory rate', 'Every 4 hours', null),
          ];
        },
      );

  /// Positioning and splinting against burn contracture, and the referral
  /// that carries it on after the dressing rounds stop.
  ///
  /// Hung off the burns module rather than a physiotherapy one because a burn
  /// is what creates the need and is what the chart already knows about. The
  /// post-operative chest bundle, which has no module to hang off at all,
  /// waits for the physiotherapy module itself.
  static OrderSetTemplate _burnContracturePhysiotherapy() => OrderSetTemplate(
        title: 'Burn Contracture Prevention',
        description:
            'Anti-deformity positioning, splinting and the physiotherapy referral',
        planType: PlanType.initialManagement,
        matchingDiagnoses: const [],
        actionBuilder: ({
          required patientId,
          required encounterId,
          required planId,
          required clinicianName,
        }) {
          final now = DateTime.now();
          NursingInstructionActionOrder nurse(String instruction) =>
              NursingInstructionActionOrder(
                id: '',
                patientId: patientId,
                encounterId: encounterId,
                planId: planId,
                requestedBy: clinicianName,
                createdAt: now,
                updatedAt: now,
                instruction: instruction,
              );

          return [
            nurse('Position in anti-deformity: neck extended, shoulders '
                'abducted to 90 degrees, elbows extended, hands in the '
                'intrinsic-plus position, hips neutral, knees extended.'),
            nurse('Elevate burned limbs above heart level while at rest.'),
            nurse('Apply resting splints between exercise sessions and '
                'overnight; check skin under every splint at each dressing '
                'change.'),
            nurse('Encourage active movement of every joint crossed by a burn '
                'at least hourly while awake, analgesia given beforehand.'),
            ConsultationActionOrder(
              id: '',
              patientId: patientId,
              encounterId: encounterId,
              planId: planId,
              requestedBy: clinicianName,
              createdAt: now,
              updatedAt: now,
              specialty: ConsultSpecialty.physiotherapy.wire,
              reason:
                  'Contracture prevention, splinting review and scar management',
            ),
          ];
        },
      );

  /// Diagnosis-aware order sets and templates
  static List<OrderSetTemplate> getAvailableOrderSets() {
    final now = DateTime.now();

    return [
      OrderSetTemplate(
        title: 'Acute Appendicitis Bundle',
        description: 'Comprehensive initial workup, hydration, antibiotics, and surgical consult',
        planType: PlanType.initialManagement,
        matchingDiagnoses: ['appendicitis', 'acute appendicitis', 'right lower quadrant pain'],
        actionBuilder: ({required patientId, required encounterId, required planId, required clinicianName}) => [
          LabActionOrder(
            id: '',
            patientId: patientId,
            encounterId: encounterId,
            planId: planId,
            requestedBy: clinicianName,
            createdAt: now,
            updatedAt: now,
            priority: ActionPriority.stat,
            tests: ['CBC', 'CRP', 'RFT', 'Electrolytes', 'Coagulation Profile'],
          ),
          RadiologyActionOrder(
            id: '',
            patientId: patientId,
            encounterId: encounterId,
            planId: planId,
            requestedBy: clinicianName,
            createdAt: now,
            updatedAt: now,
            priority: ActionPriority.urgent,
            modality: 'CT',
            bodySite: 'Abdomen & Pelvis',
            clinicalIndication: 'Rule out acute appendicitis',
            contrast: true,
          ),
          MedicationActionOrder(
            id: '',
            patientId: patientId,
            encounterId: encounterId,
            planId: planId,
            requestedBy: clinicianName,
            createdAt: now,
            updatedAt: now,
            priority: ActionPriority.urgent,
            orderType: 'start',
            medication: 'IV Normal Saline 0.9%',
            dose: '1000 mL',
            route: 'IV',
            frequency: '125 mL/hr',
            indication: 'Rehydration',
            therapyCategory: TherapyCategory.ivFluid,
            fluidProfile: const FluidProfile(
              purpose: FluidPurpose.maintenance,
              fluidClass: FluidClass.crystalloidIsotonic,
            ),
          ),
          MedicationActionOrder(
            id: '',
            patientId: patientId,
            encounterId: encounterId,
            planId: planId,
            requestedBy: clinicianName,
            createdAt: now,
            updatedAt: now,
            priority: ActionPriority.urgent,
            orderType: 'start',
            medication: 'Ceftriaxone',
            dose: '1g',
            route: 'IV',
            frequency: 'q24h',
            indication: 'Empiric coverage',
          ),
          MedicationActionOrder(
            id: '',
            patientId: patientId,
            encounterId: encounterId,
            planId: planId,
            requestedBy: clinicianName,
            createdAt: now,
            updatedAt: now,
            priority: ActionPriority.urgent,
            orderType: 'start',
            medication: 'Metronidazole',
            dose: '500mg',
            route: 'IV',
            frequency: 'q8h',
            indication: 'Anaerobic coverage',
          ),
          NursingInstructionActionOrder(
            id: '',
            patientId: patientId,
            encounterId: encounterId,
            planId: planId,
            requestedBy: clinicianName,
            createdAt: now,
            updatedAt: now,
            priority: ActionPriority.stat,
            instruction: 'NPO (Nothing by Mouth)',
            notes: 'Preparing for potential surgical intervention',
          ),
          ConsultationActionOrder(
            id: '',
            patientId: patientId,
            encounterId: encounterId,
            planId: planId,
            requestedBy: clinicianName,
            createdAt: now,
            updatedAt: now,
            priority: ActionPriority.urgent,
            specialty: 'General Surgery',
            reason: 'Evaluation for urgent appendectomy',
            urgency: 'urgent',
          ),
        ],
      ),

      OrderSetTemplate(
        title: 'Severe Sepsis Protocol',
        description: 'Sepsis Six resuscitation protocol',
        planType: PlanType.initialManagement,
        matchingDiagnoses: ['sepsis', 'severe sepsis', 'septic shock', 'bacteremia'],
        actionBuilder: ({required patientId, required encounterId, required planId, required clinicianName}) => [
          LabActionOrder(
            id: '',
            patientId: patientId,
            encounterId: encounterId,
            planId: planId,
            requestedBy: clinicianName,
            createdAt: now,
            updatedAt: now,
            priority: ActionPriority.stat,
            tests: ['Blood Culture x2', 'CBC', 'CRP', 'Lactate', 'RFT', 'Electrolytes', 'ABG'],
          ),
          BedsideActionOrder(
            id: '',
            patientId: patientId,
            encounterId: encounterId,
            planId: planId,
            requestedBy: clinicianName,
            createdAt: now,
            updatedAt: now,
            priority: ActionPriority.stat,
            interventionName: 'High-Flow Oxygen Therapy',
            instructions: 'Maintain SpO2 > 94%',
          ),
          BedsideActionOrder(
            id: '',
            patientId: patientId,
            encounterId: encounterId,
            planId: planId,
            requestedBy: clinicianName,
            createdAt: now,
            updatedAt: now,
            priority: ActionPriority.stat,
            interventionName: 'Foley Catheter Placement',
            instructions: 'Strict hourly urine output monitoring',
          ),
          MedicationActionOrder(
            id: '',
            patientId: patientId,
            encounterId: encounterId,
            planId: planId,
            requestedBy: clinicianName,
            createdAt: now,
            updatedAt: now,
            priority: ActionPriority.stat,
            orderType: 'start',
            medication: 'Crystalloid IV Fluid Bolus',
            dose: '30 mL/kg',
            route: 'IV',
            frequency: 'Stat Bolus',
            indication: 'Resuscitation in hypotension/lactate > 4',
            therapyCategory: TherapyCategory.ivFluid,
            fluidProfile: const FluidProfile(
              purpose: FluidPurpose.bolus,
              fluidClass: FluidClass.crystalloidIsotonic,
              doseMlPerKg: 30,
              bolusDurationMinutes: 30,
            ),
          ),
          MonitoringActionOrder(
            id: '',
            patientId: patientId,
            encounterId: encounterId,
            planId: planId,
            requestedBy: clinicianName,
            createdAt: now,
            updatedAt: now,
            priority: ActionPriority.stat,
            parameter: 'Vital Signs & GCS',
            frequency: 'Every 15 minutes',
          ),
          ConsultationActionOrder(
            id: '',
            patientId: patientId,
            encounterId: encounterId,
            planId: planId,
            requestedBy: clinicianName,
            createdAt: now,
            updatedAt: now,
            priority: ActionPriority.stat,
            specialty: 'ICU / Critical Care',
            reason: 'Sepsis resuscitation and monitoring',
            urgency: 'stat',
          ),
        ],
      ),

      OrderSetTemplate(
        title: 'Post-Operative Management Plan',
        description: 'Standard post-op bundle for surgical recovery',
        planType: PlanType.postOpPlan,
        matchingDiagnoses: ['post-op', 'postoperative', 'surgical recovery', 'status post surgery'],
        actionBuilder: ({required patientId, required encounterId, required planId, required clinicianName}) => [
          NursingInstructionActionOrder(
            id: '',
            patientId: patientId,
            encounterId: encounterId,
            planId: planId,
            requestedBy: clinicianName,
            createdAt: now,
            updatedAt: now,
            instruction: 'Early Mobilization',
            notes: 'Out of bed to chair today, walk 3x daily starting tomorrow',
          ),
          BedsideActionOrder(
            id: '',
            patientId: patientId,
            encounterId: encounterId,
            planId: planId,
            requestedBy: clinicianName,
            createdAt: now,
            updatedAt: now,
            interventionName: 'Urinary Catheter Removal',
            instructions: 'Trial of void tomorrow morning at 06:00',
          ),
          LabActionOrder(
            id: '',
            patientId: patientId,
            encounterId: encounterId,
            planId: planId,
            requestedBy: clinicianName,
            createdAt: now,
            updatedAt: now,
            priority: ActionPriority.routine,
            tests: ['CBC', 'Electrolytes'],
          ),
          MonitoringActionOrder(
            id: '',
            patientId: patientId,
            encounterId: encounterId,
            planId: planId,
            requestedBy: clinicianName,
            createdAt: now,
            updatedAt: now,
            parameter: 'Vital Signs',
            frequency: 'q4h',
          ),
          FollowUpActionOrder(
            id: '',
            patientId: patientId,
            encounterId: encounterId,
            planId: planId,
            requestedBy: clinicianName,
            createdAt: now,
            updatedAt: now,
            followUpTitle: 'Surgical Team Ward Round Review Tomorrow',
            reminderNotes: 'Check wound site and drain output',
          ),
        ],
      ),
    ];
  }

  /// Match suggested templates for diagnosis list
  /// Whether [template] is meant for one of [activeDiagnoses]: a diagnosis
  /// that contains one of its match keys, ignoring case. Unlike
  /// [getSuggestedOrderSets] there is no fallback - with no match, it is not
  /// a suggestion.
  static bool matchesDiagnoses(OrderSetTemplate template, List<String> activeDiagnoses) {
    final keys = [
      for (final k in template.matchingDiagnoses)
        if (k.trim().isNotEmpty) k.trim().toLowerCase(),
    ];
    return activeDiagnoses
        .map((d) => d.toLowerCase())
        .any((d) => keys.any((k) => d.contains(k)));
  }

  static List<OrderSetTemplate> getSuggestedOrderSets(List<String> activeDiagnoses) {
    if (activeDiagnoses.isEmpty) return getAvailableOrderSets();
    final lowerDiag = activeDiagnoses.map((d) => d.toLowerCase()).toList();

    final matched = <OrderSetTemplate>[];
    for (final template in getAvailableOrderSets()) {
      bool isMatch = false;
      for (final matchKey in template.matchingDiagnoses) {
        if (lowerDiag.any((d) => d.contains(matchKey))) {
          isMatch = true;
          break;
        }
      }
      if (isMatch) matched.add(template);
    }

    if (matched.isEmpty) return getAvailableOrderSets();
    return matched;
  }
}
