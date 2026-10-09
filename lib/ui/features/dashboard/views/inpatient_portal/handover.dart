part of '../inpatient_portal_view.dart';

/// The shift handover: the kept note, each patient by SBAR, and the printed sheet.
extension _ShiftHandover on _InpatientPortalTabState {
  // -------------------------------------------------------------
  // TAB 4: SHIFT HANDOVER (SBAR Table & Shift Notes)
  // -------------------------------------------------------------
  Widget _buildShiftHandoverTab(ThemeData theme, bool isDark, Ward ward, List<ClinicalService> admissions) {
    final entries = _handoverEntries(admissions);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: AppSpacing.md,
          runSpacing: AppSpacing.sm,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Ward Shift Handover (SBAR)', style: context.text.sectionTitle),
                Text(
                  "Situation, Background, Assessment and Recommendation, from each patient's chart.",
                  style: context.text.caption,
                ),
              ],
            ),
            _HandoverPrintButton(ward: ward, entries: entries),
          ],
        ),
        const SizedBox(height: AppSpacing.lg),
        _WardHandoverNotes(ward: ward),
        const SizedBox(height: AppSpacing.xl),
        Text('Handover by patient (${entries.length})', style: context.text.cardTitle),
        const SizedBox(height: AppSpacing.md),
        if (entries.isEmpty)
          const AppEmptyState.card(icon: LucideIcons.bedDouble, title: 'No patients on this ward')
        else
          for (final e in entries)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.md),
              child: _SbarCard(admission: e.adm, patient: e.patient, sbar: e.sbar),
            ),
      ],
    );
  }

  /// Each patient's handover, in bed order, from what their chart holds
  /// (WardBoard.sbar).
  List<({ClinicalService adm, Patient? patient, WardSbar sbar})> _handoverEntries(List<ClinicalService> admissions) {
    final ctrl = Get.isRegistered<WardOrderSignalsController>() ? Get.find<WardOrderSignalsController>() : null;
    final latest = WardBoard.latestVitals(patientCtrl.allVitals);
    final labs = dashCtrl.allLabRequests.toList();
    final sorted = [...admissions]
      ..sort((a, b) => (WardBoard.bedOf(a) ?? 1 << 20).compareTo(WardBoard.bedOf(b) ?? 1 << 20));
    return [
      for (final adm in sorted)
        (
          adm: adm,
          patient: patientCtrl.patientsById[adm.patientId],
          sbar: WardBoard.sbar(
            admission: adm,
            patient: patientCtrl.patientsById[adm.patientId],
            diagnosis: ctrl == null ? null : WardBoard.primaryDiagnosis(ctrl.diagnosesFor(adm.id))?.diagnosisName,
            attending: (adm.attendingId ?? '').isEmpty
                ? null
                : authCtrl.getUserName(adm.attendingId, fallback: 'Unknown clinician'),
            latest: latest[adm.id],
            vitals: _vitalsDueOf(adm, latest),
            alerts: WardBoard.alertsFor(adm, latestVitals: latest[adm.id], labs: labs),
            dosesDue: ctrl?.dueDoses(adm.id).length ?? 0,
            signals: ctrl?.signalsFor(adm.id) ?? EncounterOrderSignals.none,
            now: _now,
            time: (t) => DateFormat('HH:mm').format(onHospitalClock(t, _offset)),
          ),
        ),
    ];
  }
}

/// Prints the ward's handover sheet, with the latest note handed over.
class _HandoverPrintButton extends StatelessWidget {
  final Ward ward;
  final List<({ClinicalService adm, Patient? patient, WardSbar sbar})> entries;

  const _HandoverPrintButton({required this.ward, required this.entries});

  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
    key: const Key('ward-handover-print'),
    icon: const Icon(LucideIcons.printer, size: AppDimensions.iconSm),
    label: const Text('Print handover sheet'),
    onPressed: () async {
      final notes = await Get.find<DatabaseService>().getWardHandoversStream(ward.id).first;
      await printWardHandover(
        ward: ward.name,
        entries: [for (final e in entries) (patient: e.patient?.name ?? 'Unknown patient', sbar: e.sbar)],
        printedAt: DateTime.now(),
        latestNote: notes.firstOrNull,
      );
    },
  );
}

/// The notes a ward's staff hand over, kept with who wrote them and when
/// (ward_handovers); the latest first, and a new one added below. The note
/// used to be a box nothing saved.
class _WardHandoverNotes extends StatefulWidget {
  final Ward ward;

  const _WardHandoverNotes({required this.ward});

  @override
  State<_WardHandoverNotes> createState() => _WardHandoverNotesState();
}

class _WardHandoverNotesState extends State<_WardHandoverNotes> {
  late Stream<List<WardHandover>> _notes = LiveFeeds.stream('Ward handovers', () => Get.find<DatabaseService>().getWardHandoversStream(widget.ward.id));
  final TextEditingController _note = TextEditingController();
  bool _saving = false;

  @override
  void didUpdateWidget(covariant _WardHandoverNotes oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.ward.id != widget.ward.id) {
      _notes = LiveFeeds.stream('Ward handovers', () => Get.find<DatabaseService>().getWardHandoversStream(widget.ward.id));
    }
  }

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      await Get.find<DatabaseService>().addWardHandover(wardId: widget.ward.id, note: _note.text);
      _note.clear();
      AppToast.success('Handed over', 'The note is kept with your name and the time.');
    } catch (e) {
      AppToast.error('Not saved', '$e'.replaceFirst('Bad state: ', ''));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = Get.find<AuthController>();
    final mayWrite = auth.can(AppPermissions.nursingCarePlans) || auth.can(AppPermissions.createClinicalPlan);
    return AppCard(
      key: const Key('ward-handover-notes'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Handover notes', style: context.text.cardTitle),
          const SizedBox(height: AppSpacing.sm),
          StreamBuilder<List<WardHandover>>(
            stream: _notes,
            builder: (context, snap) {
              final notes = (snap.data ?? const <WardHandover>[]).take(5).toList();
              if (notes.isEmpty) {
                return Text('No handover kept for this ward yet.', style: context.text.caption);
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final n in notes)
                    Padding(
                      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                      child: AppInset(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${DateFormat('d MMM, HH:mm').format(n.writtenAt)} · ${n.writtenByName}',
                              style: context.text.label,
                            ),
                            const SizedBox(height: AppSpacing.xs),
                            Text(n.note, style: context.text.body),
                          ],
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
          if (mayWrite) ...[
            const SizedBox(height: AppSpacing.sm),
            TextField(
              key: const Key('ward-handover-note'),
              controller: _note,
              maxLines: null,
              minLines: 2,
              decoration: const InputDecoration(labelText: 'Hand over to the next shift'),
            ),
            const SizedBox(height: AppSpacing.sm),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton.icon(
                key: const Key('ward-handover-save'),
                onPressed: _saving ? null : _save,
                icon: const Icon(LucideIcons.save, size: AppDimensions.iconSm),
                label: const Text('Keep handover'),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// One patient's handover: Situation, Background, Assessment,
/// Recommendation, with their code status, isolation and allergies beside.
class _SbarCard extends StatelessWidget {
  final ClinicalService admission;
  final Patient? patient;
  final WardSbar sbar;

  const _SbarCard({required this.admission, required this.patient, required this.sbar});

  @override
  Widget build(BuildContext context) {
    Widget line(String letter, String text) => Padding(
      padding: const EdgeInsets.only(top: AppSpacing.xs),
      child: Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: '$letter  ',
              style: context.text.label.copyWith(fontWeight: FontWeight.w700),
            ),
            TextSpan(text: text, style: context.text.body),
          ],
        ),
      ),
    );
    return AppCard(
      key: Key('ward-sbar-${admission.id}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            children: [
              if (patient != null) AllergyBannerChip(patient: patient!),
              WardCareChips(encounterId: admission.id),
            ],
          ),
          line('S', sbar.situation),
          line('B', sbar.background),
          line('A', sbar.assessment),
          line('R', sbar.recommendation),
        ],
      ),
    );
  }
}
