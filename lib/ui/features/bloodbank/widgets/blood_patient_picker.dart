import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/models/clinical_service.dart';
import '../../../../data/models/patient.dart';
import '../../../../data/models/ward.dart';
import '../../patient/controllers/patient_controller.dart';

/// Chooses the patient a unit of blood goes to.
///
/// A dropdown of names was the wrong control for this. Two patients with the
/// same name were indistinguishable in it, and choosing the wrong one is a
/// transfusion to the wrong patient - the error a blood bank exists to
/// prevent. Positive identification is name, date of birth and hospital
/// number together, so every option shows all three, with sex, national ID
/// and where the patient is now; a name another patient shares is flagged;
/// and the choice is shown back as an identity card, to be checked before
/// anything is issued.
class BloodPatientPicker extends StatefulWidget {
  const BloodPatientPicker({
    super.key,
    required this.selected,
    required this.onSelected,
    required this.onCleared,
    this.patients,
    this.encounters,
    this.wards,
  });

  final Patient? selected;
  final ValueChanged<Patient> onSelected;
  final VoidCallback onCleared;

  /// The register, encounters and wards to identify from. Default to the
  /// shared ones in [PatientController].
  final List<Patient>? patients;
  final List<ClinicalService>? encounters;
  final List<Ward>? wards;

  /// How many matches are listed before the search must be narrowed.
  static const maxResults = 8;

  @override
  State<BloodPatientPicker> createState() => _BloodPatientPickerState();
}

class _BloodPatientPickerState extends State<BloodPatientPicker> {
  final _search = TextEditingController();
  String _query = '';

  PatientController? get _ctrl => Get.isRegistered<PatientController>()
      ? Get.find<PatientController>()
      : null;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  BloodPatientIdentities _identities() => BloodPatientIdentities(
        patients: widget.patients ?? _ctrl?.patients ?? const [],
        encounters: widget.encounters ?? _ctrl?.allEncounters ?? const [],
        wards: widget.wards ?? _ctrl?.wards ?? const [],
      );

  @override
  Widget build(BuildContext context) {
    final identities = _identities();
    final selected = widget.selected;
    if (selected != null) {
      return _IdentityCard(
        identity: identities.of(selected),
        onChange: () {
          _search.clear();
          setState(() => _query = '');
          widget.onCleared();
        },
      );
    }

    final matches = identities.search(_query);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          key: const Key('blood-patient-search'),
          controller: _search,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Patient *',
            hintText: 'Name, Visit ID, national ID or casualty tag',
            prefixIcon: Icon(LucideIcons.search, size: 16),
            border: OutlineInputBorder(),
            isDense: true,
          ),
          onChanged: (v) => setState(() => _query = v),
        ),
        if (_query.trim().isNotEmpty) ...[
          const SizedBox(height: 6),
          if (matches.isEmpty)
            const Padding(
              padding: EdgeInsets.all(8),
              child: Text('No patient matches.',
                  style: TextStyle(fontSize: 12, color: Colors.grey)),
            )
          else
            Container(
              decoration: BoxDecoration(
                border: Border.all(color: Theme.of(context).dividerColor),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Column(
                children: [
                  for (final identity
                      in matches.take(BloodPatientPicker.maxResults))
                    _Option(
                      identity: identity,
                      onTap: () => widget.onSelected(identity.patient),
                    ),
                  if (matches.length > BloodPatientPicker.maxResults)
                    Padding(
                      padding: const EdgeInsets.all(8),
                      child: Text(
                        '${matches.length - BloodPatientPicker.maxResults} more: '
                        'narrow the search',
                        style:
                            const TextStyle(fontSize: 12, color: Colors.grey),
                      ),
                    ),
                ],
              ),
            ),
        ],
      ],
    );
  }
}

/// Everything that tells one patient from another, worked out once for the
/// whole register.
@visibleForTesting
class BloodPatientIdentities {
  BloodPatientIdentities({
    required Iterable<Patient> patients,
    required Iterable<ClinicalService> encounters,
    required Iterable<Ward> wards,
  })  : _wards = wards.toList(),
        // A merged record lives on in the one it was merged into; blood must
        // go to that one.
        _patients = patients.where((p) => !p.isMerged).toList() {
    for (final e in encounters) {
      if (e.dischargeDateTime != null) continue;
      final current = _current[e.patientId];
      if (current == null || e.timestamp.isAfter(current.timestamp)) {
        _current[e.patientId] = e;
      }
    }
    for (final p in _patients) {
      final key = _nameKey(p);
      _sameName[key] = (_sameName[key] ?? 0) + 1;
    }
  }

  final List<Patient> _patients;
  final List<Ward> _wards;
  final Map<String, ClinicalService> _current = {};
  final Map<String, int> _sameName = {};

  static String _nameKey(Patient p) =>
      p.name.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

  BloodPatientIdentity of(Patient patient) {
    final current = _current[patient.id];
    return BloodPatientIdentity(
      patient,
      current: current,
      wardName: current == null
          ? null
          : _wards.firstWhereOrNull(current.isOnWard)?.name ??
              _blankToNull(current.wardNumber),
      othersWithName: (_sameName[_nameKey(patient)] ?? 1) - 1,
    );
  }

  /// Patients matching [query] by name, casualty label, national ID, or the
  /// Visit ID and casualty tag of their current encounter.
  List<BloodPatientIdentity> search(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return const [];
    final matches = <BloodPatientIdentity>[];
    for (final p in _patients) {
      final identity = of(p);
      final fields = [
        p.name,
        p.unidentifiedLabel,
        p.nationalId,
        identity.current?.visitId,
        identity.current?.casualtyTag,
      ];
      if (fields.any((f) => f != null && f.toLowerCase().contains(q))) {
        matches.add(identity);
      }
    }
    matches.sort((a, b) => a.patient.name
        .toLowerCase()
        .compareTo(b.patient.name.toLowerCase()));
    return matches;
  }
}

String? _blankToNull(String? s) =>
    (s == null || s.trim().isEmpty) ? null : s.trim();

/// One patient as the blood bank must see them.
@visibleForTesting
class BloodPatientIdentity {
  const BloodPatientIdentity(
    this.patient, {
    this.current,
    this.wardName,
    this.othersWithName = 0,
  });

  final Patient patient;

  /// The open encounter, when the reader may see it.
  final ClinicalService? current;
  final String? wardName;

  /// How many other patients in the register have this name.
  final int othersWithName;

  String get name => patient.displayIdentifier;

  /// Sex, age and date of birth.
  String get demographics => [
        patient.gender.displayName,
        patient.ageString,
        'born ${DateFormat('dd MMM yyyy').format(patient.dateOfBirth)}'
            '${patient.dobIsEstimated ? ' (estimated)' : ''}',
      ].join(' · ');

  /// The numbers that identify the patient, or null when there are none.
  String? get identifiers {
    final parts = [
      if (_blankToNull(current?.visitId) != null) 'Visit ${current!.visitId}',
      if (_blankToNull(patient.nationalId) != null)
        'National ID ${patient.nationalId}',
      if (_blankToNull(current?.casualtyTag) != null)
        'Tag ${current!.casualtyTag}',
    ];
    return parts.isEmpty ? null : parts.join(' · ');
  }

  /// Where the patient is now, or null with no open encounter in sight.
  String? get location {
    final c = current;
    if (c == null) return null;
    final bed = _blankToNull(c.bedNumber);
    if (wardName != null || bed != null) {
      return [?wardName, if (bed != null) 'bed $bed'].join(' · ');
    }
    return c.type.displayName;
  }
}

class _Option extends StatelessWidget {
  const _Option({required this.identity, required this.onTap});

  final BloodPatientIdentity identity;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final details = [identity.demographics, ?identity.identifiers, ?identity.location];
    return InkWell(
      key: ValueKey('blood-patient-option-${identity.patient.id}'),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(identity.name,
                      style: const TextStyle(fontWeight: FontWeight.w600)),
                  for (final line in details)
                    Text(line,
                        style:
                            const TextStyle(fontSize: 12, color: Colors.grey)),
                ],
              ),
            ),
            if (identity.othersWithName > 0) const _SameNameBadge(),
          ],
        ),
      ),
    );
  }
}

class _SameNameBadge extends StatelessWidget {
  const _SameNameBadge();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: Colors.orange.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(4),
      ),
      child: const Text('Same name',
          style: TextStyle(fontSize: 11, color: Colors.orange)),
    );
  }
}

class _IdentityCard extends StatelessWidget {
  const _IdentityCard({required this.identity, required this.onChange});

  final BloodPatientIdentity identity;
  final VoidCallback onChange;

  @override
  Widget build(BuildContext context) {
    final details = [identity.demographics, ?identity.identifiers, ?identity.location];
    return Container(
      key: const Key('blood-patient-selected'),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        border: Border.all(color: Theme.of(context).dividerColor),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [
            const Icon(LucideIcons.userCheck, size: 16),
            const SizedBox(width: 8),
            Expanded(
              child: Text(identity.name,
                  style: const TextStyle(fontWeight: FontWeight.w600)),
            ),
            TextButton(
              key: const Key('blood-patient-change'),
              onPressed: onChange,
              child: const Text('Change'),
            ),
          ]),
          for (final line in details)
            Text(line, style: const TextStyle(fontSize: 12)),
          if (identity.othersWithName > 0) ...[
            const SizedBox(height: 6),
            Text(
              key: const Key('blood-patient-same-name'),
              identity.othersWithName == 1
                  ? 'Another patient has this name. Check the date of birth '
                      'and Visit ID against the wristband.'
                  : '${identity.othersWithName} other patients have this name. '
                      'Check the date of birth and Visit ID against the '
                      'wristband.',
              style: const TextStyle(fontSize: 12, color: Colors.orange),
            ),
          ],
        ],
      ),
    );
  }
}
