import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:icrc_fieldhospital/ui/design_system/design_system.dart';

import '../../../../../data/models/app_permissions.dart';
import '../../../../../app/routes/app_links.dart';
import '../../../../../data/models/antenatal_visit.dart';
import '../../../../../data/models/clinical_service.dart';
import '../../../../../data/models/delivery_record.dart';
import '../../../../../data/models/labour_record.dart';
import '../../../../../data/models/partograph.dart';
import '../../../../../data/models/patient.dart';
import '../../../../../data/models/pregnancy.dart';
import '../../../../../data/services/database_service.dart';
import '../../../auth/controllers/auth_controller.dart';
import 'partograph_chart.dart';

part 'antenatal_card.dart';
part 'delivery_card.dart';

/// The maternity records of an encounter: the patient's pregnancy and, once
/// she is in labour, the partograph. Shown for a woman whose encounter is on
/// a service line that uses maternity records, or who has an active
/// pregnancy or a recent delivery: pregnancy, antenatal care, labour and
/// partograph, and the delivery with its newborns.
class MaternityTab extends StatefulWidget {
  final Patient? patient;
  final ClinicalService encounter;

  const MaternityTab({super.key, required this.patient, required this.encounter});

  @override
  State<MaternityTab> createState() => _MaternityTabState();
}

class _MaternityTabState extends State<MaternityTab> {
  final DatabaseService _db = Get.find<DatabaseService>();
  final AuthController _auth = Get.find<AuthController>();

  StreamSubscription<List<Pregnancy>>? _pregnancySub;
  StreamSubscription<List<LabourRecord>>? _labourSub;
  StreamSubscription<List<PartographObservation>>? _observationSub;
  StreamSubscription<List<Delivery>>? _deliverySub;
  StreamSubscription<List<Newborn>>? _newbornSub;
  StreamSubscription<List<AntenatalVisit>>? _antenatalSub;
  Timer? _clock;

  List<Pregnancy> _pregnancies = const [];
  List<LabourRecord> _labours = const [];
  List<PartographObservation> _observations = const [];
  List<Delivery> _deliveries = const [];
  List<Newborn> _newborns = const [];
  List<AntenatalVisit> _antenatalVisits = const [];
  String? _watchedLabourId;
  bool _loaded = false;

  // A closed visit is read-only (ClinicalService.isClosed).
  bool get _canRecord =>
      !widget.encounter.isClosed &&
      (_auth.can(AppPermissions.recordVitals) || _auth.can(AppPermissions.enterProgressNote));
  bool get _canObserve =>
      !widget.encounter.isClosed && _auth.can(AppPermissions.recordVitals);

  @override
  void initState() {
    super.initState();
    _subscribe();
    // "Fetal heart rate due" and the like depend on the clock, not only data.
    _clock = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void didUpdateWidget(covariant MaternityTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.patient?.id != widget.patient?.id) {
      _cancel();
      _subscribe();
    }
  }

  @override
  void dispose() {
    _cancel();
    _clock?.cancel();
    super.dispose();
  }

  void _subscribe() {
    final id = widget.patient?.id;
    if (id == null) return;
    _pregnancySub = _db.getPregnanciesForPatientStream(id).listen((rows) {
      if (!mounted) return;
      setState(() {
        _pregnancies = rows.toList()..sort((a, b) => b.createdAt.compareTo(a.createdAt));
        _loaded = true;
      });
      _watchObservations();
    }, onError: (Object e) => _toastError('Could not load the pregnancy record', e));
    _labourSub = _db.getLabourRecordsForPatientStream(id).listen((rows) {
      if (!mounted) return;
      setState(() => _labours = rows.toList()..sort((a, b) => b.createdAt.compareTo(a.createdAt)));
      _watchObservations();
    }, onError: (Object e) => _toastError('Could not load the labour record', e));
    _deliverySub = _db.getDeliveriesForPatientStream(id).listen((rows) {
      if (mounted) setState(() => _deliveries = rows);
    }, onError: (Object e) => _toastError('Could not load the delivery record', e));
    _newbornSub = _db.getNewbornsForMotherStream(id).listen((rows) {
      if (mounted) setState(() => _newborns = rows);
    }, onError: (Object e) => _toastError('Could not load the newborns', e));
    _antenatalSub = _db.getAntenatalVisitsForPatientStream(id).listen((rows) {
      if (mounted) setState(() => _antenatalVisits = rows);
    }, onError: (Object e) => _toastError('Could not load the antenatal visits', e));
  }

  void _cancel() {
    _pregnancySub?.cancel();
    _labourSub?.cancel();
    _observationSub?.cancel();
    _deliverySub?.cancel();
    _newbornSub?.cancel();
    _antenatalSub?.cancel();
    _watchedLabourId = null;
    _observations = const [];
  }

  void _toastError(String what, Object e) {
    AppToast.snackbar('Maternity', '$what: $e', snackPosition: SnackPosition.BOTTOM);
  }

  Pregnancy? get _activePregnancy => _pregnancies.firstWhereOrNull((p) => p.isActive);

  /// The pregnancy on show: the active one, else the latest (e.g. just delivered).
  Pregnancy? get _shownPregnancy => _activePregnancy ?? (_pregnancies.isEmpty ? null : _pregnancies.first);

  /// The labour to chart: the pregnancy's open one, else its latest.
  LabourRecord? get _currentLabour {
    final pregnancy = _activePregnancy ?? (_pregnancies.isEmpty ? null : _pregnancies.first);
    if (pregnancy == null) return null;
    final ofPregnancy = _labours.where((l) => l.pregnancyId == pregnancy.id).toList();
    return ofPregnancy.firstWhereOrNull((l) => l.isOpen) ?? (ofPregnancy.isEmpty ? null : ofPregnancy.first);
  }

  void _watchObservations() {
    final labour = _currentLabour;
    if (labour?.id == _watchedLabourId) return;
    _observationSub?.cancel();
    _watchedLabourId = labour?.id;
    setState(() => _observations = const []);
    if (labour == null) return;
    _observationSub = _db.getPartographObservationsStream(labour.id).listen((rows) {
      if (mounted) setState(() => _observations = Partograph.chronological(rows));
    }, onError: (Object e) => _toastError('Could not load the partograph', e));
  }

  // --- Actions -----------------------------------------------------------------

  Future<void> _editPregnancy(Patient patient, Pregnancy? existing) async {
    await showDialog<void>(
      context: context,
      builder: (_) => _PregnancyDialog(
        existing: existing,
        onSave: (p) async {
          if (existing == null) {
            await _db.addPregnancy(Pregnancy(
              id: '',
              patientId: patient.id,
              lmp: p.lmp,
              edd: p.edd,
              eddSource: p.eddSource,
              gravida: p.gravida,
              para: p.para,
              abortions: p.abortions,
              livingChildren: p.livingChildren,
              bloodGroup: p.bloodGroup,
              rhesus: p.rhesus,
              riskFactors: p.riskFactors,
              notes: p.notes,
              createdAt: DateTime.now(),
            ));
          } else {
            await _db.updatePregnancy(p);
          }
        },
      ),
    );
  }

  Future<void> _endPregnancy(Pregnancy pregnancy) async {
    final reasonCtrl = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('End pregnancy record'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Close this pregnancy without a delivery record, e.g. after a miscarriage or when care '
              'ends here. A delivery is recorded from the labour record instead.',
            ),
            const SizedBox(height: 12),
            TextField(
              controller: reasonCtrl,
              decoration: const InputDecoration(labelText: 'Reason'),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          ElevatedButton(onPressed: () => Navigator.pop(context, true), child: const Text('End record')),
        ],
      ),
    );
    if (confirmed != true) return;
    final reason = reasonCtrl.text.trim();
    try {
      await _db.updatePregnancy(pregnancy.copyWith(
        status: PregnancyStatus.ended,
        notes: [
          if (pregnancy.notes != null && pregnancy.notes!.trim().isNotEmpty) pregnancy.notes!.trim(),
          if (reason.isNotEmpty) 'Ended: $reason',
        ].join('\n'),
      ));
    } catch (e) {
      _toastError('Could not end the pregnancy record', e);
    }
  }

  Future<void> _startLabour(Pregnancy pregnancy) async {
    bool ruptured = false;
    DateTime ruptureAt = DateTime.now();
    final notesCtrl = TextEditingController();
    final start = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: const Text('Start partograph'),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Opens the labour record on this encounter. Plot from the active phase (4 cm); '
                  'the alert line starts at the first examination at 4 cm or more.',
                  style: TextStyle(fontSize: 12, color: Colors.grey),
                ),
                const SizedBox(height: 12),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Membranes ruptured'),
                  value: ruptured,
                  onChanged: (v) => setState(() => ruptured = v),
                ),
                if (ruptured)
                  _DateTimeField(
                    label: 'Ruptured at',
                    value: ruptureAt,
                    onChanged: (v) => setState(() => ruptureAt = v),
                  ),
                const SizedBox(height: 8),
                TextField(
                  controller: notesCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(labelText: 'Notes (optional)'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
            ElevatedButton(onPressed: () => Navigator.pop(context, true), child: const Text('Start')),
          ],
        ),
      ),
    );
    if (start != true) return;
    try {
      await _db.addLabourRecord(LabourRecord(
        id: '',
        pregnancyId: pregnancy.id,
        encounterId: widget.encounter.id,
        patientId: pregnancy.patientId,
        membranesRupturedAt: ruptured ? ruptureAt : null,
        notes: notesCtrl.text.trim().isEmpty ? null : notesCtrl.text.trim(),
        createdAt: DateTime.now(),
      ));
    } catch (e) {
      _toastError('Could not start the labour record', e);
    }
  }

  Future<void> _closeLabour(LabourRecord labour, LabourStatus status) async {
    try {
      await _db.updateLabourRecord(labour.copyWith(status: status));
    } catch (e) {
      _toastError('Could not close the labour record', e);
    }
  }

  Future<void> _recordRupture(LabourRecord labour) async {
    DateTime at = DateTime.now();
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: const Text('Membranes ruptured'),
          content: _DateTimeField(label: 'At', value: at, onChanged: (v) => setState(() => at = v)),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
            ElevatedButton(onPressed: () => Navigator.pop(context, true), child: const Text('Save')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    try {
      await _db.updateLabourRecord(labour.copyWith(membranesRupturedAt: at));
    } catch (e) {
      _toastError('Could not record the rupture of membranes', e);
    }
  }

  Future<void> _addObservation(LabourRecord labour) async {
    await showDialog<void>(
      context: context,
      builder: (_) => _ObservationDialog(
        labourId: labour.id,
        recordedByName: _auth.user.value?.name,
        onSave: (o) => _db.addPartographObservation(o),
      ),
    );
  }

  // --- UI ----------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final patient = widget.patient;
    if (patient == null) {
      return const Center(child: Text('The patient record is still loading.'));
    }
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final pregnancy = _shownPregnancy;
    final labour = _currentLabour;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1400),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!_loaded) const LinearProgressIndicator(minHeight: 2),
              _pregnancyCard(isDark, patient, pregnancy),
              if (pregnancy != null) ...[
                const SizedBox(height: 16),
                _antenatalCard(isDark, pregnancy),
              ],
              if (pregnancy != null || labour != null) ...[
                const SizedBox(height: 16),
                _labourCard(isDark, pregnancy, labour),
              ],
              if (pregnancy != null) ...[
                const SizedBox(height: 16),
                _deliveryCard(isDark, patient, pregnancy, labour),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _panel(bool isDark, {required Widget child}) => Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF1E293B) : Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
        ),
        child: child,
      );

  Widget _heading(IconData icon, String title, {List<Widget> trailing = const [], String? subtitle}) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: const Color(0xFFDB2777).withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(icon, color: const Color(0xFFDB2777), size: 22),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
              if (subtitle != null) ...[
                const SizedBox(height: 2),
                Text(subtitle, style: const TextStyle(fontSize: 12, color: Colors.grey)),
              ],
            ],
          ),
        ),
        Wrap(spacing: 8, runSpacing: 8, children: trailing),
      ],
    );
  }

  Widget _chip(String label, {Color color = const Color(0xFF64748B), IconData? icon}) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color.withValues(alpha: 0.5)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[Icon(icon, size: 12, color: color), const SizedBox(width: 4)],
            Text(label, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: color)),
          ],
        ),
      );

  Widget _fact(String label, String value, {Color? color}) => Padding(
        padding: const EdgeInsets.only(right: 28, bottom: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label.toUpperCase(),
                style: const TextStyle(fontSize: 10, color: Colors.grey, letterSpacing: 0.6, fontWeight: FontWeight.w600)),
            const SizedBox(height: 2),
            Text(value, style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: color)),
          ],
        ),
      );

  Widget _pregnancyCard(bool isDark, Patient patient, Pregnancy? pregnancy) {
    if (pregnancy == null) {
      final previous = _pregnancies.length;
      return _panel(
        isDark,
        child: _heading(
          LucideIcons.baby,
          'Pregnancy',
          subtitle: previous == 0
              ? 'No pregnancy recorded for this patient.'
              : 'No active pregnancy. $previous earlier record${previous == 1 ? '' : 's'}.',
          trailing: [
            if (_canRecord)
              ElevatedButton.icon(
                icon: const Icon(LucideIcons.plus, size: 16),
                label: const Text('Record pregnancy'),
                onPressed: () => _editPregnancy(patient, null),
              ),
          ],
        ),
      );
    }

    final now = DateTime.now();
    // A closed pregnancy is dated at its end (delivery), not today.
    final gaDate = pregnancy.isActive ? now : (pregnancy.endedAt ?? now);
    final ga = pregnancy.gestationLabelOn(gaDate);
    final edd = pregnancy.effectiveEdd;
    final gaDays = pregnancy.gestationDaysOn(gaDate);
    final term = gaDays == null
        ? null
        : gaDays < 37 * 7
            ? ('Preterm', Colors.orange)
            : gaDays > 42 * 7
                ? ('Post-term', Colors.redAccent)
                : ('Term', const Color(0xFF10B981));
    final bloodGroup = [pregnancy.bloodGroup, pregnancy.rhesus?.displayName].whereType<String>().join(' ');

    return _panel(
      isDark,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _heading(
            LucideIcons.baby,
            'Pregnancy',
            subtitle: pregnancy.isActive
                ? 'Recorded ${DateFormat('d MMM yyyy').format(pregnancy.createdAt)}'
                : '${pregnancy.status.displayName}'
                    '${pregnancy.endedAt == null ? '' : ' ${DateFormat('d MMM yyyy').format(pregnancy.endedAt!)}'}',
            trailing: [
              if (!pregnancy.isActive) _chip(pregnancy.status.displayName),
              if (_canRecord && pregnancy.isActive)
                OutlinedButton.icon(
                  icon: const Icon(LucideIcons.edit2, size: 14),
                  label: const Text('Edit'),
                  onPressed: () => _editPregnancy(patient, pregnancy),
                ),
              if (_canRecord && pregnancy.isActive)
                TextButton(onPressed: () => _endPregnancy(pregnancy), child: const Text('End record')),
              if (_canRecord && !pregnancy.isActive)
                ElevatedButton.icon(
                  icon: const Icon(LucideIcons.plus, size: 16),
                  label: const Text('Record new pregnancy'),
                  onPressed: () => _editPregnancy(patient, null),
                ),
            ],
          ),
          const Divider(height: 28),
          Wrap(
            children: [
              _fact(pregnancy.isActive ? 'Gestation' : 'Gestation at end', ga ?? 'Unknown — add LMP or EDD'),
              _fact('EDD',
                  edd == null ? '—' : '${DateFormat('d MMM yyyy').format(edd)} (${pregnancy.effectiveEddSource?.displayName})'),
              _fact('Obstetric', pregnancy.obstetricSummary),
              _fact('Blood group', bloodGroup.isEmpty ? '—' : bloodGroup,
                  color: pregnancy.rhesus == Rhesus.negative ? Colors.redAccent : null),
            ],
          ),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              if (term != null) _chip(term.$1, color: term.$2),
              if (pregnancy.rhesus == Rhesus.negative)
                _chip('Rh negative: anti-D after delivery', color: Colors.redAccent, icon: LucideIcons.droplet),
              for (final r in pregnancy.riskFactors) _chip(r, color: Colors.amber.shade800, icon: LucideIcons.triangleAlert),
            ],
          ),
          if (pregnancy.notes != null && pregnancy.notes!.trim().isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(pregnancy.notes!, style: const TextStyle(fontSize: 13)),
          ],
        ],
      ),
    );
  }

  Widget _labourCard(bool isDark, Pregnancy? pregnancy, LabourRecord? labour) {
    if (labour == null) {
      return _panel(
        isDark,
        child: _heading(
          LucideIcons.activity,
          'Labour & partograph',
          subtitle: 'No labour recorded for this pregnancy.',
          trailing: [
            if (_canRecord && pregnancy != null && pregnancy.isActive)
              ElevatedButton.icon(
                icon: const Icon(LucideIcons.play, size: 16),
                label: const Text('Start partograph'),
                onPressed: () => _startLabour(pregnancy),
              ),
          ],
        ),
      );
    }

    final findings = labour.isOpen ? Partograph.findings(_observations, DateTime.now()) : const <PartographFinding>[];
    final time = DateFormat('HH:mm, d MMM');
    final subtitle = [
      'Opened ${time.format(labour.createdAt)}',
      if (labour.activePhaseAt != null) 'active phase from ${DateFormat('HH:mm').format(labour.activePhaseAt!)}',
      if (labour.membranesRupturedAt != null)
        'membranes ruptured ${time.format(labour.membranesRupturedAt!)}'
      else
        'membranes intact',
    ].join(' • ');

    return _panel(
      isDark,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _heading(
            LucideIcons.activity,
            'Labour & partograph',
            subtitle: subtitle,
            trailing: [
              _chip(labour.status.displayName,
                  color: labour.isOpen ? const Color(0xFFDB2777) : const Color(0xFF64748B)),
              if (labour.isOpen && _canObserve)
                ElevatedButton.icon(
                  icon: const Icon(LucideIcons.plus, size: 16),
                  label: const Text('Add observation'),
                  onPressed: () => _addObservation(labour),
                ),
              if (labour.isOpen && _canRecord && labour.membranesRupturedAt == null)
                OutlinedButton(onPressed: () => _recordRupture(labour), child: const Text('Membranes ruptured')),
              if (labour.isOpen && _canRecord)
                PopupMenuButton<LabourStatus>(
                  tooltip: 'Close labour record',
                  onSelected: (s) => _closeLabour(labour, s),
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: LabourStatus.delivered, child: Text('Close: delivered')),
                    PopupMenuItem(value: LabourStatus.transferred, child: Text('Close: transferred / referred')),
                    PopupMenuItem(value: LabourStatus.ended, child: Text('Close: labour ended otherwise')),
                  ],
                  child: const Padding(
                    padding: EdgeInsets.all(8),
                    child: Icon(LucideIcons.ellipsisVertical, size: 18),
                  ),
                ),
            ],
          ),
          if (findings.isNotEmpty) ...[
            const SizedBox(height: 14),
            for (final f in findings) _findingBanner(f),
          ],
          const SizedBox(height: 14),
          if (_observations.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 24),
              child: Text(
                'No observations yet. Add the first examination to start the chart.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.grey),
              ),
            )
          else ...[
            PartographChart(observations: _observations, startedAt: labour.createdAt),
            const SizedBox(height: 16),
            _observationTable(),
          ],
        ],
      ),
    );
  }

  Widget _findingBanner(PartographFinding f) {
    final critical = f.severity == FindingSeverity.critical;
    final color = critical ? Colors.redAccent : Colors.amber.shade800;
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.5)),
      ),
      child: Row(
        children: [
          Icon(critical ? LucideIcons.siren : LucideIcons.triangleAlert, size: 16, color: color),
          const SizedBox(width: 8),
          Expanded(child: Text(f.message, style: TextStyle(fontSize: 13, color: color, fontWeight: FontWeight.w600))),
        ],
      ),
    );
  }

  Widget _observationTable() {
    String v(Object? x) => x == null ? '' : '$x';
    String contractions(PartographObservation o) => o.contractionCount == null
        ? ''
        : '${o.contractionCount}/10${o.contractionSeconds == null ? '' : ' × ${o.contractionSeconds}s'}';
    String urine(PartographObservation o) => [
          if (o.urineVolumeMl != null) '${o.urineVolumeMl} ml',
          if (o.urineProtein != null && o.urineProtein!.isNotEmpty) 'prot ${o.urineProtein}',
          if (o.urineAcetone != null && o.urineAcetone!.isNotEmpty) 'acet ${o.urineAcetone}',
        ].join(', ');
    String oxytocin(PartographObservation o) => [
          if (o.oxytocinUnitsPerL != null) '${o.oxytocinUnitsPerL} U/L',
          if (o.oxytocinDropsPerMin != null) '${o.oxytocinDropsPerMin} dr/min',
        ].join(', ');

    final rows = _observations.reversed.toList();
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: DataTable(
        headingRowHeight: 36,
        dataRowMinHeight: 32,
        dataRowMaxHeight: 44,
        columnSpacing: 18,
        columns: const [
          DataColumn(label: Text('Time')),
          DataColumn(label: Text('FHR'), numeric: true),
          DataColumn(label: Text('Liquor')),
          DataColumn(label: Text('Mould.')),
          DataColumn(label: Text('Cervix'), numeric: true),
          DataColumn(label: Text('Descent')),
          DataColumn(label: Text('Contractions')),
          DataColumn(label: Text('Pulse'), numeric: true),
          DataColumn(label: Text('BP')),
          DataColumn(label: Text('Temp'), numeric: true),
          DataColumn(label: Text('Urine')),
          DataColumn(label: Text('Oxytocin')),
          DataColumn(label: Text('Drugs / notes')),
          DataColumn(label: Text('By')),
        ],
        rows: [
          for (final o in rows)
            DataRow(cells: [
              DataCell(Text(DateFormat('HH:mm d/M').format(o.observedAt))),
              DataCell(Text(v(o.fetalHeartRate))),
              DataCell(Text(o.liquor?.code ?? '')),
              DataCell(Text(v(o.moulding))),
              DataCell(Text(o.cervixCm == null ? '' : '${o.cervixCm} cm')),
              DataCell(Text(o.descentFifths == null ? '' : '${o.descentFifths}/5')),
              DataCell(Text(contractions(o))),
              DataCell(Text(v(o.maternalPulse))),
              DataCell(Text(o.bloodPressure ?? '')),
              DataCell(Text(o.temperature?.toStringAsFixed(1) ?? '')),
              DataCell(Text(urine(o))),
              DataCell(Text(oxytocin(o))),
              DataCell(Text([o.drugsGiven, o.notes].whereType<String>().where((s) => s.isNotEmpty).join(' — '))),
              DataCell(Text(o.recordedByName ?? '')),
            ]),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------------
// Dialogs
// ---------------------------------------------------------------------------------

String? _range(String? v, num min, num max, {bool decimal = false}) {
  if (v == null || v.trim().isEmpty) return null;
  final n = decimal ? double.tryParse(v.trim()) : int.tryParse(v.trim());
  if (n == null) return decimal ? 'Enter a number' : 'Enter a whole number';
  if (n < min || n > max) return 'From $min to $max';
  return null;
}

int? _int(TextEditingController c) => c.text.trim().isEmpty ? null : int.tryParse(c.text.trim());
double? _double(TextEditingController c) => c.text.trim().isEmpty ? null : double.tryParse(c.text.trim());
String? _textOrNull(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();

Widget _numberField(TextEditingController c, String label, num min, num max, {bool decimal = false, String? suffix}) {
  return TextFormField(
    controller: c,
    keyboardType: TextInputType.numberWithOptions(decimal: decimal),
    decoration: InputDecoration(labelText: label, suffixText: suffix, isDense: true),
    validator: (v) => _range(v, min, max, decimal: decimal),
  );
}

Widget _row(List<Widget> children) => Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) const SizedBox(width: 12),
            Expanded(child: children[i]),
          ],
        ],
      ),
    );

Widget _sectionLabel(String s) => Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 8),
      child: Text(s, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
    );

/// A date (and time) shown as text, picked with the platform pickers.
class _DateTimeField extends StatelessWidget {
  final String label;
  final DateTime? value;
  final ValueChanged<DateTime> onChanged;
  final bool withTime;
  final VoidCallback? onClear;

  const _DateTimeField({
    required this.label,
    required this.value,
    required this.onChanged,
    this.withTime = true,
    this.onClear,
  });

  Future<void> _pick(BuildContext context) async {
    final now = DateTime.now();
    final initial = value ?? now;
    final date = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(now.year - 2),
      lastDate: DateTime(now.year + 1),
    );
    if (date == null) return;
    if (!withTime) return onChanged(DateTime(date.year, date.month, date.day));
    if (!context.mounted) return;
    final time = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(initial));
    if (time == null) return;
    onChanged(DateTime(date.year, date.month, date.day, time.hour, time.minute));
  }

  @override
  Widget build(BuildContext context) {
    final text = value == null
        ? 'Not set'
        : DateFormat(withTime ? 'd MMM yyyy, HH:mm' : 'd MMM yyyy').format(value!);
    return InkWell(
      onTap: () => _pick(context),
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          isDense: true,
          suffixIcon: value != null && onClear != null
              ? IconButton(icon: const Icon(LucideIcons.x, size: 16), onPressed: onClear)
              : const Icon(LucideIcons.calendar, size: 16),
        ),
        child: Text(text),
      ),
    );
  }
}

class _PregnancyDialog extends StatefulWidget {
  final Pregnancy? existing;
  final Future<void> Function(Pregnancy pregnancy) onSave;

  const _PregnancyDialog({required this.existing, required this.onSave});

  @override
  State<_PregnancyDialog> createState() => _PregnancyDialogState();
}

class _PregnancyDialogState extends State<_PregnancyDialog> {
  final _formKey = GlobalKey<FormState>();
  late DateTime? _lmp = widget.existing?.lmp;
  late DateTime? _edd = widget.existing?.edd;
  late EddSource _eddSource = widget.existing?.eddSource ?? EddSource.ultrasound;
  late final _gravida = TextEditingController(text: widget.existing?.gravida?.toString() ?? '');
  late final _para = TextEditingController(text: widget.existing?.para?.toString() ?? '');
  late final _abortions = TextEditingController(text: widget.existing?.abortions?.toString() ?? '');
  late final _living = TextEditingController(text: widget.existing?.livingChildren?.toString() ?? '');
  late String? _bloodGroup = widget.existing?.bloodGroup;
  late Rhesus? _rhesus = widget.existing?.rhesus;
  late final Set<String> _risks = {...?widget.existing?.riskFactors};
  late final _notes = TextEditingController(text: widget.existing?.notes ?? '');
  final _customRisk = TextEditingController();
  bool _saving = false;
  String? _error;

  Pregnancy get _draft {
    final base = widget.existing ?? Pregnancy(id: '', patientId: '', createdAt: DateTime.now());
    return base.copyWith(
      lmp: _lmp,
      edd: _edd,
      eddSource: _edd == null ? null : _eddSource,
      clearLmp: _lmp == null,
      clearEdd: _edd == null,
      gravida: _int(_gravida),
      para: _int(_para),
      abortions: _int(_abortions),
      livingChildren: _int(_living),
      bloodGroup: _bloodGroup,
      rhesus: _rhesus,
      riskFactors: _risks.toList(),
      notes: _textOrNull(_notes),
    );
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    if (_lmp != null && _edd != null && !_lmp!.isBefore(_edd!)) {
      setState(() => _error = 'The LMP must come before the EDD.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.onSave(_draft);
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = '$e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final preview = _draft;
    final ga = preview.gestationLabelOn(DateTime.now());
    final edd = preview.effectiveEdd;
    final customRisks = _risks.where((r) => !Pregnancy.commonRiskFactors.contains(r)).toList();

    return AlertDialog(
      title: Text(widget.existing == null ? 'Record pregnancy' : 'Edit pregnancy'),
      content: SizedBox(
        width: 560,
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _sectionLabel('Dates'),
                _row([
                  _DateTimeField(
                    label: 'Last menstrual period',
                    value: _lmp,
                    withTime: false,
                    onChanged: (v) => setState(() => _lmp = v),
                    onClear: () => setState(() => _lmp = null),
                  ),
                  _DateTimeField(
                    label: 'EDD (ultrasound / clinical)',
                    value: _edd,
                    withTime: false,
                    onChanged: (v) => setState(() => _edd = v),
                    onClear: () => setState(() => _edd = null),
                  ),
                ]),
                if (_edd != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: AppTabBar<EddSource>(
                      selectedValue: _eddSource == EddSource.lmp ? EddSource.clinical : _eddSource,
                      items: const [
                        AppTabItem(value: EddSource.ultrasound, label: 'Ultrasound'),
                        AppTabItem(value: EddSource.clinical, label: 'Clinical estimate'),
                      ],
                      onSelected: (s) => setState(() => _eddSource = s),
                    ),
                  ),
                Text(
                  edd == null
                      ? 'Enter the LMP, or an EDD from ultrasound, to date the pregnancy.'
                      : 'EDD ${DateFormat('d MMM yyyy').format(edd)} '
                          '(${preview.effectiveEddSource?.displayName})${ga == null ? '' : ' • today $ga'}',
                  style: const TextStyle(fontSize: 12, color: Colors.grey),
                ),
                const SizedBox(height: 16),
                _sectionLabel('Obstetric history'),
                _row([
                  _numberField(_gravida, 'Gravida', 1, 30),
                  _numberField(_para, 'Para', 0, 30),
                  _numberField(_abortions, 'Abortions', 0, 30),
                  _numberField(_living, 'Living children', 0, 30),
                ]),
                _sectionLabel('Blood group'),
                _row([
                  DropdownButtonFormField<String?>(
                    initialValue: _bloodGroup,
                    decoration: const InputDecoration(labelText: 'ABO', isDense: true),
                    items: const [
                      DropdownMenuItem(value: null, child: Text('Unknown')),
                      DropdownMenuItem(value: 'A', child: Text('A')),
                      DropdownMenuItem(value: 'B', child: Text('B')),
                      DropdownMenuItem(value: 'AB', child: Text('AB')),
                      DropdownMenuItem(value: 'O', child: Text('O')),
                    ],
                    onChanged: (v) => setState(() => _bloodGroup = v),
                  ),
                  DropdownButtonFormField<Rhesus?>(
                    initialValue: _rhesus,
                    decoration: const InputDecoration(labelText: 'Rhesus', isDense: true),
                    items: [
                      const DropdownMenuItem(value: null, child: Text('Unknown')),
                      for (final r in Rhesus.values) DropdownMenuItem(value: r, child: Text(r.displayName)),
                    ],
                    onChanged: (v) => setState(() => _rhesus = v),
                  ),
                ]),
                _sectionLabel('Risk factors'),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final r in [...Pregnancy.commonRiskFactors, ...customRisks])
                      FilterChip(
                        label: Text(r, style: const TextStyle(fontSize: 12)),
                        selected: _risks.contains(r),
                        onSelected: (on) => setState(() => on ? _risks.add(r) : _risks.remove(r)),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _customRisk,
                        decoration: const InputDecoration(labelText: 'Other risk factor', isDense: true),
                        onSubmitted: (_) => _addCustomRisk(),
                      ),
                    ),
                    IconButton(icon: const Icon(LucideIcons.plus, size: 18), onPressed: _addCustomRisk),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _notes,
                  maxLines: 2,
                  decoration: const InputDecoration(labelText: 'Notes', isDense: true),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Text(_error!, style: const TextStyle(color: Colors.redAccent, fontSize: 12)),
                ],
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: _saving ? null : () => Navigator.pop(context), child: const Text('Cancel')),
        ElevatedButton(onPressed: _saving ? null : _save, child: Text(_saving ? 'Saving…' : 'Save')),
      ],
    );
  }

  void _addCustomRisk() {
    final r = _customRisk.text.trim();
    if (r.isEmpty) return;
    setState(() {
      _risks.add(r);
      _customRisk.clear();
    });
  }
}

class _ObservationDialog extends StatefulWidget {
  final String labourId;
  final String? recordedByName;
  final Future<Object?> Function(PartographObservation observation) onSave;

  const _ObservationDialog({required this.labourId, required this.recordedByName, required this.onSave});

  @override
  State<_ObservationDialog> createState() => _ObservationDialogState();
}

class _ObservationDialogState extends State<_ObservationDialog> {
  final _formKey = GlobalKey<FormState>();
  DateTime _at = DateTime.now();
  final _fhr = TextEditingController();
  Liquor? _liquor;
  int? _moulding;
  final _cervix = TextEditingController();
  int? _descent;
  final _contractions = TextEditingController();
  final _contractionSeconds = TextEditingController();
  final _pulse = TextEditingController();
  final _systolic = TextEditingController();
  final _diastolic = TextEditingController();
  final _temp = TextEditingController();
  final _urineVolume = TextEditingController();
  final _urineProtein = TextEditingController();
  final _urineAcetone = TextEditingController();
  final _oxytocinUnits = TextEditingController();
  final _oxytocinDrops = TextEditingController();
  final _drugs = TextEditingController();
  final _notes = TextEditingController();
  bool _saving = false;
  String? _error;

  PartographObservation get _observation => PartographObservation(
        id: '',
        labourId: widget.labourId,
        observedAt: _at,
        fetalHeartRate: _int(_fhr),
        liquor: _liquor,
        moulding: _moulding,
        cervixCm: _double(_cervix),
        descentFifths: _descent,
        contractionCount: _int(_contractions),
        contractionSeconds: _int(_contractionSeconds),
        maternalPulse: _int(_pulse),
        systolic: _int(_systolic),
        diastolic: _int(_diastolic),
        temperature: _double(_temp),
        urineVolumeMl: _int(_urineVolume),
        urineProtein: _textOrNull(_urineProtein),
        urineAcetone: _textOrNull(_urineAcetone),
        oxytocinUnitsPerL: _double(_oxytocinUnits),
        oxytocinDropsPerMin: _int(_oxytocinDrops),
        drugsGiven: _textOrNull(_drugs),
        notes: _textOrNull(_notes),
        recordedByName: widget.recordedByName,
      );

  bool get _isEmpty {
    final o = _observation;
    return [
      o.fetalHeartRate, o.liquor, o.moulding, o.cervixCm, o.descentFifths, o.contractionCount,
      o.maternalPulse, o.systolic, o.diastolic, o.temperature, o.urineVolumeMl, o.urineProtein,
      o.urineAcetone, o.oxytocinUnitsPerL, o.oxytocinDropsPerMin, o.drugsGiven, o.notes,
    ].every((x) => x == null);
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    if (_isEmpty) {
      setState(() => _error = 'Enter at least one observation.');
      return;
    }
    if ((_int(_systolic) == null) != (_int(_diastolic) == null)) {
      setState(() => _error = 'Enter both systolic and diastolic blood pressure.');
      return;
    }
    if (_at.isAfter(DateTime.now().add(const Duration(minutes: 5)))) {
      setState(() => _error = 'The observation time is in the future.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.onSave(_observation);
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = '$e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Partograph observation'),
      content: SizedBox(
        width: 600,
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _DateTimeField(label: 'Observed at', value: _at, onChanged: (v) => setState(() => _at = v)),
                const SizedBox(height: 16),
                _sectionLabel('Fetus'),
                _row([
                  _numberField(_fhr, 'Fetal heart rate', 40, 250, suffix: '/min'),
                  DropdownButtonFormField<Liquor?>(
                    initialValue: _liquor,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Liquor', isDense: true),
                    items: [
                      const DropdownMenuItem(value: null, child: Text('—')),
                      for (final l in Liquor.values)
                        DropdownMenuItem(value: l, child: Text('${l.code} — ${l.displayName}')),
                    ],
                    onChanged: (v) => setState(() => _liquor = v),
                  ),
                  DropdownButtonFormField<int?>(
                    initialValue: _moulding,
                    decoration: const InputDecoration(labelText: 'Moulding', isDense: true),
                    items: const [
                      DropdownMenuItem(value: null, child: Text('—')),
                      DropdownMenuItem(value: 0, child: Text('0')),
                      DropdownMenuItem(value: 1, child: Text('+')),
                      DropdownMenuItem(value: 2, child: Text('++')),
                      DropdownMenuItem(value: 3, child: Text('+++')),
                    ],
                    onChanged: (v) => setState(() => _moulding = v),
                  ),
                ]),
                _sectionLabel('Progress of labour'),
                _row([
                  _numberField(_cervix, 'Cervix', 0, 10, decimal: true, suffix: 'cm'),
                  DropdownButtonFormField<int?>(
                    initialValue: _descent,
                    decoration: const InputDecoration(labelText: 'Descent (fifths palpable)', isDense: true),
                    items: [
                      const DropdownMenuItem(value: null, child: Text('—')),
                      for (var f = 5; f >= 0; f--) DropdownMenuItem(value: f, child: Text('$f/5')),
                    ],
                    onChanged: (v) => setState(() => _descent = v),
                  ),
                ]),
                _row([
                  _numberField(_contractions, 'Contractions in 10 min', 0, 10),
                  _numberField(_contractionSeconds, 'Each lasting', 1, 300, suffix: 's'),
                ]),
                _sectionLabel('Mother'),
                _row([
                  _numberField(_pulse, 'Pulse', 20, 250, suffix: '/min'),
                  _numberField(_systolic, 'Systolic', 40, 300),
                  _numberField(_diastolic, 'Diastolic', 20, 200),
                  _numberField(_temp, 'Temp', 30, 45, decimal: true, suffix: '°C'),
                ]),
                _row([
                  _numberField(_urineVolume, 'Urine', 0, 5000, suffix: 'ml'),
                  TextFormField(
                    controller: _urineProtein,
                    decoration: const InputDecoration(labelText: 'Protein', hintText: 'e.g. +', isDense: true),
                  ),
                  TextFormField(
                    controller: _urineAcetone,
                    decoration: const InputDecoration(labelText: 'Acetone', hintText: 'e.g. neg', isDense: true),
                  ),
                ]),
                _sectionLabel('Oxytocin and drugs'),
                _row([
                  _numberField(_oxytocinUnits, 'Oxytocin', 0, 100, decimal: true, suffix: 'U/L'),
                  _numberField(_oxytocinDrops, 'Rate', 0, 200, suffix: 'drops/min'),
                ]),
                TextFormField(
                  controller: _drugs,
                  decoration: const InputDecoration(labelText: 'Drugs and IV fluids given', isDense: true),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _notes,
                  maxLines: 2,
                  decoration: const InputDecoration(labelText: 'Notes', isDense: true),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Text(_error!, style: const TextStyle(color: Colors.redAccent, fontSize: 12)),
                ],
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: _saving ? null : () => Navigator.pop(context), child: const Text('Cancel')),
        ElevatedButton(onPressed: _saving ? null : _save, child: Text(_saving ? 'Saving…' : 'Save')),
      ],
    );
  }
}
