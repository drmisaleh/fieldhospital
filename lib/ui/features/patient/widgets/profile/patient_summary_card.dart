import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:icrc_fieldhospital/app/routes/app_links.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/consent.dart';
import 'package:icrc_fieldhospital/data/models/diagnosis_model.dart';
import 'package:icrc_fieldhospital/data/models/medication_models.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/design_system/design_system.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/encounter/consulting_teams.dart';
import 'package:icrc_fieldhospital/data/services/live_feeds.dart';

/// What a clinician reads first on the patient page: where the patient is
/// now, their long-term problems, the medicines they are on, the teams and
/// registers caring for them, and the consents on their open encounters.
/// Each part says so when it is empty, so "nothing" is never mistaken for
/// "not loaded".
class PatientSummaryCard extends StatefulWidget {
  final Patient patient;
  final List<ClinicalService> encounters;

  const PatientSummaryCard({
    super.key,
    required this.patient,
    required this.encounters,
  });

  /// The encounters still open, newest first: admitted, in the ER, or at a
  /// clinic today. A booking is not here; it is [booked].
  static List<ClinicalService> current(Iterable<ClinicalService> encounters) =>
      encounters.where((e) => e.isOpen && e.isAdmissionScheduled != true).toList()
        ..sort((a, b) => b.timestamp.compareTo(a.timestamp));

  /// Bookings still to come, soonest first.
  static List<ClinicalService> booked(Iterable<ClinicalService> encounters) =>
      encounters.where((e) => e.isOpen && e.isAdmissionScheduled == true).toList()
        ..sort((a, b) => a.timestamp.compareTo(b.timestamp));

  /// Problems that still stand: active or improving.
  static List<DiagnosisModel> standingProblems(Iterable<DiagnosisModel> problems) =>
      problems
          .where((d) =>
              d.status == DiagnosisClinicalStatus.active ||
              d.status == DiagnosisClinicalStatus.improving)
          .toList();

  /// Medicines the patient is on: active or on hold.
  static List<MedicationOrder> liveMedicines(Iterable<MedicationOrder> orders) =>
      orders.where((o) => o.isLive).toList()
        ..sort((a, b) => a.medicationName.toLowerCase().compareTo(b.medicationName.toLowerCase()));

  @override
  State<PatientSummaryCard> createState() => _PatientSummaryCardState();
}

class _PatientSummaryCardState extends State<PatientSummaryCard> {
  Stream<List<DiagnosisModel>>? _problems;
  Stream<List<MedicationOrder>>? _medicines;
  Stream<List<ConsentRecord>>? _consents;
  String? _boundPatientId;
  Set<String> _boundConsentIds = const {};

  // Streams are made once per patient (and per set of open encounters),
  // never from build (.agents/AGENTS.md).
  @override
  void initState() {
    super.initState();
    _bind();
  }

  @override
  void didUpdateWidget(covariant PatientSummaryCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    _bind();
  }

  void _bind() {
    if (!Get.isRegistered<DatabaseService>()) return;
    final db = Get.find<DatabaseService>();
    if (_boundPatientId != widget.patient.id) {
      _boundPatientId = widget.patient.id;
      _problems = LiveFeeds.stream('Chronic problems', () => db.getChronicProblemsForPatientStream(widget.patient.id));
      _medicines = LiveFeeds.stream('Medication orders', () => db.getMedicationOrdersForPatientStream(widget.patient.id));
    }
    final open = {for (final e in PatientSummaryCard.current(widget.encounters)) e.id};
    if (open.length != _boundConsentIds.length || !open.containsAll(_boundConsentIds)) {
      _boundConsentIds = open;
      _consents = open.isEmpty
          ? null
          : LiveFeeds.stream('Consents', () => db.getConsentsForEncountersStream(open.toList()));
    }
  }

  @override
  Widget build(BuildContext context) {
    final current = PatientSummaryCard.current(widget.encounters);
    final booked = PatientSummaryCard.booked(widget.encounters);
    return AppCard(
      key: const Key('patient-summary'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const AppSectionHeader(
            title: 'At a Glance',
            icon: LucideIcons.layoutList,
            tintTitle: false,
          ),
          const SizedBox(height: AppSpacing.md),
          _Section(
            label: 'Where now',
            child: _WhereNow(
              current: current,
              booked: booked,
              lastDischarge: _lastDischarge(),
            ),
          ),
          _Section(
            label: 'Problems',
            child: StreamBuilder<List<DiagnosisModel>>(
              stream: _problems,
              builder: (context, snap) => _Problems(
                problems: PatientSummaryCard.standingProblems(snap.data ?? const []),
                loading: _problems != null && !snap.hasData,
              ),
            ),
          ),
          _Section(
            label: 'Medicines',
            child: StreamBuilder<List<MedicationOrder>>(
              stream: _medicines,
              builder: (context, snap) => _Medicines(
                orders: PatientSummaryCard.liveMedicines(snap.data ?? const []),
                loading: _medicines != null && !snap.hasData,
              ),
            ),
          ),
          _Section(
            label: 'Teams and registers',
            child: _Teams(patientId: widget.patient.id, current: current),
          ),
          _Section(
            label: 'Consents',
            last: true,
            child: _consents == null
                ? const _None('No open encounter')
                : StreamBuilder<List<ConsentRecord>>(
                    stream: _consents,
                    builder: (context, snap) => _Consents(
                      consents: snap.data ?? const [],
                      loading: !snap.hasData,
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  DateTime? _lastDischarge() {
    DateTime? last;
    for (final e in widget.encounters) {
      final d = e.dischargeDateTime;
      if (d != null && (last == null || d.isAfter(last))) last = d;
    }
    return last;
  }
}

/// A labelled part of the card, with a faint line under it.
class _Section extends StatelessWidget {
  final String label;
  final Widget child;
  final bool last;

  const _Section({required this.label, required this.child, this.last = false});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: last ? 0 : AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(label.toUpperCase(), style: context.text.overline),
          const SizedBox(height: AppSpacing.xsPlus),
          child,
          if (!last) ...[
            const SizedBox(height: AppSpacing.md),
            Divider(height: 1, color: context.colors.divider),
          ],
        ],
      ),
    );
  }
}

class _None extends StatelessWidget {
  final String text;

  const _None(this.text);

  @override
  Widget build(BuildContext context) => Text(text, style: context.text.bodySmall);
}

class _WhereNow extends StatelessWidget {
  final List<ClinicalService> current;
  final List<ClinicalService> booked;
  final DateTime? lastDischarge;

  const _WhereNow({
    required this.current,
    required this.booked,
    required this.lastDischarge,
  });

  @override
  Widget build(BuildContext context) {
    if (current.isEmpty && booked.isEmpty) {
      return _None(lastDischarge == null
          ? 'Not in hospital'
          : 'Not in hospital · last discharged ${DateFormat('MMM d, yyyy').format(lastDischarge!)}');
    }
    final ctrl = Get.isRegistered<PatientController>() ? Get.find<PatientController>() : null;
    Widget rows() => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final e in current) _EncounterLine(encounter: e, line: _where(ctrl, e)),
            for (final e in booked)
              _EncounterLine(
                encounter: e,
                line: 'Booked · ${e.clinicName ?? e.type.displayName} · '
                    '${DateFormat('EEE MMM d, HH:mm').format(e.timestamp)}',
              ),
          ],
        );
    if (ctrl == null) return rows();
    return Obx(() {
      // Read so the rows follow the wards and rooms as they load.
      ctrl.wards.length;
      ctrl.erRooms.length;
      return rows();
    });
  }

  static String _where(PatientController? ctrl, ClinicalService e) {
    final since = DateFormat('MMM d, HH:mm').format(e.admissionDateTime ?? e.timestamp);
    switch (e.type) {
      case ServiceType.admission:
        if (e.isDaycare == true) return 'Daycare admission · since $since';
        final ward = ctrl?.wards.firstWhereOrNull((w) => e.isOnWard(w));
        return [
          'Admitted',
          if (ward != null) 'Ward ${ward.code}' else if (e.wardNumber != null) 'Ward ${e.wardNumber}',
          if (e.bedNumber != null && e.bedNumber!.isNotEmpty) 'Bed ${e.bedNumber}',
          'since $since',
        ].join(' · ');
      case ServiceType.er:
        final room = ctrl?.erRoomById(e.erRoomId);
        return [
          'Emergency',
          if (room != null) room.name,
          if (e.triageLevel != null) e.triageLevel!.shortName,
          'since $since',
        ].join(' · ');
      case ServiceType.opd:
        return [
          'Outpatient',
          if (e.clinicName != null && e.clinicName!.isNotEmpty) e.clinicName!,
          e.opdState.label,
          'since $since',
        ].join(' · ');
    }
  }
}

class _EncounterLine extends StatelessWidget {
  final ClinicalService encounter;
  final String line;

  const _EncounterLine({required this.encounter, required this.line});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return InkWell(
      key: ValueKey('summary-encounter-${encounter.id}'),
      borderRadius: AppRadius.buttonAll,
      onTap: () => context.go(AppLinks.encounter(encounter.id)),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(_icon(encounter), size: AppDimensions.iconSm, color: colors.accent),
            const SizedBox(width: AppSpacing.sm),
            Expanded(child: Text(line, style: context.text.body)),
            Icon(LucideIcons.chevronRight, size: AppDimensions.iconSm, color: colors.textMuted),
          ],
        ),
      ),
    );
  }

  static IconData _icon(ClinicalService e) => switch (e.type) {
        ServiceType.admission =>
          e.isDaycare == true ? LucideIcons.scissors : LucideIcons.bed,
        ServiceType.er => LucideIcons.activity,
        ServiceType.opd =>
          e.isAdmissionScheduled == true ? LucideIcons.calendarClock : LucideIcons.stethoscope,
      };
}

class _Problems extends StatelessWidget {
  final List<DiagnosisModel> problems;
  final bool loading;

  const _Problems({required this.problems, required this.loading});

  @override
  Widget build(BuildContext context) {
    if (loading) return const _None('Loading…');
    if (problems.isEmpty) return const _None('No long-term problems recorded');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final p in problems)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.xxs),
            child: Text.rich(
              TextSpan(children: [
                TextSpan(text: p.diagnosisName, style: context.text.clinicalValue),
                if (p.icd10Code != null && p.icd10Code!.isNotEmpty)
                  TextSpan(text: '  ${p.icd10Code}', style: context.text.clinicalMeta),
                if (p.status == DiagnosisClinicalStatus.improving)
                  TextSpan(text: '  · improving', style: context.text.clinicalMeta),
              ]),
            ),
          ),
      ],
    );
  }
}

class _Medicines extends StatelessWidget {
  final List<MedicationOrder> orders;
  final bool loading;

  const _Medicines({required this.orders, required this.loading});

  @override
  Widget build(BuildContext context) {
    if (loading) return const _None('Loading…');
    if (orders.isEmpty) return const _None('No active medicines');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final o in orders)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.xxs),
            child: Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.xxs,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(o.medicationName, style: context.text.clinicalValue),
                Text(
                  [
                    '${o.dose} ${o.unit}'.trim(),
                    o.route,
                    o.frequency,
                  ].where((s) => s.trim().isNotEmpty).join(' · '),
                  style: context.text.bodySmall,
                ),
                if (o.status == MedicationOrderStatus.onHold)
                  AppBadge(label: 'On hold', color: context.colors.warningStrong),
              ],
            ),
          ),
      ],
    );
  }
}

class _Teams extends StatelessWidget {
  final String patientId;
  final List<ClinicalService> current;

  const _Teams({required this.patientId, required this.current});

  @override
  Widget build(BuildContext context) {
    if (!Get.isRegistered<PatientController>()) return const _None('No team or register');
    final ctrl = Get.find<PatientController>();
    return Obx(() {
      final lines = {
        for (final line in current.map((e) => ctrl.serviceLineById(e.serviceLineId)).nonNulls)
          line.id: line,
      }.values.toList();
      final registers = ctrl.openModuleEpisodes.where((m) => m.patientId == patientId).toList();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (lines.isEmpty && registers.isEmpty)
            const _None('No owning team or register')
          else
            Wrap(
              spacing: AppSpacing.xsPlus,
              runSpacing: AppSpacing.xs,
              children: [
                for (final line in lines)
                  AppBadge(
                    label: 'Under ${line.name}',
                    color: line.displayColor ?? context.colors.textMuted,
                    icon: LucideIcons.users,
                  ),
                for (final m in registers)
                  AppBadge(
                    key: ValueKey('summary-register-${m.id}'),
                    label: '${m.module.definition.displayName} register · ${m.status.label}',
                    color: m.module.definition.accent,
                    icon: LucideIcons.listChecks,
                  ),
              ],
            ),
          // The consults on each open encounter, as the encounter shows them.
          for (final e in current)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.xs),
              child: ConsultingTeams(encounter: e),
            ),
        ],
      );
    });
  }
}

class _Consents extends StatelessWidget {
  final List<ConsentRecord> consents;
  final bool loading;

  const _Consents({required this.consents, required this.loading});

  @override
  Widget build(BuildContext context) {
    if (loading) return const _None('Loading…');
    if (consents.isEmpty) return const _None('No consent recorded on an open encounter');
    final colors = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final c in consents)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.xxs),
            child: Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.xxs,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  c.procedureDescription.isEmpty ? c.heading : c.procedureDescription,
                  style: context.text.body,
                ),
                AppBadge(
                  label: c.outcome.label,
                  color: switch (c.outcome) {
                    ConsentOutcome.given => colors.successStrong,
                    ConsentOutcome.refused || ConsentOutcome.withdrawn => colors.dangerStrong,
                    ConsentOutcome.emergencyNoConsent => colors.warningStrong,
                  },
                ),
                if (c.awaitsCosign)
                  AppBadge(label: 'Awaits second doctor', color: colors.warningStrong),
              ],
            ),
          ),
      ],
    );
  }
}
