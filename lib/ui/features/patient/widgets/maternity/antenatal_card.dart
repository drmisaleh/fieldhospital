part of 'maternity_tab.dart';

// Antenatal care: the visits of a pregnancy, what the latest one calls for,
// and whether the next is overdue.

extension _AntenatalSection on _MaternityTabState {
  List<AntenatalVisit> _visitsOf(Pregnancy pregnancy) =>
      _antenatalVisits.where((v) => v.pregnancyId == pregnancy.id).toList()
        ..sort((a, b) => b.visitedAt.compareTo(a.visitedAt));

  Widget _antenatalCard(bool isDark, Pregnancy pregnancy) {
    final visits = _visitsOf(pregnancy);
    if (visits.isEmpty && !pregnancy.isActive) return const SizedBox.shrink();
    final latest = visits.isEmpty ? null : visits.first;
    final findings = [
      if (pregnancy.isActive) ...AntenatalRules.scheduleFindings(visits, DateTime.now()),
      if (latest != null) ...AntenatalRules.findings(latest, pregnancy),
    ];
    final date = DateFormat('d MMM yyyy');
    final subtitle = latest == null
        ? 'No antenatal visit recorded.'
        : [
            '${visits.length} visit${visits.length == 1 ? '' : 's'}',
            'last ${date.format(latest.visitedAt)}',
            if (latest.nextVisitOn != null && pregnancy.isActive) 'next ${date.format(latest.nextVisitOn!)}',
          ].join(' • ');

    return _panel(
      isDark,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _heading(
            LucideIcons.clipboardList,
            'Antenatal care',
            subtitle: subtitle,
            trailing: [
              if (_canRecord && pregnancy.isActive)
                ElevatedButton.icon(
                  icon: const Icon(LucideIcons.plus, size: 16),
                  label: const Text('Record visit'),
                  onPressed: () => _editAntenatalVisit(pregnancy, null),
                ),
            ],
          ),
          if (findings.isNotEmpty) ...[
            const SizedBox(height: 14),
            for (final f in findings) _findingBanner(f),
          ],
          if (visits.isNotEmpty) ...[
            const SizedBox(height: 14),
            _antenatalTable(pregnancy, visits),
          ],
        ],
      ),
    );
  }

  Widget _antenatalTable(Pregnancy pregnancy, List<AntenatalVisit> visits) {
    String v(Object? x) => x == null ? '' : '$x';
    String tests(AntenatalVisit a) => [
          if (a.hivResult != null) 'HIV ${a.hivResult!.displayName.toLowerCase()}',
          if (a.syphilisResult != null) 'Syph ${a.syphilisResult!.displayName.toLowerCase()}',
          if (a.malariaResult != null) 'Mal ${a.malariaResult!.displayName.toLowerCase()}',
        ].join(', ');
    String urine(AntenatalVisit a) => [
          if (a.urineProtein != null && a.urineProtein!.isNotEmpty) 'prot ${a.urineProtein}',
          if (a.urineGlucose != null && a.urineGlucose!.isNotEmpty) 'glu ${a.urineGlucose}',
        ].join(', ');
    String prevention(AntenatalVisit a) => [
          if (a.ttDose != null && a.ttDose! > 0) 'TT${a.ttDose}',
          if (a.iptDose != null && a.iptDose! > 0) 'IPTp${a.iptDose}',
          if (a.ironFolate == true) 'iron/folate',
          if (a.deworming == true) 'deworming',
        ].join(', ');

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: DataTable(
        headingRowHeight: 36,
        dataRowMinHeight: 32,
        dataRowMaxHeight: 44,
        columnSpacing: 18,
        columns: const [
          DataColumn(label: Text('Date')),
          DataColumn(label: Text('GA')),
          DataColumn(label: Text('Weight'), numeric: true),
          DataColumn(label: Text('BP')),
          DataColumn(label: Text('FH (cm)'), numeric: true),
          DataColumn(label: Text('FHR'), numeric: true),
          DataColumn(label: Text('Presentation')),
          DataColumn(label: Text('Movements')),
          DataColumn(label: Text('Oedema')),
          DataColumn(label: Text('Urine')),
          DataColumn(label: Text('Hb'), numeric: true),
          DataColumn(label: Text('Tests')),
          DataColumn(label: Text('Given')),
          DataColumn(label: Text('Next')),
          DataColumn(label: Text('By')),
          DataColumn(label: Text('')),
        ],
        rows: [
          for (final a in visits)
            DataRow(cells: [
              DataCell(Text(DateFormat('d MMM yyyy').format(a.visitedAt))),
              DataCell(Text(pregnancy.gestationLabelOn(a.visitedAt) ?? '')),
              DataCell(Text(a.weightKg == null ? '' : '${a.weightKg} kg')),
              DataCell(Text(a.bloodPressure ?? '')),
              DataCell(Text(a.fundalHeightCm?.toStringAsFixed(0) ?? '')),
              DataCell(Text(v(a.fetalHeartRate))),
              DataCell(Text(a.presentation?.displayName ?? '')),
              DataCell(Text(a.fetalMovements?.displayName ?? '')),
              DataCell(Text(a.oedema?.displayName ?? '')),
              DataCell(Text(urine(a))),
              DataCell(Text(a.haemoglobin?.toStringAsFixed(1) ?? '')),
              DataCell(Text(tests(a))),
              DataCell(Text(prevention(a))),
              DataCell(Text(a.nextVisitOn == null ? '' : DateFormat('d MMM').format(a.nextVisitOn!))),
              DataCell(Text(a.recordedByName ?? '')),
              DataCell(_canRecord && pregnancy.isActive
                  ? IconButton(
                      tooltip: 'Edit visit',
                      icon: const Icon(LucideIcons.edit2, size: 14),
                      onPressed: () => _editAntenatalVisit(pregnancy, a),
                    )
                  : const SizedBox.shrink()),
            ]),
        ],
      ),
    );
  }

  Future<void> _editAntenatalVisit(Pregnancy pregnancy, AntenatalVisit? existing) async {
    final base = existing ??
        AntenatalVisit(
          id: '',
          pregnancyId: pregnancy.id,
          encounterId: widget.encounter.id,
          patientId: pregnancy.patientId,
          visitedAt: DateTime.now(),
          recordedByName: _auth.user.value?.name,
        );
    await showDialog<void>(
      context: context,
      builder: (_) => _AntenatalVisitDialog(
        base: base,
        pregnancy: pregnancy,
        isNew: existing == null,
        onSave: (visit) async {
          if (existing == null) {
            await _db.addAntenatalVisit(visit);
          } else {
            await _db.updateAntenatalVisit(visit);
          }
        },
      ),
    );
  }
}

class _AntenatalVisitDialog extends StatefulWidget {
  final AntenatalVisit base;
  final Pregnancy pregnancy;
  final bool isNew;
  final Future<void> Function(AntenatalVisit visit) onSave;

  const _AntenatalVisitDialog({
    required this.base,
    required this.pregnancy,
    required this.isNew,
    required this.onSave,
  });

  @override
  State<_AntenatalVisitDialog> createState() => _AntenatalVisitDialogState();
}

class _AntenatalVisitDialogState extends State<_AntenatalVisitDialog> {
  final _formKey = GlobalKey<FormState>();
  late DateTime _visitedAt = widget.base.visitedAt;
  late final _weight = TextEditingController(text: widget.base.weightKg?.toString() ?? '');
  late final _systolic = TextEditingController(text: widget.base.systolic?.toString() ?? '');
  late final _diastolic = TextEditingController(text: widget.base.diastolic?.toString() ?? '');
  late Oedema? _oedema = widget.base.oedema;
  late final _fundal = TextEditingController(text: widget.base.fundalHeightCm?.toString() ?? '');
  late final _fhr = TextEditingController(text: widget.base.fetalHeartRate?.toString() ?? '');
  late FetalPresentation? _presentation = widget.base.presentation;
  late FetalMovements? _movements = widget.base.fetalMovements;
  late final _protein = TextEditingController(text: widget.base.urineProtein ?? '');
  late final _glucose = TextEditingController(text: widget.base.urineGlucose ?? '');
  late final _hb = TextEditingController(text: widget.base.haemoglobin?.toString() ?? '');
  late TestResult? _hiv = widget.base.hivResult;
  late TestResult? _syphilis = widget.base.syphilisResult;
  late TestResult? _malaria = widget.base.malariaResult;
  late final _tt = TextEditingController(text: widget.base.ttDose?.toString() ?? '');
  late final _ipt = TextEditingController(text: widget.base.iptDose?.toString() ?? '');
  late bool _iron = widget.base.ironFolate ?? false;
  late bool _deworming = widget.base.deworming ?? false;
  late final Set<String> _signs = {...widget.base.dangerSigns};
  late final _advice = TextEditingController(text: widget.base.advice ?? '');
  late DateTime? _nextVisit = widget.base.nextVisitOn ??
      (widget.isNew ? DateTime(_visitedAt.year, _visitedAt.month, _visitedAt.day + 28) : null);
  late final _notes = TextEditingController(text: widget.base.notes ?? '');
  bool _saving = false;
  String? _error;

  AntenatalVisit get _visit => AntenatalVisit(
        id: widget.base.id,
        pregnancyId: widget.base.pregnancyId,
        encounterId: widget.base.encounterId,
        patientId: widget.base.patientId,
        visitedAt: _visitedAt,
        weightKg: _double(_weight),
        systolic: _int(_systolic),
        diastolic: _int(_diastolic),
        fundalHeightCm: _double(_fundal),
        fetalHeartRate: _int(_fhr),
        presentation: _presentation,
        fetalMovements: _movements,
        oedema: _oedema,
        urineProtein: _textOrNull(_protein),
        urineGlucose: _textOrNull(_glucose),
        haemoglobin: _double(_hb),
        hivResult: _hiv,
        syphilisResult: _syphilis,
        malariaResult: _malaria,
        ttDose: _int(_tt),
        iptDose: _int(_ipt),
        ironFolate: _iron,
        deworming: _deworming,
        dangerSigns: _signs.toList(),
        advice: _textOrNull(_advice),
        nextVisitOn: _nextVisit,
        notes: _textOrNull(_notes),
        recordedByName: widget.base.recordedByName,
      );

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    String? problem;
    if ((_int(_systolic) == null) != (_int(_diastolic) == null)) {
      problem = 'Enter both systolic and diastolic blood pressure.';
    } else if (_visitedAt.isAfter(DateTime.now().add(const Duration(minutes: 5)))) {
      problem = 'The visit time is in the future.';
    } else if (_nextVisit != null && !_nextVisit!.isAfter(_visitedAt)) {
      problem = 'The next visit must come after this one.';
    }
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.onSave(_visit);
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

  Widget _testField(String label, TestResult? value, ValueChanged<TestResult?> onChanged) {
    return DropdownButtonFormField<TestResult?>(
      initialValue: value,
      decoration: InputDecoration(labelText: label, isDense: true),
      items: [
        const DropdownMenuItem(value: null, child: Text('—')),
        for (final t in TestResult.values) DropdownMenuItem(value: t, child: Text(t.displayName)),
      ],
      onChanged: onChanged,
    );
  }

  @override
  Widget build(BuildContext context) {
    final ga = widget.pregnancy.gestationLabelOn(_visitedAt);
    return AlertDialog(
      title: Text(widget.isNew ? 'Antenatal visit' : 'Edit antenatal visit'),
      content: SizedBox(
        width: 640,
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _DateTimeField(label: 'Visit', value: _visitedAt, onChanged: (v) => setState(() => _visitedAt = v)),
                if (ga != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text('Gestation at this visit: $ga', style: const TextStyle(fontSize: 12, color: Colors.grey)),
                  ),
                const SizedBox(height: 16),
                _sectionLabel('Mother'),
                _row([
                  _numberField(_weight, 'Weight', 20, 250, decimal: true, suffix: 'kg'),
                  _numberField(_systolic, 'Systolic', 40, 300),
                  _numberField(_diastolic, 'Diastolic', 20, 200),
                  DropdownButtonFormField<Oedema?>(
                    initialValue: _oedema,
                    decoration: const InputDecoration(labelText: 'Oedema', isDense: true),
                    items: [
                      const DropdownMenuItem(value: null, child: Text('—')),
                      for (final o in Oedema.values) DropdownMenuItem(value: o, child: Text(o.displayName)),
                    ],
                    onChanged: (v) => setState(() => _oedema = v),
                  ),
                ]),
                _sectionLabel('Fetus'),
                _row([
                  _numberField(_fundal, 'Fundal height', 5, 50, decimal: true, suffix: 'cm'),
                  _numberField(_fhr, 'Fetal heart rate', 40, 250, suffix: '/min'),
                  DropdownButtonFormField<FetalPresentation?>(
                    initialValue: _presentation,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Presentation', isDense: true),
                    items: [
                      const DropdownMenuItem(value: null, child: Text('—')),
                      for (final p in FetalPresentation.values) DropdownMenuItem(value: p, child: Text(p.displayName)),
                    ],
                    onChanged: (v) => setState(() => _presentation = v),
                  ),
                  DropdownButtonFormField<FetalMovements?>(
                    initialValue: _movements,
                    decoration: const InputDecoration(labelText: 'Movements', isDense: true),
                    items: [
                      const DropdownMenuItem(value: null, child: Text('—')),
                      for (final m in FetalMovements.values) DropdownMenuItem(value: m, child: Text(m.displayName)),
                    ],
                    onChanged: (v) => setState(() => _movements = v),
                  ),
                ]),
                _sectionLabel('Tests'),
                _row([
                  TextFormField(
                    controller: _protein,
                    decoration: const InputDecoration(labelText: 'Urine protein', hintText: 'neg, trace, +', isDense: true),
                  ),
                  TextFormField(
                    controller: _glucose,
                    decoration: const InputDecoration(labelText: 'Urine glucose', isDense: true),
                  ),
                  _numberField(_hb, 'Haemoglobin', 2, 25, decimal: true, suffix: 'g/dL'),
                ]),
                _row([
                  _testField('HIV', _hiv, (v) => setState(() => _hiv = v)),
                  _testField('Syphilis', _syphilis, (v) => setState(() => _syphilis = v)),
                  _testField('Malaria', _malaria, (v) => setState(() => _malaria = v)),
                ]),
                _sectionLabel('Given at this visit'),
                _row([
                  _numberField(_tt, 'Tetanus toxoid dose', 0, 5),
                  _numberField(_ipt, 'IPTp (SP) dose', 0, 6),
                ]),
                Wrap(
                  spacing: 8,
                  children: [
                    FilterChip(label: const Text('Iron / folate'), selected: _iron, onSelected: (v) => setState(() => _iron = v)),
                    FilterChip(label: const Text('Deworming'), selected: _deworming, onSelected: (v) => setState(() => _deworming = v)),
                  ],
                ),
                const SizedBox(height: 12),
                _sectionLabel('Danger signs'),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final s in {...AntenatalRules.dangerSigns, ..._signs})
                      FilterChip(
                        label: Text(s, style: const TextStyle(fontSize: 12)),
                        selected: _signs.contains(s),
                        color: AppChip.fill(context, selected: Colors.redAccent.withValues(alpha: 0.2)),
                        onSelected: (on) => setState(() => on ? _signs.add(s) : _signs.remove(s)),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _advice,
                  maxLines: 2,
                  decoration: const InputDecoration(labelText: 'Advice and plan', isDense: true),
                ),
                const SizedBox(height: 12),
                _row([
                  _DateTimeField(
                    label: 'Next visit',
                    value: _nextVisit,
                    withTime: false,
                    onChanged: (v) => setState(() => _nextVisit = v),
                    onClear: () => setState(() => _nextVisit = null),
                  ),
                  TextFormField(controller: _notes, decoration: const InputDecoration(labelText: 'Notes', isDense: true)),
                ]),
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
