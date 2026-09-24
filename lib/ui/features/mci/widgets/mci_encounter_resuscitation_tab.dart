import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/models/clinical_authorship.dart';
import '../../../../data/models/clinical_entry.dart';
import '../../auth/controllers/auth_controller.dart';
import '../../common/widgets/app_toast.dart';
import '../../../../data/models/clinical_service.dart';
import '../../../../data/models/mci_intake.dart';
import '../../../../data/models/patient.dart';
import '../../../../data/models/triage_event.dart';
import '../../../../data/services/database_service.dart';
import '../../../widgets/edit_triage_dialog.dart';
import '../../patient/controllers/patient_controller.dart';
import '../../patient/widgets/triage_audit_timeline.dart';
import '../../workspace/widgets/patient_scope.dart';
import 'anatomical_injury_selector.dart';
import 'detailed_injury_map.dart';
import 'mci_theme.dart';
import 'merge_mci_patient_dialog.dart';

class MciEncounterResuscitationTab extends StatefulWidget {
  final ClinicalService encounter;
  final Patient patient;
  final bool canEdit;

  const MciEncounterResuscitationTab({
    super.key,
    required this.encounter,
    required this.patient,
    this.canEdit = true,
  });

  @override
  State<MciEncounterResuscitationTab> createState() =>
      _MciEncounterResuscitationTabState();
}

class _MciEncounterResuscitationTabState
    extends State<MciEncounterResuscitationTab> {
  final TextEditingController _noteCtrl = TextEditingController();
  bool _isSavingNote = false;

  // Primary survey rapid state
  String _hemorrhageStatus = 'Controlled';
  String _airwayStatus = 'Patent';
  String _breathingStatus = 'Normal';
  String _circulationStatus = 'Pulse Palpable';
  String _neuroStatus = 'Alert';

  late List<AnatomicalInjury> _injuries;
  late Stream<List<TriageEvent>> _triageEventsStream;

  @override
  void initState() {
    super.initState();
    _injuries = _parseInitialInjuries();
    _initTriageStream();
    _followVitals();
  }

  /// This casualty's vitals, from their own chart session. The MCI portal
  /// is never mounted under a PatientScope, and the old fallback read the
  /// focused workspace chart, which is another patient whenever one is open.
  void _followVitals() {
    try {
      PatientScope.sessionFor(widget.patient.id)
          .bindEncounterVitals(widget.encounter.id);
    } catch (_) {
      // No session registry (a bare widget test): the card shows no vitals.
    }
  }

  @override
  void didUpdateWidget(covariant MciEncounterResuscitationTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.encounter.id != widget.encounter.id) {
      _initTriageStream();
    }
  }

  void _initTriageStream() {
    final db = Get.isRegistered<DatabaseService>()
        ? Get.find<DatabaseService>()
        : null;
    _triageEventsStream = db != null
        ? db.getTriageEventsStream(widget.encounter.id)
        : const Stream.empty();
  }

  @override
  void dispose() {
    _noteCtrl.dispose();
    super.dispose();
  }

  List<AnatomicalInjury> _parseInitialInjuries() {
    // The column is the source of truth. Rows written before it existed, and
    // not yet reached by the migration's backfill, still carry the findings
    // as text in referralSource.
    final stored = widget.encounter.anatomicalInjuries;
    if (stored != null) return List.of(stored);
    return AnatomicalInjury.parseLegacyReferralSource(
      widget.encounter.referralSource,
    );
  }

  Color _getTriageColor(ErTriageLevel? level) {
    switch (level) {
      case ErTriageLevel.immediate:
        return MciTheme.triageRed;
      case ErTriageLevel.urgent:
        return MciTheme.triageYellow;
      case ErTriageLevel.nonUrgent:
        return MciTheme.triageGreen;
      case ErTriageLevel.expectant:
        return MciTheme.triageBlue;
      case ErTriageLevel.deceased:
        return MciTheme.triageBlack;
      case null:
        return const Color(0xFF64748B);
    }
  }

  Color _getTriageTextColor(ErTriageLevel? level) {
    if (level == ErTriageLevel.urgent) return MciTheme.onTriageYellow;
    return Colors.white;
  }

  void _openRetriageDialog() {
    showEditTriageDialog(context, widget.encounter);
  }

  void _openMergeDialog() {
    final effectivePatient = Get.isRegistered<PatientController>()
        ? (Get.find<PatientController>().patientsById[widget.patient.id] ??
              Get.find<PatientController>().patientsById[widget
                  .encounter
                  .patientId] ??
              widget.patient)
        : widget.patient;
    showMergeMciPatientDialog(context, effectivePatient);
  }

  Future<void> _openInjuryEditor() async {
    List<AnatomicalInjury> temp = List.from(_injuries);
    final updated = await showDialog<List<AnatomicalInjury>>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(LucideIcons.userCheck, color: Color(0xFFDC2626)),
            SizedBox(width: 8),
            Text('Anatomical Injury Map'),
          ],
        ),
        // Wide enough to keep both figures side by side at the size a
        // gloved hand needs, and capped to the screen on a smaller device
        // (where the selector stacks them instead).
        //
        // The selector is taller than any fixed box once both figures, the
        // finding picker and the recorded injuries are showing, so let it
        // scroll. AlertDialog bounds the content's height, and the tight
        // width keeps the dialog's intrinsic-width pass from descending into
        // the selector's LayoutBuilders.
        content: SizedBox(
          width: math.min(720, MediaQuery.of(ctx).size.width * 0.9),
          child: SingleChildScrollView(
            child: AnatomicalInjurySelector(
              initialInjuries: temp,
              onChanged: (list) => temp = list,
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(null),
            child: const Text('Cancel'),
          ),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFDC2626),
              foregroundColor: Colors.white,
            ),
            icon: const Icon(LucideIcons.save, size: 16),
            label: const Text('Save Injuries'),
            onPressed: () => Navigator.of(ctx).pop(temp),
          ),
        ],
      ),
    );

    if (updated != null && mounted) {
      setState(() => _injuries = updated);

      // Clear the legacy text first. This is a whole-row update built from a
      // stale encounter, so it has to land before the injury write, not
      // after it.
      final referral = widget.encounter.referralSource;
      if (referral != null && referral.contains('[Injuries:')) {
        await Get.find<PatientController>().updateEncounter(
          widget.encounter.copyWith(
            referralSource:
                AnatomicalInjury.stripLegacyInjuries(referral) ?? '',
          ),
        );
      }

      if (Get.isRegistered<DatabaseService>()) {
        await Get.find<DatabaseService>().setEncounterAnatomicalInjuries(
          widget.encounter.id,
          updated,
        );
      }
    }
  }

  Future<void> _openDetailedInjuryMap() async {
    List<AnatomicalInjury> temp = List.from(_injuries);
    final media = MediaQuery.of(context);
    final updated = await showDialog<List<AnatomicalInjury>>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(LucideIcons.crosshair, color: Color(0xFFDC2626)),
            SizedBox(width: 8),
            Text('Detailed Injury Map'),
          ],
        ),
        // Deliberately large: this is the precision tool, and the figure is
        // 1:2.4, so height is what it wants.
        content: SizedBox(
          width: math.min(760, media.size.width * 0.92),
          height: media.size.height * 0.78,
          child: DetailedInjuryMap(
            initialInjuries: temp,
            ageBand: MciAgeBand.forAge(widget.patient.age),
            onChanged: (list) => temp = list,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(null),
            child: const Text('Cancel'),
          ),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFDC2626),
              foregroundColor: Colors.white,
            ),
            icon: const Icon(LucideIcons.save, size: 16),
            label: const Text('Save Injuries'),
            onPressed: () => Navigator.of(ctx).pop(temp),
          ),
        ],
      ),
    );

    if (updated != null && mounted) {
      setState(() => _injuries = updated);
      if (Get.isRegistered<DatabaseService>()) {
        await Get.find<DatabaseService>().setEncounterAnatomicalInjuries(
          widget.encounter.id,
          updated,
        );
      }
    }
  }

  Future<void> _recordQuickVitals() async {
    final sysCtrl = TextEditingController();
    final diaCtrl = TextEditingController();
    final hrCtrl = TextEditingController();
    final rrCtrl = TextEditingController();
    final spo2Ctrl = TextEditingController();
    final tempCtrl = TextEditingController();

    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(LucideIcons.heartPulse, color: Color(0xFFDC2626)),
            SizedBox(width: 8),
            Text('Rapid Vitals Entry'),
          ],
        ),
        content: SingleChildScrollView(
          child: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: sysCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Systolic BP',
                          hintText: '120',
                          suffixText: 'mmHg',
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextField(
                        controller: diaCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Diastolic BP',
                          hintText: '80',
                          suffixText: 'mmHg',
                          isDense: true,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: hrCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Heart Rate',
                          hintText: '85',
                          suffixText: 'bpm',
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextField(
                        controller: rrCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Resp Rate',
                          hintText: '18',
                          suffixText: '/min',
                          isDense: true,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: spo2Ctrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'SpO2',
                          hintText: '98',
                          suffixText: '%',
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextField(
                        controller: tempCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Temp',
                          hintText: '36.8',
                          suffixText: '°C',
                          isDense: true,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFDC2626),
              foregroundColor: Colors.white,
            ),
            onPressed: () async {
              final sys = sysCtrl.text.trim();
              final dia = diaCtrl.text.trim();
              final bp = (sys.isNotEmpty && dia.isNotEmpty)
                  ? '$sys/$dia'
                  : null;
              final hr = int.tryParse(hrCtrl.text.trim());
              final rr = int.tryParse(rrCtrl.text.trim());
              final spo2 = int.tryParse(spo2Ctrl.text.trim());
              final temp = double.tryParse(tempCtrl.text.trim());

              final entry = VitalEntry(
                id: 'vit_${DateTime.now().millisecondsSinceEpoch}',
                patientId: widget.patient.id,
                encounterId: widget.encounter.id,
                timestamp: DateTime.now(),
                bloodPressure: bp,
                heartRate: hr,
                respiratoryRate: rr,
                spo2: spo2,
                temperature: temp,
              );

              final patientCtrl = Get.find<PatientController>();
              await patientCtrl.addVitalEntry(entry);
              if (ctx.mounted) Navigator.of(ctx).pop();
            },
            child: const Text('Save Vitals'),
          ),
        ],
      ),
    );
  }

  Future<void> _saveTraumaNote() async {
    final noteText = _noteCtrl.text.trim();
    if (noteText.isEmpty) return;

    // The person typing, not whoever opened the encounter: in a resuscitation
    // several people work one patient, and the note is the account of the one
    // who wrote it. Refused rather than attributed to "Trauma Clinician",
    // which named nobody who could be asked about it afterwards.
    final author = ClinicalAuthor.of(Get.find<AuthController>().user.value);
    if (author == null) {
      AppToast.error('Cannot save this note', ClinicalAuthor.refusalMessage);
      return;
    }

    setState(() => _isSavingNote = true);
    try {
      final patientCtrl = Get.find<PatientController>();
      final entry = ClinicalEntry(
        id: '',
        encounterId: widget.encounter.id,
        patientId: widget.patient.id,
        type: ClinicalEntryType.genericNote,
        authorId: author.id,
        authorName: author.name,
        authorRole: author.role,
        createdAt: DateTime.now(),
        genericNote: GenericNoteData(
          title: 'Trauma Resuscitation Note',
          content: noteText,
        ),
      );
      await patientCtrl.addClinicalEntry(entry);
      _noteCtrl.clear();
    } finally {
      if (mounted) setState(() => _isSavingNote = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final triageColor = _getTriageColor(widget.encounter.triageLevel);
    final triageTextColor = _getTriageTextColor(widget.encounter.triageLevel);
    final tag = widget.encounter.casualtyTag ?? 'TAG-NONE';

    // This casualty's vitals, resolved by patient id (see _followVitals).
    List<VitalEntry> vitalsList;
    try {
      vitalsList = PatientScope.sessionFor(widget.patient.id)
          .selectedEncounterVitals
          .where((v) => v.encounterId == widget.encounter.id)
          .toList();
    } catch (_) {
      vitalsList = const <VitalEntry>[];
    }
    final latestVital = vitalsList.isNotEmpty ? vitalsList.first : null;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1200),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // ── 1. CASUALTY TRIAGE & IDENTIFIER BANNER ──
              Container(
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF1E293B) : Colors.white,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: triageColor.withValues(alpha: 0.7),
                    width: 2,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: triageColor.withValues(alpha: 0.15),
                      blurRadius: 10,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                padding: const EdgeInsets.all(16),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    // Large Tag Box
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: triageColor,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            tag,
                            style: TextStyle(
                              color: triageTextColor,
                              fontSize: 22,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 1.1,
                            ),
                          ),
                          Text(
                            widget.encounter.triageLevel?.displayName
                                    .toUpperCase() ??
                                'TRIAGE',
                            style: TextStyle(
                              color: triageTextColor.withValues(alpha: 0.9),
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 1.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 16),

                    // Patient Details
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  widget.patient.name,
                                  style: theme.textTheme.titleMedium?.copyWith(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 18,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              if (widget.patient.isUnidentified) ...[
                                const SizedBox(width: 8),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Colors.amber.withValues(alpha: 0.2),
                                    borderRadius: BorderRadius.circular(4),
                                    border: Border.all(
                                      color: Colors.amber.shade700,
                                    ),
                                  ),
                                  child: Text(
                                    'UNIDENTIFIED',
                                    style: TextStyle(
                                      color: Colors.amber.shade800,
                                      fontWeight: FontWeight.w800,
                                      fontSize: 10,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '${widget.patient.gender.displayName} • ${widget.patient.ageString} • Arrival: ${widget.encounter.timestamp.toString().substring(11, 16)}',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: isDark
                                  ? Colors.grey.shade400
                                  : Colors.grey.shade600,
                            ),
                          ),
                          // Live Retriage Progression indicator (if retriaged)
                          StreamBuilder<List<TriageEvent>>(
                            stream: _triageEventsStream,
                            builder: (context, snap) {
                              final events = snap.data ?? [];
                              if (events.length <= 1)
                                return const SizedBox.shrink();
                              final latest = events.first;
                              if (latest.previousLevel == null)
                                return const SizedBox.shrink();

                              return Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: InkWell(
                                  onTap: () => showTriageAuditHistorySheet(
                                    context,
                                    encounterId: widget.encounter.id,
                                    encounter: widget.encounter,
                                    casualtyTag: tag,
                                    patientName: widget.patient.name,
                                  ),
                                  borderRadius: BorderRadius.circular(4),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        LucideIcons.history,
                                        size: 12,
                                        color: latest.level.color,
                                      ),
                                      const SizedBox(width: 4),
                                      Text(
                                        'Progression: ${latest.previousLevel!.shortName} → ${latest.level.shortName}',
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.bold,
                                          color: latest.level.color,
                                        ),
                                      ),
                                      if (latest.reason != null &&
                                          latest.reason!.isNotEmpty) ...[
                                        const SizedBox(width: 4),
                                        Flexible(
                                          child: Text(
                                            '("${latest.reason}")',
                                            style: TextStyle(
                                              fontSize: 10,
                                              fontStyle: FontStyle.italic,
                                              color: isDark
                                                  ? Colors.grey.shade400
                                                  : Colors.grey.shade600,
                                            ),
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                        ],
                      ),
                    ),

                    // Quick Actions
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        OutlinedButton.icon(
                          icon: const Icon(LucideIcons.history, size: 14),
                          label: const Text('Triage Audit'),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: isDark
                                ? Colors.grey.shade200
                                : Colors.grey.shade800,
                            side: BorderSide(
                              color: isDark
                                  ? const Color(0xFF475569)
                                  : const Color(0xFFCBD5E1),
                            ),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 8,
                            ),
                          ),
                          onPressed: () => showTriageAuditHistorySheet(
                            context,
                            encounterId: widget.encounter.id,
                            encounter: widget.encounter,
                            casualtyTag: tag,
                            patientName: widget.patient.name,
                          ),
                        ),
                        OutlinedButton.icon(
                          icon: const Icon(LucideIcons.repeat, size: 14),
                          label: const Text('Retriage'),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: triageColor,
                            side: BorderSide(color: triageColor),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                          ),
                          onPressed: _openRetriageDialog,
                        ),
                        Builder(
                          builder: (context) {
                            final effectivePatient =
                                Get.isRegistered<PatientController>()
                                ? (Get.find<PatientController>()
                                          .patientsById[widget.patient.id] ??
                                      Get.find<PatientController>()
                                          .patientsById[widget
                                          .encounter
                                          .patientId] ??
                                      widget.patient)
                                : widget.patient;
                            final canMerge =
                                effectivePatient.isUnidentified &&
                                !effectivePatient.isMerged &&
                                effectivePatient.mergedIntoId == null &&
                                effectivePatient.identifiedAt == null;

                            if (!canMerge) return const SizedBox.shrink();

                            return ElevatedButton.icon(
                              icon: const Icon(LucideIcons.link, size: 14),
                              label: const Text('Merge / Identify'),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFF2563EB),
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 8,
                                ),
                              ),
                              onPressed: _openMergeDialog,
                            );
                          },
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              // ── 2. RAPID VITALS DASHBOARD ──
              _buildVitalsCard(theme, isDark, latestVital),
              const SizedBox(height: 16),

              // ── 3. PRIMARY SURVEY (MARCHE / ABCDE) ──
              _buildPrimarySurveyCard(theme, isDark),
              const SizedBox(height: 16),

              // ── 4. ANATOMICAL INJURIES SUMMARY ──
              _buildInjuriesCard(theme, isDark),
              const SizedBox(height: 16),

              // ── 5. RAPID RESUSCITATION & CLINICAL LOG ──
              _buildClinicalLogCard(theme, isDark),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildVitalsCard(ThemeData theme, bool isDark, VitalEntry? v) {
    int? sbp;
    if (v?.bloodPressure != null && v!.bloodPressure!.contains('/')) {
      sbp = int.tryParse(v.bloodPressure!.split('/').first.trim());
    }

    return Container(
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: const Color(0xFFDC2626).withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: const Icon(
                      LucideIcons.heartPulse,
                      color: Color(0xFFDC2626),
                      size: 18,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'Rapid Vitals',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  if (v != null) ...[
                    const SizedBox(width: 8),
                    Text(
                      '(${v.timestamp.toString().substring(11, 16)})',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: Colors.grey,
                      ),
                    ),
                  ],
                ],
              ),
              ElevatedButton.icon(
                icon: const Icon(LucideIcons.plus, size: 14),
                label: const Text('Record Vitals'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFDC2626),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                ),
                onPressed: _recordQuickVitals,
              ),
            ],
          ),
          const SizedBox(height: 16),
          LayoutBuilder(
            builder: (context, constraints) {
              final isWide = constraints.maxWidth >= 600;
              final items = [
                _vitalTile(
                  'BP',
                  v?.bloodPressure ?? '--/--',
                  'mmHg',
                  isCritical: sbp != null && sbp < 90,
                ),
                _vitalTile(
                  'HEART RATE',
                  v?.heartRate != null ? '${v!.heartRate}' : '--',
                  'bpm',
                  isCritical:
                      (v?.heartRate ?? 75) > 115 || (v?.heartRate ?? 75) < 50,
                ),
                _vitalTile(
                  'RESP RATE',
                  v?.respiratoryRate != null ? '${v!.respiratoryRate}' : '--',
                  '/min',
                  isCritical:
                      (v?.respiratoryRate ?? 18) > 26 ||
                      (v?.respiratoryRate ?? 18) < 10,
                ),
                _vitalTile(
                  'SPO2',
                  v?.spo2 != null ? '${v!.spo2}%' : '--%',
                  '%',
                  isCritical: (v?.spo2 ?? 100) < 92,
                ),
                _vitalTile(
                  'TEMP',
                  v?.temperature != null
                      ? '${v!.temperature!.toStringAsFixed(1)}°C'
                      : '--',
                  '°C',
                  isCritical:
                      (v?.temperature ?? 37.0) < 35.0 ||
                      (v?.temperature ?? 37.0) > 38.5,
                ),
              ];

              if (isWide) {
                return Row(
                  children: items
                      .map(
                        (widget) => Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            child: widget,
                          ),
                        ),
                      )
                      .toList(),
                );
              } else {
                return Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: items
                      .map((w) => SizedBox(width: 100, child: w))
                      .toList(),
                );
              }
            },
          ),
        ],
      ),
    );
  }

  Widget _vitalTile(
    String label,
    String value,
    String unit, {
    bool isCritical = false,
  }) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isCritical
            ? const Color(0xFFEF4444).withValues(alpha: 0.12)
            : const Color(0xFF64748B).withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: isCritical ? const Color(0xFFEF4444) : Colors.transparent,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: isCritical
                  ? const Color(0xFFDC2626)
                  : const Color(0xFF64748B),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w900,
              color: isCritical ? const Color(0xFFDC2626) : null,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPrimarySurveyCard(ThemeData theme, bool isDark) {
    return Container(
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: const Color(0xFFD97706).withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: const Icon(
                  LucideIcons.shieldCheck,
                  color: Color(0xFFD97706),
                  size: 18,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                'Primary Survey (MARCHE / ATLS)',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              _surveyPill(
                'M: Massive Bleeding',
                _hemorrhageStatus,
                ['Controlled', 'Tourniquet Placed', 'Active Bleed', 'Packed'],
                (val) => setState(() => _hemorrhageStatus = val),
              ),
              _surveyPill(
                'A: Airway',
                _airwayStatus,
                ['Patent', 'Suctioned', 'Intubated', 'Compromised'],
                (val) => setState(() => _airwayStatus = val),
              ),
              _surveyPill(
                'R: Respiration',
                _breathingStatus,
                ['Normal', 'Decreased', 'Chest Tube Placed', 'O2 High Flow'],
                (val) => setState(() => _breathingStatus = val),
              ),
              _surveyPill(
                'C: Circulation',
                _circulationStatus,
                [
                  'Pulse Palpable',
                  'Weak/Thready',
                  '2x Large Bore IV',
                  'IO Access',
                ],
                (val) => setState(() => _circulationStatus = val),
              ),
              _surveyPill(
                'H: Hypothermia/Neuro',
                _neuroStatus,
                ['Alert', 'Voice', 'Pain', 'Unresponsive'],
                (val) => setState(() => _neuroStatus = val),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _surveyPill(
    String label,
    String selected,
    List<String> options,
    ValueChanged<String> onSelected,
  ) {
    return Container(
      width: 210,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: const Color(0xFF64748B).withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 6),
          DropdownButtonHideUnderline(
            child: DropdownButton<String>(
              isDense: true,
              isExpanded: true,
              value: selected,
              items: options
                  .map(
                    (opt) => DropdownMenuItem(
                      value: opt,
                      child: Text(
                        opt,
                        style: const TextStyle(fontSize: 12),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  )
                  .toList(),
              onChanged: (val) {
                if (val != null) onSelected(val);
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildInjuriesCard(ThemeData theme, bool isDark) {
    return Container(
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: const Color(0xFFDC2626).withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: const Icon(
                      LucideIcons.activity,
                      color: Color(0xFFDC2626),
                      size: 18,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'Documented Injuries (${_injuries.length})',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
              Wrap(
                spacing: 8,
                children: [
                  OutlinedButton.icon(
                    icon: const Icon(LucideIcons.edit, size: 14),
                    label: const Text('Update Injuries'),
                    onPressed: _openInjuryEditor,
                  ),
                  OutlinedButton.icon(
                    icon: const Icon(LucideIcons.crosshair, size: 14),
                    label: const Text('Detailed Map'),
                    onPressed: _openDetailedInjuryMap,
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (_injuries.isEmpty)
            Text(
              'No specific anatomical injuries tagged yet. Click "Update Injuries" to document.',
              style: theme.textTheme.bodySmall?.copyWith(color: Colors.grey),
            )
          else
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: _injuries.map((inj) {
                return Chip(
                  avatar: const Icon(
                    LucideIcons.alertTriangle,
                    size: 14,
                    color: Color(0xFFDC2626),
                  ),
                  label: Text(
                    '${inj.bodyRegion}${inj.isPosterior ? " (Back)" : ""}: ${inj.finding}',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  backgroundColor: const Color(
                    0xFFDC2626,
                  ).withValues(alpha: 0.08),
                  side: const BorderSide(color: Color(0xFFDC2626), width: 0.8),
                );
              }).toList(),
            ),
        ],
      ),
    );
  }

  Widget _buildClinicalLogCard(ThemeData theme, bool isDark) {
    return Container(
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: const Color(0xFF2563EB).withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: const Icon(
                  LucideIcons.fileText,
                  color: Color(0xFF2563EB),
                  size: 18,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                'Trauma Clinical Log & Progress Notes',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: TextField(
                  controller: _noteCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    hintText:
                        'Add quick trauma entry (e.g., "Left chest tube placed, 400ml dark blood drained...")',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF2563EB),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 16,
                  ),
                ),
                icon: _isSavingNote
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(
                          color: Colors.white,
                          strokeWidth: 2,
                        ),
                      )
                    : const Icon(LucideIcons.send, size: 16),
                label: const Text('Add Entry'),
                onPressed: _isSavingNote ? null : _saveTraumaNote,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
