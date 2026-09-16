import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/models/blood_compatibility.dart';
import '../../../../data/models/blood_unit.dart';
import '../../../../data/models/isbt128.dart';
import '../../../../data/models/fluid_therapy.dart';
import '../../../../data/models/patient.dart';
import '../../../../data/services/database_service.dart';
import '../../patient/controllers/patient_controller.dart';
import '../../common/widgets/scan_field.dart';
import 'blood_group_dialog.dart';

// The blood bank's own actions: booking a unit in, recording its screening,
// and putting it in a named patient's hands. Every rule these enforce is the
// server's; these dialogs only make them reachable, and say what the server
// said when it refuses.

String _plain(Object e) => '$e'.replaceFirst('Bad state: ', '');

/// Books a unit into the registry. It lands in quarantine whatever screening
/// it arrives with - releasing it is a separate, deliberate act.
class ReceiveBloodUnitDialog extends StatefulWidget {
  const ReceiveBloodUnitDialog({super.key});

  @override
  State<ReceiveBloodUnitDialog> createState() => _ReceiveBloodUnitDialogState();
}

class _ReceiveBloodUnitDialogState extends State<ReceiveBloodUnitDialog> {
  final _donation = TextEditingController();
  final _volume = TextEditingController(text: '280');
  final _supplier = TextEditingController();
  BloodComponent _component = BloodComponent.prbc;
  AboGroup _abo = AboGroup.o;
  RhD _rh = RhD.negative;
  bool _isFresh = false;
  bool _saving = false;
  String? _error;

  /// Whether the bag came with its results. Untested blood still goes to
  /// quarantine; this only saves retyping results someone was handed.
  bool _arrivedScreened = false;
  final Map<BloodScreeningAssay, ScreeningResult> _arrived = {
    for (final a in BloodScreeningAssay.values) a: ScreeningResult.nonReactive,
  };

  @override
  void dispose() {
    _donation.dispose();
    _volume.dispose();
    _supplier.dispose();
    super.dispose();
  }

  /// The shelf life this unit will get, shown before it is booked in rather
  /// than discovered afterwards.
  DateTime get _expiry =>
      BloodUnit.defaultExpiry(_component, _isFresh, DateTime.now());

  /// What will happen when Receive is pressed, said before it is pressed.
  String _receivedAs() {
    if (!_arrivedScreened) {
      return 'lands in quarantine until screening is complete';
    }
    if (_arrived.values.any((r) => r == ScreeningResult.reactive)) {
      return 'a reactive result means this bag cannot be received at all';
    }
    return _arrived.values.every((r) => r == ScreeningResult.nonReactive)
        ? 'goes straight onto the shelf, marked as screened by the supplier'
        : 'lands in quarantine: a partial panel is the same as none';
  }

  Future<void> _save() async {
    final number = Isbt128.canonical(_donation.text) ?? '';
    final volume = double.tryParse(_volume.text.trim());
    if (number.isEmpty) {
      setState(() => _error = 'Enter the donation number.');
      return;
    }
    if (volume == null || volume <= 0) {
      setState(() => _error = 'Enter the volume in mL.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await Get.find<DatabaseService>().receiveBloodUnit(
        donationNumber: number,
        component: _component,
        abo: _abo,
        rh: _rh,
        volumeMl: volume,
        isFresh: _isFresh,
        supplierRef:
            _supplier.text.trim().isEmpty ? null : _supplier.text.trim(),
        screening: _arrivedScreened
            ? {
                for (final e in _arrived.entries)
                  if (e.value != ScreeningResult.pending)
                    e.key: BloodScreening(
                        result: e.value, testedAt: DateTime.now()),
              }
            : const {},
      );
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = _plain(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Receive a unit'),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(
                  child: TextField(
                    key: const Key('bb-donation'),
                    controller: _donation,
                    decoration: const InputDecoration(
                      labelText: 'Donation number *',
                      helperText: 'Everything downstream keys on this',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: IconButton.filledTonal(
                    key: const Key('bb-scan-donation'),
                    tooltip: 'Scan the bag',
                    onPressed: () async {
                      final scanned = await showModalBottomSheet<String>(
                        context: context,
                        isScrollControlled: true,
                        builder: (_) =>
                            const ScanSheet(title: 'the donation number'),
                      );
                      if (scanned == null || !mounted) return;
                      final wrongBarcode = Isbt128.refusal(scanned);
                      final canonical = Isbt128.canonical(scanned);
                      setState(() {
                        if (wrongBarcode != null || canonical == null) {
                          // Storing the product code as a donation number
                          // would poison every match downstream.
                          _error = wrongBarcode ??
                              'That scan carries no donation number.';
                          return;
                        }
                        _error = null;
                        _donation.text = canonical;
                      });
                    },
                    icon: const Icon(LucideIcons.scanLine, size: 18),
                  ),
                ),
              ]),
              const SizedBox(height: 10),
              DropdownButtonFormField<BloodComponent>(
                key: const Key('bb-component'),
                initialValue: _component,
                isExpanded: true,
                decoration: const InputDecoration(
                    labelText: 'Component',
                    border: OutlineInputBorder(),
                    isDense: true),
                items: [
                  for (final c in BloodComponent.values)
                    DropdownMenuItem(value: c, child: Text(c.displayName)),
                ],
                onChanged: (v) => setState(() {
                  _component = v ?? _component;
                  if (_component != BloodComponent.wholeBlood) _isFresh = false;
                }),
              ),
              const SizedBox(height: 10),
              Row(children: [
                Expanded(
                  child: DropdownButtonFormField<AboGroup>(
                    key: const Key('bb-abo'),
                    initialValue: _abo,
                    decoration: const InputDecoration(
                        labelText: 'ABO',
                        border: OutlineInputBorder(),
                        isDense: true),
                    items: [
                      for (final g in AboGroup.values)
                        DropdownMenuItem(value: g, child: Text(g.label)),
                    ],
                    onChanged: (v) => setState(() => _abo = v ?? _abo),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: DropdownButtonFormField<RhD>(
                    key: const Key('bb-rh'),
                    initialValue: _rh,
                    isExpanded: true,
                    decoration: const InputDecoration(
                        labelText: 'RhD',
                        border: OutlineInputBorder(),
                        isDense: true),
                    items: [
                      for (final r in RhD.values)
                        DropdownMenuItem(
                            value: r,
                            child: Text(r.displayName,
                                overflow: TextOverflow.ellipsis)),
                    ],
                    onChanged: (v) => setState(() => _rh = v ?? _rh),
                  ),
                ),
              ]),
              const SizedBox(height: 10),
              TextField(
                key: const Key('bb-volume'),
                controller: _volume,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                    labelText: 'Volume (mL) *',
                    border: OutlineInputBorder(),
                    isDense: true),
              ),
              if (_component == BloodComponent.wholeBlood)
                CheckboxListTile(
                  key: const Key('bb-fresh'),
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  title: const Text(
                    'Fresh, from the walking donor panel (24 hours, not 35 days)',
                    style: TextStyle(fontSize: 13),
                  ),
                  value: _isFresh,
                  onChanged: (v) => setState(() => _isFresh = v ?? false),
                ),
              const SizedBox(height: 10),
              TextField(
                controller: _supplier,
                decoration: const InputDecoration(
                    labelText: 'Supplier reference',
                    border: OutlineInputBorder(),
                    isDense: true),
              ),
              const SizedBox(height: 4),
              CheckboxListTile(
                key: const Key('bb-arrived-screened'),
                dense: true,
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: const Text('Arrived already screened',
                    style: TextStyle(fontSize: 13)),
                subtitle: const Text(
                  'The supplier tested it and the results are on the paperwork',
                  style: TextStyle(fontSize: 11),
                ),
                value: _arrivedScreened,
                onChanged: (v) => setState(() => _arrivedScreened = v ?? false),
              ),
              if (_arrivedScreened)
                for (final assay in BloodScreeningAssay.values)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Row(children: [
                      SizedBox(
                        width: 84,
                        child: Text(assay.displayName,
                            style: const TextStyle(fontSize: 12)),
                      ),
                      Expanded(
                        child: SegmentedButton<ScreeningResult>(
                          key: Key('bb-arrived-${assay.name}'),
                          showSelectedIcon: false,
                          style: const ButtonStyle(
                              visualDensity: VisualDensity.compact),
                          segments: const [
                            ButtonSegment(
                                value: ScreeningResult.nonReactive,
                                label: Text('Non-reactive')),
                            ButtonSegment(
                                value: ScreeningResult.reactive,
                                label: Text('Reactive')),
                            ButtonSegment(
                                value: ScreeningResult.pending,
                                label: Text('Not stated')),
                          ],
                          selected: {_arrived[assay]!},
                          onSelectionChanged: (v) =>
                              setState(() => _arrived[assay] = v.first),
                        ),
                      ),
                    ]),
                  ),
              const SizedBox(height: 12),
              Container(
                key: const Key('bb-receive-outcome'),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFF0D9488).withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  'Expires ${DateFormat('dd MMM yyyy HH:mm').format(_expiry)} · '
                  '${_receivedAs()}',
                  style: const TextStyle(fontSize: 12, color: Color(0xFF0F766E)),
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 10),
                Text(_error!,
                    key: const Key('bb-receive-error'),
                    style:
                        const TextStyle(color: Color(0xFFDC2626), fontSize: 12)),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
            onPressed: _saving ? null : () => Navigator.of(context).pop(false),
            child: const Text('Cancel')),
        FilledButton(
          key: const Key('bb-receive-save'),
          onPressed: _saving ? null : _save,
          child: Text(_saving ? 'Receiving…' : 'Receive'),
        ),
      ],
    );
  }
}

/// Records the screening panel. Every assay non-reactive releases the unit;
/// any reactive one discards it outright.
class BloodScreeningDialog extends StatefulWidget {
  final BloodUnit unit;

  const BloodScreeningDialog({super.key, required this.unit});

  @override
  State<BloodScreeningDialog> createState() => _BloodScreeningDialogState();
}

class _BloodScreeningDialogState extends State<BloodScreeningDialog> {
  late final Map<BloodScreeningAssay, ScreeningResult> _results = {
    for (final a in BloodScreeningAssay.values)
      a: widget.unit.screening[a]?.result ?? ScreeningResult.pending,
  };
  bool _saving = false;
  String? _error;

  bool get _anyReactive =>
      _results.values.any((r) => r == ScreeningResult.reactive);

  bool get _allClear =>
      _results.values.every((r) => r == ScreeningResult.nonReactive);

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final status = await Get.find<DatabaseService>().recordBloodUnitScreening(
        widget.unit.id,
        {
          for (final e in _results.entries)
            if (e.value != ScreeningResult.pending)
              e.key: BloodScreening(result: e.value, testedAt: DateTime.now()),
        },
      );
      if (mounted) Navigator.of(context).pop(status);
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = _plain(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Screening — ${widget.unit.donationNumber}'),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final assay in BloodScreeningAssay.values) ...[
                Text(assay.displayName,
                    style: const TextStyle(
                        fontSize: 12, fontWeight: FontWeight.w600)),
                const SizedBox(height: 4),
                SegmentedButton<ScreeningResult>(
                  key: Key('bb-assay-${assay.name}'),
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(
                        value: ScreeningResult.pending, label: Text('Pending')),
                    ButtonSegment(
                        value: ScreeningResult.nonReactive,
                        label: Text('Non-reactive')),
                    ButtonSegment(
                        value: ScreeningResult.reactive,
                        label: Text('Reactive')),
                  ],
                  selected: {_results[assay]!},
                  onSelectionChanged: (v) =>
                      setState(() => _results[assay] = v.first),
                ),
                const SizedBox(height: 10),
              ],
              Container(
                key: const Key('bb-screening-verdict'),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: (_anyReactive
                          ? const Color(0xFFDC2626)
                          : _allClear
                              ? const Color(0xFF059669)
                              : const Color(0xFFF59E0B))
                      .withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  _anyReactive
                      ? 'A reactive assay discards this unit outright. It does '
                          'not return to stock.'
                      : _allClear
                          ? 'All five non-reactive: the unit is released to the shelf.'
                          : 'The unit stays in quarantine until every assay is recorded.',
                  style: const TextStyle(fontSize: 12),
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 10),
                Text(_error!,
                    style:
                        const TextStyle(color: Color(0xFFDC2626), fontSize: 12)),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
            onPressed: _saving ? null : () => Navigator.of(context).pop(),
            child: const Text('Cancel')),
        FilledButton(
          key: const Key('bb-screening-save'),
          onPressed: _saving ? null : _save,
          child: Text(_saving ? 'Saving…' : 'Record'),
        ),
      ],
    );
  }
}

/// Crossmatches a unit against a patient's specimen and, when compatible,
/// issues it. The server decides both; this shows what it decided.
class CrossmatchAndIssueDialog extends StatefulWidget {
  final BloodUnit unit;

  const CrossmatchAndIssueDialog({super.key, required this.unit});

  @override
  State<CrossmatchAndIssueDialog> createState() =>
      _CrossmatchAndIssueDialogState();
}

class _CrossmatchAndIssueDialogState extends State<CrossmatchAndIssueDialog> {
  final _specimen = TextEditingController();
  final _destination = TextEditingController();
  Patient? _patient;
  bool _compatible = true;
  bool _saving = false;
  String? _error;
  String? _preview;

  List<Patient> get _patients => Get.isRegistered<PatientController>()
      ? Get.find<PatientController>().patients
      : const [];

  @override
  void dispose() {
    _specimen.dispose();
    _destination.dispose();
    super.dispose();
  }

  /// What the group rule says before anything is written, so the technician
  /// is not told after crossmatching that it could never have gone out.
  Future<void> _previewFor(Patient patient) async {
    setState(() {
      _patient = patient;
      _preview = null;
    });
    final groups =
        await Get.find<DatabaseService>().getBloodGroupsStream().first;
    final confirmed = BloodCompatibility.confirm(
        groups.where((g) => g.patientId == patient.id));
    if (!mounted) return;
    setState(() {
      if (confirmed == null) {
        _preview = isUniversalFor(
                widget.unit.component, widget.unit.abo, widget.unit.rh)
            ? 'No confirmed group. This is a universal unit, so it may still go out.'
            : 'No confirmed group (two agreeing samples are needed). Only O '
                'negative red cells or AB plasma may be issued.';
      } else {
        final decision = BloodCompatibility.check(
          component: widget.unit.component,
          recipientAbo: confirmed.abo,
          recipientRh: confirmed.rh,
          donorAbo: widget.unit.abo,
          donorRh: widget.unit.rh,
        );
        _preview = decision.allowed
            ? 'Patient is ${confirmed.groupLabel}. '
                '${decision.requiresOverride ? decision.reason : "Compatible."}'
            : decision.reason;
      }
    });
  }

  Future<void> _save() async {
    if (_patient == null) {
      setState(() => _error = 'Choose the patient this unit is for.');
      return;
    }
    if (_specimen.text.trim().isEmpty) {
      setState(() => _error = 'Name the specimen this crossmatch used.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final db = Get.find<DatabaseService>();
    try {
      await db.recordCrossmatch(
        bloodUnitId: widget.unit.id,
        patientId: _patient!.id,
        specimenId: _specimen.text.trim(),
        specimenCollectedAt: DateTime.now(),
        compatible: _compatible,
      );
      if (!_compatible) {
        if (mounted) Navigator.of(context).pop('incompatible');
        return;
      }
      await db.issueBloodUnit(
        bloodUnitId: widget.unit.id,
        patientId: _patient!.id,
        destination:
            _destination.text.trim().isEmpty ? null : _destination.text.trim(),
      );
      if (mounted) Navigator.of(context).pop('issued');
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = _plain(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Crossmatch & issue — ${widget.unit.donationNumber}'),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '${widget.unit.component.displayName} · ${widget.unit.groupLabel} · '
                'use by ${DateFormat('dd MMM HH:mm').format(widget.unit.useBy)}',
                style: const TextStyle(fontSize: 12, color: Colors.grey),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                key: const Key('bb-patient'),
                initialValue: _patient?.id,
                isExpanded: true,
                decoration: const InputDecoration(
                    labelText: 'Patient *',
                    border: OutlineInputBorder(),
                    isDense: true),
                items: [
                  for (final p in _patients)
                    DropdownMenuItem(
                        value: p.id,
                        child: Text(p.name, overflow: TextOverflow.ellipsis)),
                ],
                onChanged: (v) {
                  final patient = _patients.firstWhere((p) => p.id == v);
                  _previewFor(patient);
                },
              ),
              if (_preview != null) ...[
                const SizedBox(height: 8),
                Container(
                  key: const Key('bb-group-preview'),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFF6366F1).withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(children: [
                    const Icon(LucideIcons.info,
                        size: 14, color: Color(0xFF4F46E5)),
                    const SizedBox(width: 8),
                    Expanded(
                        child:
                            Text(_preview!, style: const TextStyle(fontSize: 12))),
                    // A group can be recorded from here, because this is
                    // where its absence actually stops someone.
                    if (_preview!.contains('No confirmed group'))
                      TextButton(
                        key: const Key('bb-record-group'),
                        onPressed: () async {
                          await showDialog<bool>(
                            context: context,
                            builder: (_) => RecordBloodGroupDialog(
                              patientId: _patient!.id,
                              patientName: _patient!.name,
                            ),
                          );
                          if (mounted && _patient != null) {
                            await _previewFor(_patient!);
                          }
                        },
                        child: const Text('Record a group'),
                      ),
                  ]),
                ),
              ],
              const SizedBox(height: 10),
              TextField(
                key: const Key('bb-specimen'),
                controller: _specimen,
                decoration: const InputDecoration(
                  labelText: 'Crossmatch specimen *',
                  helperText: 'Valid 72 hours from the draw',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 10),
              SwitchListTile(
                key: const Key('bb-compatible'),
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text(_compatible ? 'Compatible' : 'Incompatible',
                    style: const TextStyle(fontSize: 13)),
                subtitle: Text(
                  _compatible
                      ? 'The unit is held for this patient and issued.'
                      : 'The unit goes back on the shelf: it is not this patient\'s.',
                  style: const TextStyle(fontSize: 11),
                ),
                value: _compatible,
                onChanged: (v) => setState(() => _compatible = v),
              ),
              if (_compatible) ...[
                const SizedBox(height: 6),
                TextField(
                  controller: _destination,
                  decoration: const InputDecoration(
                      labelText: 'Where it is going',
                      border: OutlineInputBorder(),
                      isDense: true),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Issuing starts the 30-minute clock: outside that window the '
                  'unit cannot go back on the shelf.',
                  style: TextStyle(fontSize: 11, color: Colors.grey),
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: 10),
                Text(_error!,
                    key: const Key('bb-issue-error'),
                    style:
                        const TextStyle(color: Color(0xFFDC2626), fontSize: 12)),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
            onPressed: _saving ? null : () => Navigator.of(context).pop(),
            child: const Text('Cancel')),
        FilledButton(
          key: const Key('bb-issue-save'),
          onPressed: _saving ? null : _save,
          child: Text(_saving
              ? 'Working…'
              : _compatible
                  ? 'Crossmatch & issue'
                  : 'Record incompatible'),
        ),
      ],
    );
  }
}

/// Releases universal blood without a crossmatch, and activates the massive
/// transfusion protocol. Deliberately short: this is opened by someone whose
/// patient is bleeding, so it asks for the four things the server needs and
/// nothing else.
class EmergencyReleaseDialog extends StatefulWidget {
  const EmergencyReleaseDialog({super.key});

  @override
  State<EmergencyReleaseDialog> createState() => _EmergencyReleaseDialogState();
}

class _EmergencyReleaseDialogState extends State<EmergencyReleaseDialog> {
  final _reason = TextEditingController();
  Patient? _patient;
  BloodComponent _component = BloodComponent.prbc;
  int _count = 2;
  bool _working = false;
  String? _error;
  String? _outcome;

  List<Patient> get _patients => Get.isRegistered<PatientController>()
      ? Get.find<PatientController>().patients
      : const [];

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  bool _validate() {
    if (_patient == null) {
      setState(() => _error = 'Choose the patient.');
      return false;
    }
    if (_reason.text.trim().isEmpty) {
      setState(() => _error = 'Say why blood is going out uncrossmatched.');
      return false;
    }
    return true;
  }

  Future<void> _release() async {
    if (!_validate()) return;
    setState(() {
      _working = true;
      _error = null;
    });
    try {
      final ids = await Get.find<DatabaseService>().emergencyRelease(
        patientId: _patient!.id,
        component: _component,
        count: _count,
        reason: _reason.text.trim(),
      );
      if (!mounted) return;
      setState(() {
        _working = false;
        // Fewer than asked is the normal case, not an error, and the number
        // is what the clinician actually needs to know.
        _outcome = ids.isEmpty
            ? 'No universal ${_component.displayName.toLowerCase()} was '
                'available. The blood bank has been told.'
            : '${ids.length} of $_count unit(s) released. '
                'The retrospective crossmatch has been raised.';
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _working = false;
          _error = _plain(e);
        });
      }
    }
  }

  Future<void> _activateMtp() async {
    if (!_validate()) return;
    setState(() {
      _working = true;
      _error = null;
    });
    try {
      final pack = await Get.find<DatabaseService>().activateMtp(
        patientId: _patient!.id,
        reason: _reason.text.trim(),
      );
      if (!mounted) return;
      setState(() {
        _working = false;
        _outcome = 'Pack released — ${[
          for (final e in pack.entries)
            '${e.key.displayName}: ${e.value.released} of ${e.value.wanted}',
        ].join(' · ')}';
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _working = false;
          _error = _plain(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Row(children: [
        Icon(LucideIcons.triangleAlert, color: Color(0xFFDC2626), size: 20),
        SizedBox(width: 8),
        Text('Emergency release'),
      ]),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Universal blood, without a crossmatch. O negative red cells '
                'or AB plasma only, and never RhD positive to a woman of '
                'childbearing potential. The crossmatch is done afterwards.',
                style: TextStyle(fontSize: 12, color: Colors.grey),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                key: const Key('er-patient'),
                initialValue: _patient?.id,
                isExpanded: true,
                decoration: const InputDecoration(
                    labelText: 'Patient *',
                    border: OutlineInputBorder(),
                    isDense: true),
                items: [
                  for (final p in _patients)
                    DropdownMenuItem(
                        value: p.id,
                        child: Text(p.name, overflow: TextOverflow.ellipsis)),
                ],
                onChanged: (v) => setState(
                    () => _patient = _patients.firstWhere((p) => p.id == v)),
              ),
              const SizedBox(height: 10),
              Row(children: [
                Expanded(
                  flex: 2,
                  child: DropdownButtonFormField<BloodComponent>(
                    key: const Key('er-component'),
                    initialValue: _component,
                    isExpanded: true,
                    decoration: const InputDecoration(
                        labelText: 'Component',
                        border: OutlineInputBorder(),
                        isDense: true),
                    items: [
                      for (final c in BloodComponent.values)
                        DropdownMenuItem(
                            value: c,
                            child: Text(c.displayName,
                                overflow: TextOverflow.ellipsis)),
                    ],
                    onChanged: (v) => setState(() => _component = v ?? _component),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: DropdownButtonFormField<int>(
                    key: const Key('er-count'),
                    initialValue: _count,
                    decoration: const InputDecoration(
                        labelText: 'Units',
                        border: OutlineInputBorder(),
                        isDense: true),
                    items: [
                      for (final n in const [1, 2, 4, 6])
                        DropdownMenuItem(value: n, child: Text('$n')),
                    ],
                    onChanged: (v) => setState(() => _count = v ?? _count),
                  ),
                ),
              ]),
              const SizedBox(height: 10),
              TextField(
                key: const Key('er-reason'),
                controller: _reason,
                decoration: const InputDecoration(
                    labelText: 'Why *',
                    hintText: 'e.g. class IV shock, no time to crossmatch',
                    border: OutlineInputBorder(),
                    isDense: true),
              ),
              if (_outcome != null) ...[
                const SizedBox(height: 12),
                Container(
                  key: const Key('er-outcome'),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFF0D9488).withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(_outcome!, style: const TextStyle(fontSize: 12)),
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: 10),
                Text(_error!,
                    key: const Key('er-error'),
                    style:
                        const TextStyle(color: Color(0xFFDC2626), fontSize: 12)),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
            onPressed: _working ? null : () => Navigator.of(context).pop(),
            child: const Text('Close')),
        OutlinedButton(
          key: const Key('er-mtp'),
          onPressed: _working ? null : _activateMtp,
          child: const Text('Activate MTP'),
        ),
        FilledButton(
          key: const Key('er-release'),
          style: FilledButton.styleFrom(backgroundColor: const Color(0xFFDC2626)),
          onPressed: _working ? null : _release,
          child: Text(_working ? 'Releasing…' : 'Release'),
        ),
      ],
    );
  }
}
