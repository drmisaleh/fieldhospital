part of 'maternity_tab.dart';

// The delivery and its babies. A delivery is recorded once per pregnancy,
// which closes the pregnancy and its labour; each live-born baby can then be
// registered as a patient of its own, linked to the mother.

extension _DeliverySection on _MaternityTabState {
  bool get _canRegisterNewborn => _auth.can(AppPermissions.createEncounter);

  Delivery? _deliveryOf(Pregnancy pregnancy) =>
      _deliveries.firstWhereOrNull((d) => d.pregnancyId == pregnancy.id);

  List<Newborn> _babiesOf(Delivery delivery) => _newborns.where((n) => n.deliveryId == delivery.id).toList()
    ..sort((a, b) => a.birthOrder.compareTo(b.birthOrder));

  Widget _deliveryCard(bool isDark, Patient mother, Pregnancy pregnancy, LabourRecord? labour) {
    final delivery = _deliveryOf(pregnancy);
    if (delivery == null) {
      if (!pregnancy.isActive) return const SizedBox.shrink();
      return _panel(
        isDark,
        child: _heading(
          LucideIcons.baby,
          'Delivery',
          subtitle: 'Not yet delivered.',
          trailing: [
            if (_canRecord)
              ElevatedButton.icon(
                icon: const Icon(LucideIcons.baby, size: 16),
                label: const Text('Record delivery'),
                onPressed: () => _recordDelivery(mother, pregnancy, labour),
              ),
          ],
        ),
      );
    }

    final babies = _babiesOf(delivery);
    final findings = DeliveryRules.findings(delivery, babies, motherBloodGroup: mother.bloodGroup);
    final ga = pregnancy.gestationLabelOn(delivery.deliveredAt);
    final loss = delivery.bloodLossMl;
    final perineum = delivery.perineum == null
        ? '—'
        : delivery.perineum == PerineumOutcome.intact
            ? 'Intact'
            : '${delivery.perineum!.displayName}${delivery.perineumRepaired == true ? ', repaired' : ''}';

    return _panel(
      isDark,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _heading(
            LucideIcons.baby,
            'Delivery',
            subtitle: [
              DateFormat('HH:mm, d MMM yyyy').format(delivery.deliveredAt),
              if (ga != null) 'at $ga',
              if (delivery.attendantName != null && delivery.attendantName!.isNotEmpty) delivery.attendantName!,
            ].join(' • '),
            trailing: [
              if (_canRecord)
                OutlinedButton.icon(
                  icon: const Icon(LucideIcons.edit2, size: 14),
                  label: const Text('Edit'),
                  onPressed: () => _editDelivery(delivery),
                ),
              if (_canRecord)
                OutlinedButton.icon(
                  icon: const Icon(LucideIcons.plus, size: 14),
                  label: const Text('Add baby'),
                  onPressed: () => _editNewborn(delivery, null, babies.length + 1),
                ),
            ],
          ),
          const Divider(height: 28),
          Wrap(
            children: [
              _fact(
                'Mode',
                delivery.mode == DeliveryMode.caesarean &&
                        delivery.caesareanIndication != null &&
                        delivery.caesareanIndication!.isNotEmpty
                    ? '${delivery.mode.displayName} — ${delivery.caesareanIndication}'
                    : delivery.mode.displayName,
              ),
              _fact('Blood loss', loss == null ? '—' : '$loss ml',
                  color: loss != null && loss >= DeliveryRules.pphMl ? Colors.redAccent : null),
              _fact('Placenta', delivery.placenta?.displayName ?? '—'),
              _fact('Perineum', perineum),
              _fact('Uterotonic', delivery.uterotonic ?? '—'),
              _fact('Mother', delivery.motherCondition?.displayName ?? '—',
                  color: delivery.motherCondition == MotherCondition.critical ||
                          delivery.motherCondition == MotherCondition.died
                      ? Colors.redAccent
                      : null),
            ],
          ),
          if (delivery.complications.isNotEmpty)
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final c in delivery.complications)
                  _chip(c, color: Colors.redAccent, icon: LucideIcons.triangleAlert),
              ],
            ),
          if (delivery.notes != null && delivery.notes!.trim().isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(delivery.notes!, style: const TextStyle(fontSize: 13)),
          ],
          if (findings.isNotEmpty) ...[
            const SizedBox(height: 14),
            for (final f in findings) _findingBanner(f),
          ],
          const SizedBox(height: 14),
          const Text('Babies', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
          const SizedBox(height: 8),
          if (babies.isEmpty)
            const Text('No baby recorded yet.', style: TextStyle(color: Colors.grey)),
          for (final b in babies) _newbornTile(isDark, mother, delivery, b, babies.length),
        ],
      ),
    );
  }

  Widget _newbornTile(bool isDark, Patient mother, Delivery delivery, Newborn baby, int count) {
    final live = baby.outcome.isLiveBorn;
    final outcomeColor = baby.outcome == BirthOutcome.live ? const Color(0xFF10B981) : Colors.redAccent;
    final facts = [
      baby.sex.displayName,
      if (baby.weightG != null) '${NumberFormat.decimalPattern().format(baby.weightG)} g',
      if (baby.apgarMinuteOne != null || baby.apgarMinuteFive != null)
        'Apgar ${baby.apgarMinuteOne ?? '–'}/${baby.apgarMinuteFive ?? '–'}',
      if (baby.resuscitation != null && baby.resuscitation != Resuscitation.none)
        'Resuscitation: ${baby.resuscitation!.displayName}',
      'Born ${DateFormat('HH:mm').format(baby.bornAt)}',
    ];
    final care = [
      if (baby.breastfedWithinHour == true) 'breastfed within 1 h',
      if (baby.vitaminK == true) 'vitamin K',
      if (baby.eyeProphylaxis == true) 'eye prophylaxis',
    ];

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
      ),
      child: Row(
        children: [
          Icon(LucideIcons.baby, color: outcomeColor, size: 26),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(count > 1 ? 'Baby ${baby.birthOrder}' : 'Baby',
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                    _chip(baby.outcome.displayName, color: outcomeColor),
                  ],
                ),
                const SizedBox(height: 4),
                Text(facts.join(' • '), style: const TextStyle(fontSize: 12)),
                if (care.isNotEmpty)
                  Text('Care: ${care.join(', ')}', style: const TextStyle(fontSize: 12, color: Colors.grey)),
                if (baby.anomalies != null && baby.anomalies!.isNotEmpty)
                  Text('Anomalies: ${baby.anomalies}', style: const TextStyle(fontSize: 12, color: Colors.redAccent)),
              ],
            ),
          ),
          if (baby.isRegistered)
            TextButton.icon(
              icon: const Icon(LucideIcons.externalLink, size: 14),
              label: const Text('Open chart'),
              onPressed: () => context.go(AppLinks.patient(baby.patientId)),
            )
          else if (live && _canRegisterNewborn)
            ElevatedButton.icon(
              icon: const Icon(LucideIcons.userPlus, size: 14),
              label: const Text('Register as patient'),
              onPressed: () => _registerNewborn(mother, baby, count),
            ),
          if (_canRecord)
            IconButton(
              tooltip: 'Edit baby',
              icon: const Icon(LucideIcons.edit2, size: 16),
              onPressed: () => _editNewborn(delivery, baby, baby.birthOrder),
            ),
        ],
      ),
    );
  }

  Future<void> _recordDelivery(Patient mother, Pregnancy pregnancy, LabourRecord? labour) async {
    final base = Delivery(
      id: '',
      pregnancyId: pregnancy.id,
      labourId: labour?.id,
      encounterId: widget.encounter.id,
      patientId: mother.id,
      deliveredAt: DateTime.now(),
      mode: DeliveryMode.spontaneousVaginal,
      attendantName: _auth.user.value?.name,
      createdAt: DateTime.now(),
    );
    await showDialog<void>(
      context: context,
      builder: (_) => _DeliveryDialog(
        base: base,
        withBabies: true,
        onSave: (delivery, babies) async {
          final id = await _db.addDelivery(delivery);
          for (final b in babies) {
            await _db.addNewborn(b.copyWith(deliveryId: id, motherPatientId: mother.id));
          }
        },
      ),
    );
  }

  Future<void> _editDelivery(Delivery delivery) async {
    await showDialog<void>(
      context: context,
      builder: (_) => _DeliveryDialog(
        base: delivery,
        withBabies: false,
        onSave: (d, _) => _db.updateDelivery(d),
      ),
    );
  }

  Future<void> _editNewborn(Delivery delivery, Newborn? existing, int birthOrder) async {
    final base = existing ??
        Newborn(
          id: '',
          deliveryId: delivery.id,
          motherPatientId: delivery.patientId,
          birthOrder: birthOrder,
          bornAt: delivery.deliveredAt,
          sex: NewbornSex.indeterminate,
        );
    await showDialog<void>(
      context: context,
      builder: (_) => _NewbornDialog(
        base: base,
        isNew: existing == null,
        onSave: (baby) async {
          if (existing == null) {
            await _db.addNewborn(baby);
          } else {
            await _db.updateNewborn(baby);
          }
        },
      ),
    );
  }

  Future<void> _registerNewborn(Patient mother, Newborn baby, int count) async {
    final nameCtrl = TextEditingController(
      text: count > 1 ? 'Baby ${baby.birthOrder} of ${mother.name}' : 'Baby of ${mother.name}',
    );
    final idCtrl = TextEditingController();
    final register = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Register newborn as a patient'),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Creates a patient record for the baby, born ${DateFormat('d MMM yyyy, HH:mm').format(baby.bornAt)} '
                '(${baby.sex.displayName.toLowerCase()}), linked to ${mother.name}.',
                style: const TextStyle(fontSize: 12, color: Colors.grey),
              ),
              const SizedBox(height: 12),
              TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'Name')),
              const SizedBox(height: 8),
              TextField(controller: idCtrl, decoration: const InputDecoration(labelText: 'National ID (optional)')),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          ElevatedButton(onPressed: () => Navigator.pop(context, true), child: const Text('Register')),
        ],
      ),
    );
    if (register != true) return;
    try {
      await _db.registerNewborn(
        baby.id,
        name: nameCtrl.text.trim(),
        nationalId: idCtrl.text.trim().isEmpty ? null : idCtrl.text.trim(),
        dateOfBirth: baby.bornAt,
      );
      AppToast.snackbar('Newborn registered', '${nameCtrl.text.trim()} now has a patient record.',
          snackPosition: SnackPosition.BOTTOM);
    } catch (e) {
      _toastError('Could not register the newborn', e);
    }
  }
}

/// The fields of one baby, shared by the delivery and baby dialogs.
class _BabyDraft {
  int birthOrder;
  DateTime bornAt;
  NewbornSex? sex;
  BirthOutcome outcome;
  Resuscitation? resuscitation;
  bool breastfed;
  bool vitaminK;
  bool eyeProphylaxis;
  final TextEditingController weight;
  final TextEditingController apgarOne;
  final TextEditingController apgarFive;
  final TextEditingController anomalies;
  final TextEditingController notes;

  _BabyDraft.from(Newborn b, {bool isNew = false})
      : birthOrder = b.birthOrder,
        bornAt = b.bornAt,
        sex = isNew ? null : b.sex,
        outcome = b.outcome,
        resuscitation = b.resuscitation,
        breastfed = b.breastfedWithinHour ?? false,
        vitaminK = b.vitaminK ?? false,
        eyeProphylaxis = b.eyeProphylaxis ?? false,
        weight = TextEditingController(text: b.weightG?.toString() ?? ''),
        apgarOne = TextEditingController(text: b.apgarMinuteOne?.toString() ?? ''),
        apgarFive = TextEditingController(text: b.apgarMinuteFive?.toString() ?? ''),
        anomalies = TextEditingController(text: b.anomalies ?? ''),
        notes = TextEditingController(text: b.notes ?? '');

  String? check() => sex == null ? 'Choose the sex of baby $birthOrder.' : null;

  Newborn toNewborn(Newborn base) => Newborn(
        id: base.id,
        deliveryId: base.deliveryId,
        motherPatientId: base.motherPatientId,
        birthOrder: birthOrder,
        bornAt: bornAt,
        sex: sex ?? NewbornSex.indeterminate,
        outcome: outcome,
        weightG: _int(weight),
        apgarMinuteOne: _int(apgarOne),
        apgarMinuteFive: _int(apgarFive),
        resuscitation: resuscitation,
        breastfedWithinHour: outcome.isLiveBorn ? breastfed : null,
        vitaminK: outcome.isLiveBorn ? vitaminK : null,
        eyeProphylaxis: outcome.isLiveBorn ? eyeProphylaxis : null,
        anomalies: _textOrNull(anomalies),
        notes: _textOrNull(notes),
        patientId: base.patientId,
      );

  Widget fields(StateSetter setState) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _row([
          _DateTimeField(label: 'Born at', value: bornAt, onChanged: (v) => setState(() => bornAt = v)),
          DropdownButtonFormField<NewbornSex?>(
            initialValue: sex,
            decoration: const InputDecoration(labelText: 'Sex *', isDense: true),
            items: [for (final s in NewbornSex.values) DropdownMenuItem(value: s, child: Text(s.displayName))],
            onChanged: (v) => setState(() => sex = v),
          ),
          DropdownButtonFormField<BirthOutcome>(
            initialValue: outcome,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Outcome', isDense: true),
            items: [for (final o in BirthOutcome.values) DropdownMenuItem(value: o, child: Text(o.displayName))],
            onChanged: (v) => setState(() => outcome = v ?? outcome),
          ),
        ]),
        _row([
          _numberField(weight, 'Weight', 200, 7000, suffix: 'g'),
          _numberField(apgarOne, 'Apgar 1 min', 0, 10),
          _numberField(apgarFive, 'Apgar 5 min', 0, 10),
          DropdownButtonFormField<Resuscitation?>(
            initialValue: resuscitation,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Resuscitation', isDense: true),
            items: [
              const DropdownMenuItem(value: null, child: Text('—')),
              for (final r in Resuscitation.values) DropdownMenuItem(value: r, child: Text(r.displayName)),
            ],
            onChanged: (v) => setState(() => resuscitation = v),
          ),
        ]),
        if (outcome.isLiveBorn)
          Wrap(
            spacing: 8,
            children: [
              FilterChip(
                label: const Text('Breastfed within 1 h'),
                selected: breastfed,
                onSelected: (v) => setState(() => breastfed = v),
              ),
              FilterChip(
                label: const Text('Vitamin K'),
                selected: vitaminK,
                onSelected: (v) => setState(() => vitaminK = v),
              ),
              FilterChip(
                label: const Text('Eye prophylaxis'),
                selected: eyeProphylaxis,
                onSelected: (v) => setState(() => eyeProphylaxis = v),
              ),
            ],
          ),
        const SizedBox(height: 8),
        _row([
          TextFormField(controller: anomalies, decoration: const InputDecoration(labelText: 'Anomalies', isDense: true)),
          TextFormField(controller: notes, decoration: const InputDecoration(labelText: 'Notes', isDense: true)),
        ]),
      ],
    );
  }
}

class _DeliveryDialog extends StatefulWidget {
  final Delivery base;
  final bool withBabies;
  final Future<void> Function(Delivery delivery, List<Newborn> babies) onSave;

  const _DeliveryDialog({required this.base, required this.withBabies, required this.onSave});

  @override
  State<_DeliveryDialog> createState() => _DeliveryDialogState();
}

class _DeliveryDialogState extends State<_DeliveryDialog> {
  final _formKey = GlobalKey<FormState>();
  late DateTime _deliveredAt = widget.base.deliveredAt;
  late DeliveryMode _mode = widget.base.mode;
  late final _indication = TextEditingController(text: widget.base.caesareanIndication ?? '');
  late PlacentaDelivery? _placenta = widget.base.placenta;
  late DateTime? _placentaAt = widget.base.placentaAt;
  late final _bloodLoss = TextEditingController(text: widget.base.bloodLossMl?.toString() ?? '');
  late PerineumOutcome? _perineum = widget.base.perineum;
  late bool _repaired = widget.base.perineumRepaired ?? false;
  late final _uterotonic = TextEditingController(text: widget.base.uterotonic ?? '');
  late final Set<String> _complications = {...widget.base.complications};
  late MotherCondition? _motherCondition = widget.base.motherCondition ?? MotherCondition.stable;
  late final _attendant = TextEditingController(text: widget.base.attendantName ?? '');
  late final _notes = TextEditingController(text: widget.base.notes ?? '');
  late final List<_BabyDraft> _babies = widget.withBabies
      ? [_BabyDraft.from(_blankBaby(1), isNew: true)]
      : [];
  bool _saving = false;
  String? _error;

  Newborn _blankBaby(int order) => Newborn(
        id: '',
        deliveryId: '',
        motherPatientId: widget.base.patientId,
        birthOrder: order,
        bornAt: _deliveredAt,
        sex: NewbornSex.indeterminate,
      );

  Delivery get _delivery => Delivery(
        id: widget.base.id,
        pregnancyId: widget.base.pregnancyId,
        labourId: widget.base.labourId,
        encounterId: widget.base.encounterId,
        patientId: widget.base.patientId,
        deliveredAt: _deliveredAt,
        mode: _mode,
        caesareanIndication: _mode == DeliveryMode.caesarean ? _textOrNull(_indication) : null,
        placenta: _placenta,
        placentaAt: _placentaAt,
        bloodLossMl: _int(_bloodLoss),
        perineum: _mode == DeliveryMode.caesarean ? null : _perineum,
        perineumRepaired: _perineum == null || _perineum == PerineumOutcome.intact ? null : _repaired,
        uterotonic: _textOrNull(_uterotonic),
        complications: _complications.toList(),
        motherCondition: _motherCondition,
        attendantName: _textOrNull(_attendant),
        notes: _textOrNull(_notes),
        createdAt: widget.base.createdAt,
      );

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final problems = [
      if (_deliveredAt.isAfter(DateTime.now().add(const Duration(minutes: 5)))) 'The delivery time is in the future.',
      if (widget.withBabies && _babies.isEmpty) 'Record at least one baby.',
      for (final b in _babies) b.check(),
    ].whereType<String>().toList();
    if (problems.isNotEmpty) {
      setState(() => _error = problems.first);
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.onSave(_delivery, [for (final b in _babies) b.toNewborn(_blankBaby(b.birthOrder))]);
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
    final caesarean = _mode == DeliveryMode.caesarean;
    return AlertDialog(
      title: Text(widget.withBabies ? 'Record delivery' : 'Edit delivery'),
      content: SizedBox(
        width: 680,
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _sectionLabel('Birth'),
                _row([
                  _DateTimeField(
                    label: 'Delivered at',
                    value: _deliveredAt,
                    onChanged: (v) => setState(() => _deliveredAt = v),
                  ),
                  DropdownButtonFormField<DeliveryMode>(
                    initialValue: _mode,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Mode', isDense: true),
                    items: [for (final m in DeliveryMode.values) DropdownMenuItem(value: m, child: Text(m.displayName))],
                    onChanged: (v) => setState(() => _mode = v ?? _mode),
                  ),
                ]),
                if (caesarean)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: TextFormField(
                      controller: _indication,
                      decoration: const InputDecoration(labelText: 'Indication for caesarean', isDense: true),
                    ),
                  ),
                _sectionLabel('Third stage'),
                _row([
                  DropdownButtonFormField<PlacentaDelivery?>(
                    initialValue: _placenta,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Placenta', isDense: true),
                    items: [
                      const DropdownMenuItem(value: null, child: Text('—')),
                      for (final p in PlacentaDelivery.values) DropdownMenuItem(value: p, child: Text(p.displayName)),
                    ],
                    onChanged: (v) => setState(() => _placenta = v),
                  ),
                  _DateTimeField(
                    label: 'Placenta at',
                    value: _placentaAt,
                    onChanged: (v) => setState(() => _placentaAt = v),
                    onClear: () => setState(() => _placentaAt = null),
                  ),
                  _numberField(_bloodLoss, 'Blood loss', 0, 10000, suffix: 'ml'),
                ]),
                TextFormField(
                  controller: _uterotonic,
                  decoration: const InputDecoration(labelText: 'Uterotonic given', isDense: true),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  children: [
                    for (final u in Delivery.commonUterotonics)
                      ActionChip(
                        label: Text(u, style: const TextStyle(fontSize: 12)),
                        onPressed: () => setState(() => _uterotonic.text = u),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                if (!caesarean)
                  _row([
                    DropdownButtonFormField<PerineumOutcome?>(
                      initialValue: _perineum,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Perineum', isDense: true),
                      items: [
                        const DropdownMenuItem(value: null, child: Text('—')),
                        for (final p in PerineumOutcome.values) DropdownMenuItem(value: p, child: Text(p.displayName)),
                      ],
                      onChanged: (v) => setState(() => _perineum = v),
                    ),
                    if (_perineum != null && _perineum != PerineumOutcome.intact)
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        title: const Text('Repaired'),
                        value: _repaired,
                        onChanged: (v) => setState(() => _repaired = v),
                      )
                    else
                      const SizedBox.shrink(),
                  ]),
                _sectionLabel('Complications'),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final c in {...Delivery.commonComplications, ..._complications})
                      FilterChip(
                        label: Text(c, style: const TextStyle(fontSize: 12)),
                        selected: _complications.contains(c),
                        onSelected: (on) => setState(() => on ? _complications.add(c) : _complications.remove(c)),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                _row([
                  DropdownButtonFormField<MotherCondition?>(
                    initialValue: _motherCondition,
                    decoration: const InputDecoration(labelText: "Mother's condition", isDense: true),
                    items: [
                      for (final m in MotherCondition.values) DropdownMenuItem(value: m, child: Text(m.displayName)),
                    ],
                    onChanged: (v) => setState(() => _motherCondition = v),
                  ),
                  TextFormField(
                    controller: _attendant,
                    decoration: const InputDecoration(labelText: 'Attended by', isDense: true),
                  ),
                ]),
                TextFormField(
                  controller: _notes,
                  maxLines: 2,
                  decoration: const InputDecoration(labelText: 'Notes', isDense: true),
                ),
                if (widget.withBabies) ...[
                  const SizedBox(height: 16),
                  for (final b in _babies) ...[
                    Row(
                      children: [
                        Expanded(child: _sectionLabel(_babies.length > 1 ? 'Baby ${b.birthOrder}' : 'Baby')),
                        if (_babies.length > 1)
                          IconButton(
                            tooltip: 'Remove this baby',
                            icon: const Icon(LucideIcons.x, size: 16),
                            onPressed: () => setState(() {
                              _babies.remove(b);
                              for (var i = 0; i < _babies.length; i++) {
                                _babies[i].birthOrder = i + 1;
                              }
                            }),
                          ),
                      ],
                    ),
                    b.fields(setState),
                  ],
                  TextButton.icon(
                    icon: const Icon(LucideIcons.plus, size: 16),
                    label: const Text('Add another baby'),
                    onPressed: () => setState(
                        () => _babies.add(_BabyDraft.from(_blankBaby(_babies.length + 1), isNew: true))),
                  ),
                ],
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

class _NewbornDialog extends StatefulWidget {
  final Newborn base;
  final bool isNew;
  final Future<void> Function(Newborn baby) onSave;

  const _NewbornDialog({required this.base, required this.isNew, required this.onSave});

  @override
  State<_NewbornDialog> createState() => _NewbornDialogState();
}

class _NewbornDialogState extends State<_NewbornDialog> {
  final _formKey = GlobalKey<FormState>();
  late final _BabyDraft _draft = _BabyDraft.from(widget.base, isNew: widget.isNew);
  bool _saving = false;
  String? _error;

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final problem = _draft.check();
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.onSave(_draft.toNewborn(widget.base));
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
      title: Text(widget.isNew ? 'Add baby ${widget.base.birthOrder}' : 'Edit baby ${widget.base.birthOrder}'),
      content: SizedBox(
        width: 640,
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _draft.fields(setState),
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
