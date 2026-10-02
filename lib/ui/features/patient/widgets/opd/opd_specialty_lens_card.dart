import 'package:flutter/material.dart';
import 'package:icrc_fieldhospital/data/models/clinical_module.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/data/models/stoma_pathway.dart';
import 'package:icrc_fieldhospital/data/models/stump_pathway.dart';
import 'package:icrc_fieldhospital/data/models/physio_catalog.dart';
import 'package:icrc_fieldhospital/data/models/physio_session.dart';
import 'package:icrc_fieldhospital/data/models/mhpss_catalog.dart';
import 'package:icrc_fieldhospital/data/models/mhpss_episode.dart';
import 'package:icrc_fieldhospital/data/models/mhpss_session.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:icrc_fieldhospital/ui/design_system/design_system.dart';

/// OPD Specialty Lens Card: Dynamically surfaces clinic-specific structured
/// assessment tools for Antenatal (ANC), Stoma Follow-up, Stump & Rehab,
/// and General Medicine presentations.
class OpdSpecialtyLensCard extends StatefulWidget {
  final ClinicalService encounter;
  final Patient patient;
  final List<ClinicalModule> activeModules;
  final bool canEdit;
  final VoidCallback? onOpenPartograph;

  const OpdSpecialtyLensCard({
    super.key,
    required this.encounter,
    required this.patient,
    required this.activeModules,
    this.canEdit = true,
    this.onOpenPartograph,
  });

  @override
  State<OpdSpecialtyLensCard> createState() => _OpdSpecialtyLensCardState();
}

class _OpdSpecialtyLensCardState extends State<OpdSpecialtyLensCard> {
  ClinicalModule? _selectedModule;

  // --- ANTENATAL (ANC) STATE ---
  int _fundalHeightCm = 32;
  int? _ancFhrBpm = 140;
  String _fetalLie = 'Cephalic';
  String _fetalMovements = 'Active / Normal';
  String _oedemaStatus = 'None';

  // --- STOMA FOLLOW-UP STATE ---
  StomaType _stomaType = StomaType.colostomy;
  StomaConfiguration _stomaConfig = StomaConfiguration.loop;
  String _stomaOutput = 'Semi-formed';
  String _peristomalSkin = 'Healthy';
  bool _loopogramClear = true;
  bool _distalLimbPatent = true;
  bool _nutritionAdequate = true;
  bool _surgeonReviewed = false;

  // --- MHPSS STATE ---
  //
  // No narrative field, on this surface or any other outside the seal. What
  // a clinic slot records is how someone is and whether they are safe.
  MhpssDistressLevel _mhpssDistress = MhpssDistressLevel.settled;
  MhpssRiskLevel _mhpssRisk = MhpssRiskLevel.notAssessed;
  final Set<String> _mhpssImpact = {};

  // --- PHYSIOTHERAPY STATE ---
  //
  // Local, like every other lens on this card: these are a structured prompt
  // for a seven-minute clinic slot, not the record. The course itself is
  // written on the physiotherapy tab.
  MobilityLevel _physioMobility = MobilityLevel.walksOneAid;
  String _physioGaitAid = 'elbowCrutches';
  int _physioPainOnMovement = 3;
  PhysioTolerance _physioTolerance = PhysioTolerance.good;
  bool _physioGoalsOnTrack = true;
  bool _physioHomeProgramme = false;
  bool _physioCarerTrained = false;

  // --- STUMP / REHAB STATE ---
  AmputationLevel _ampLevel = AmputationLevel.transtibial;
  String _ampSide = 'Right';
  StumpStatus _stumpStatus = StumpStatus.scarMaturation;
  String _limbContour = 'Conical (Mature)';
  bool _boneSpurPalpable = false;
  bool _neuromaTenderness = false;
  bool _skinBreakdown = false;

  // --- GENERAL SYSTEMIC STATE ---
  final Map<String, String> _systemicNotes = {
    'HEENT': 'Normal mucosa, non-icteric',
    'Chest': 'Clear breath sounds bilaterally',
    'Cardiovascular': 'S1 S2 normal, no murmur',
    'Abdomen': 'Soft, non-tender, no organomegaly',
    'Extremities': 'No edema, pulses palpable',
  };

  @override
  void initState() {
    super.initState();
    _initSelectedModule();
  }

  @override
  void didUpdateWidget(covariant OpdSpecialtyLensCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_selectedModule == null || !widget.activeModules.contains(_selectedModule)) {
      _initSelectedModule();
    }
  }

  void _initSelectedModule() {
    if (widget.activeModules.isNotEmpty) {
      _selectedModule = widget.activeModules.first;
    } else {
      _selectedModule = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final moduleName = _selectedModule?.definition.displayName ?? 'General Clinic';
    final moduleColor = _getModuleColor(_selectedModule);
    final moduleIcon = _getModuleIcon(_selectedModule);

    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1),
        ),
      ),
      color: isDark ? const Color(0xFF1E293B) : Colors.white,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header with Lens Switcher
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: moduleColor.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Icon(
                        moduleIcon,
                        color: moduleColor,
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '$moduleName Specialty Lens',
                          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                        ),
                        Text(
                          'Focused outpatient examination & pathway progress',
                          style: TextStyle(fontSize: 11, color: Colors.grey.shade500),
                        ),
                      ],
                    ),
                  ],
                ),

                // Switcher Chips
                Wrap(
                  spacing: 6,
                  children: widget.activeModules.map((mod) {
                    final isSel = mod == _selectedModule;
                    return ChoiceChip(
                      label: Text(mod.definition.displayName, style: const TextStyle(fontSize: 11)),
                      selected: isSel,
                      color: AppChip.fill(context, selected: _getModuleColor(mod).withValues(alpha: 0.2)),
                      onSelected: (val) {
                        if (val) setState(() => _selectedModule = mod);
                      },
                      visualDensity: VisualDensity.compact,
                    );
                  }).toList(),
                ),
              ],
            ),
            const SizedBox(height: 16),
            const Divider(height: 1),
            const SizedBox(height: 14),

            // Body corresponding to selected lens
            if (_selectedModule == ClinicalModule.maternity)
              _buildAntenatalLens(isDark)
            else if (_selectedModule == ClinicalModule.stomaClosure)
              _buildStomaLens(isDark)
            else if (_selectedModule == ClinicalModule.stumpRevision)
              _buildStumpLens(isDark)
            else if (_selectedModule == ClinicalModule.physiotherapy)
              _buildPhysioLens(isDark)
            else if (_selectedModule == ClinicalModule.mhpss)
              _buildMhpssLens(isDark)
            else
              _buildGeneralLens(isDark),
          ],
        ),
      ),
    );
  }

  // --- ANTENATAL (ANC) LENS ---
  Widget _buildAntenatalLens(bool isDark) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: TextFormField(
                initialValue: '$_fundalHeightCm',
                keyboardType: TextInputType.number,
                enabled: widget.canEdit,
                decoration: const InputDecoration(
                  labelText: 'Symphysis-Fundal Height (cm)',
                  isDense: true,
                  border: OutlineInputBorder(),
                ),
                onChanged: (v) => _fundalHeightCm = int.tryParse(v) ?? _fundalHeightCm,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: TextFormField(
                initialValue: '${_ancFhrBpm ?? 140}',
                keyboardType: TextInputType.number,
                enabled: widget.canEdit,
                decoration: const InputDecoration(
                  labelText: 'Fetal Heart Rate (bpm)',
                  isDense: true,
                  border: OutlineInputBorder(),
                ),
                onChanged: (v) => _ancFhrBpm = int.tryParse(v),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: DropdownButtonFormField<String>(
                initialValue: _fetalLie,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Fetal Lie / Presentation',
                  isDense: true,
                  border: OutlineInputBorder(),
                ),
                items: ['Cephalic', 'Breech', 'Transverse', 'Unstable'].map((e) => DropdownMenuItem(value: e, child: Text(e, style: const TextStyle(fontSize: 12)))).toList(),
                onChanged: widget.canEdit ? (val) => setState(() => _fetalLie = val ?? _fetalLie) : null,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: DropdownButtonFormField<String>(
                initialValue: _fetalMovements,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Fetal Movements',
                  isDense: true,
                  border: OutlineInputBorder(),
                ),
                items: ['Active / Normal', 'Reduced / Decreased', 'Absent / Concern'].map((e) => DropdownMenuItem(value: e, child: Text(e, style: const TextStyle(fontSize: 12)))).toList(),
                onChanged: widget.canEdit ? (val) => setState(() => _fetalMovements = val ?? _fetalMovements) : null,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: DropdownButtonFormField<String>(
                initialValue: _oedemaStatus,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Lower Limb Oedema',
                  isDense: true,
                  border: OutlineInputBorder(),
                ),
                items: ['None', 'Mild (+)', 'Moderate (++)', 'Severe (+++)'].map((e) => DropdownMenuItem(value: e, child: Text(e, style: const TextStyle(fontSize: 12)))).toList(),
                onChanged: widget.canEdit ? (val) => setState(() => _oedemaStatus = val ?? _oedemaStatus) : null,
              ),
            ),
            if (widget.onOpenPartograph != null) ...[
              const SizedBox(width: 10),
              ElevatedButton.icon(
                onPressed: widget.onOpenPartograph,
                icon: const Icon(LucideIcons.fileText, size: 14),
                label: const Text('Partograph'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFEC4899),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }

  // --- STOMA FOLLOW-UP LENS ---
  Widget _buildStomaLens(bool isDark) {
    final readyForTakedown = _loopogramClear && _distalLimbPatent && _nutritionAdequate;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: DropdownButtonFormField<StomaType>(
                initialValue: _stomaType,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Stoma Type', isDense: true, border: OutlineInputBorder()),
                items: StomaType.values.map((e) => DropdownMenuItem(value: e, child: Text(e.displayName, style: const TextStyle(fontSize: 12)))).toList(),
                onChanged: widget.canEdit ? (val) => setState(() => _stomaType = val ?? _stomaType) : null,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: DropdownButtonFormField<StomaConfiguration>(
                initialValue: _stomaConfig,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Configuration', isDense: true, border: OutlineInputBorder()),
                items: StomaConfiguration.values.map((e) => DropdownMenuItem(value: e, child: Text(e.displayName, style: const TextStyle(fontSize: 12)))).toList(),
                onChanged: widget.canEdit ? (val) => setState(() => _stomaConfig = val ?? _stomaConfig) : null,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: DropdownButtonFormField<String>(
                initialValue: _stomaOutput,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Output Consistency', isDense: true, border: OutlineInputBorder()),
                items: ['Formed', 'Semi-formed', 'Liquid', 'High-Output (>1500 mL)'].map((e) => DropdownMenuItem(value: e, child: Text(e, style: const TextStyle(fontSize: 12)))).toList(),
                onChanged: widget.canEdit ? (val) => setState(() => _stomaOutput = val ?? _stomaOutput) : null,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: DropdownButtonFormField<String>(
                initialValue: _peristomalSkin,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Peristomal Skin', isDense: true, border: OutlineInputBorder()),
                items: ['Healthy', 'Mild Erythema', 'Excoriation', 'Ulcerated'].map((e) => DropdownMenuItem(value: e, child: Text(e, style: const TextStyle(fontSize: 12)))).toList(),
                onChanged: widget.canEdit ? (val) => setState(() => _peristomalSkin = val ?? _peristomalSkin) : null,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),

        // Takedown Readiness Criteria
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: readyForTakedown
                ? const Color(0xFF10B981).withValues(alpha: 0.08)
                : const Color(0xFFF59E0B).withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: readyForTakedown
                  ? const Color(0xFF10B981).withValues(alpha: 0.3)
                  : const Color(0xFFF59E0B).withValues(alpha: 0.3),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      Icon(
                        readyForTakedown ? LucideIcons.circleCheck : LucideIcons.clock,
                        size: 16,
                        color: readyForTakedown ? const Color(0xFF10B981) : const Color(0xFFF59E0B),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        readyForTakedown ? 'Stoma Closure / Takedown Ready' : 'Takedown Pathway in Progress',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                          color: readyForTakedown ? const Color(0xFF10B981) : const Color(0xFFF59E0B),
                        ),
                      ),
                    ],
                  ),
                  Text(
                    'Pathway Status: ${readyForTakedown ? "Ready for Takedown" : "Awaiting contrast study"}',
                    style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 16,
                runSpacing: 4,
                children: [
                  _buildCheckbox(
                    'Loopogram Study Clear',
                    _loopogramClear,
                    (val) => setState(() => _loopogramClear = val),
                  ),
                  _buildCheckbox(
                    'Distal Colon Patent',
                    _distalLimbPatent,
                    (val) => setState(() => _distalLimbPatent = val),
                  ),
                  _buildCheckbox(
                    'Nutrition & Hb Optimized',
                    _nutritionAdequate,
                    (val) => setState(() => _nutritionAdequate = val),
                  ),
                  _buildCheckbox(
                    'Surgical Takedown Booked',
                    _surgeonReviewed,
                    (val) => setState(() => _surgeonReviewed = val),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  // --- STUMP / REHAB LENS ---
  Widget _buildStumpLens(bool isDark) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              flex: 2,
              child: DropdownButtonFormField<AmputationLevel>(
                initialValue: _ampLevel,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Amputation Level', isDense: true, border: OutlineInputBorder()),
                items: AmputationLevel.values.map((e) => DropdownMenuItem(value: e, child: Text(e.displayName, style: const TextStyle(fontSize: 12)))).toList(),
                onChanged: widget.canEdit ? (val) => setState(() => _ampLevel = val ?? _ampLevel) : null,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: DropdownButtonFormField<String>(
                initialValue: _ampSide,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Side', isDense: true, border: OutlineInputBorder()),
                items: ['Right', 'Left', 'Bilateral'].map((e) => DropdownMenuItem(value: e, child: Text(e, style: const TextStyle(fontSize: 12)))).toList(),
                onChanged: widget.canEdit ? (val) => setState(() => _ampSide = val ?? _ampSide) : null,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              flex: 2,
              child: DropdownButtonFormField<StumpStatus>(
                initialValue: _stumpStatus,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Rehab Phase', isDense: true, border: OutlineInputBorder()),
                items: StumpStatus.values.map((e) => DropdownMenuItem(value: e, child: Text(e.displayName, style: const TextStyle(fontSize: 12)))).toList(),
                onChanged: widget.canEdit ? (val) => setState(() => _stumpStatus = val ?? _stumpStatus) : null,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              flex: 2,
              child: DropdownButtonFormField<String>(
                initialValue: _limbContour,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Limb Contour', isDense: true, border: OutlineInputBorder()),
                items: ['Conical (Mature)', 'Cylindrical', 'Bulbous', 'Edematous'].map((e) => DropdownMenuItem(value: e, child: Text(e, style: const TextStyle(fontSize: 12)))).toList(),
                onChanged: widget.canEdit ? (val) => setState(() => _limbContour = val ?? _limbContour) : null,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),

        // Residual Limb Integrity Checklist
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: const Color(0xFF6366F1).withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: const Color(0xFF6366F1).withValues(alpha: 0.25)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                children: [
                  Icon(LucideIcons.activity, size: 16, color: Color(0xFF6366F1)),
                  SizedBox(width: 6),
                  Text('Residual Limb Integrity & Prosthetic Readiness', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Color(0xFF6366F1))),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 16,
                runSpacing: 4,
                children: [
                  _buildCheckbox('Neuroma Tenderness', _neuromaTenderness, (val) => setState(() => _neuromaTenderness = val)),
                  _buildCheckbox('Bone Spur Palpable', _boneSpurPalpable, (val) => setState(() => _boneSpurPalpable = val)),
                  _buildCheckbox('Skin Breakdown / Ulcer', _skinBreakdown, (val) => setState(() => _skinBreakdown = val)),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  // --- GENERAL SYSTEMIC LENS ---
  // --- PHYSIOTHERAPY LENS ---
  //
  // Sits beside the stump lens rather than replacing it: in clinic they are
  // often the same patient seen by two disciplines, and the questions differ.
  // The stump lens asks what the limb looks like; this asks what the person
  // can do with it.
  Widget _buildPhysioLens(bool isDark) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              flex: 2,
              child: DropdownButtonFormField<MobilityLevel>(
                initialValue: _physioMobility,
                isExpanded: true,
                decoration: const InputDecoration(
                    labelText: 'Mobility now',
                    isDense: true,
                    border: OutlineInputBorder()),
                items: PhysioCatalog.mobilityLadder
                    .map((m) => DropdownMenuItem(
                        value: m,
                        child: Text(m.displayName,
                            style: const TextStyle(fontSize: 12))))
                    .toList(),
                onChanged: widget.canEdit
                    ? (val) =>
                        setState(() => _physioMobility = val ?? _physioMobility)
                    : null,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: DropdownButtonFormField<String>(
                initialValue: _physioGaitAid,
                isExpanded: true,
                decoration: const InputDecoration(
                    labelText: 'Walking aid',
                    isDense: true,
                    border: OutlineInputBorder()),
                items: PhysioCatalog.gaitAids.entries
                    .map((e) => DropdownMenuItem(
                        value: e.key,
                        child: Text(e.value,
                            style: const TextStyle(fontSize: 12))))
                    .toList(),
                onChanged: widget.canEdit
                    ? (val) =>
                        setState(() => _physioGaitAid = val ?? _physioGaitAid)
                    : null,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              flex: 2,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Pain on movement: $_physioPainOnMovement/10',
                      style: const TextStyle(fontSize: 12)),
                  Slider(
                    value: _physioPainOnMovement.toDouble(),
                    min: 0,
                    max: 10,
                    divisions: 10,
                    label: '$_physioPainOnMovement',
                    onChanged: widget.canEdit
                        ? (v) => setState(
                            () => _physioPainOnMovement = v.round())
                        : null,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: DropdownButtonFormField<PhysioTolerance>(
                initialValue: _physioTolerance,
                isExpanded: true,
                decoration: const InputDecoration(
                    labelText: 'Tolerance',
                    isDense: true,
                    border: OutlineInputBorder()),
                items: PhysioTolerance.values
                    .map((t) => DropdownMenuItem(
                        value: t,
                        child: Text(t.displayName,
                            style: const TextStyle(fontSize: 12))))
                    .toList(),
                onChanged: widget.canEdit
                    ? (val) => setState(
                        () => _physioTolerance = val ?? _physioTolerance)
                    : null,
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 16,
          children: [
            _buildCheckbox('Goals on track', _physioGoalsOnTrack,
                (v) => setState(() => _physioGoalsOnTrack = v)),
            _buildCheckbox('Home programme given', _physioHomeProgramme,
                (v) => setState(() => _physioHomeProgramme = v)),
            // In a field hospital the carer does most of the rehabilitation,
            // so whether they were taught decides what happens after
            // discharge.
            _buildCheckbox('Carer trained', _physioCarerTrained,
                (v) => setState(() => _physioCarerTrained = v)),
          ],
        ),
      ],
    );
  }

  // --- MHPSS LENS ---
  //
  // The clinic version of the ER first-aid strip: how this person is, what it
  // is stopping them doing, and whether they are safe. Functional impact is a
  // list rather than a score for the reason the whole record is — "cannot
  // sleep and cannot care for her children" is the finding, and a number
  // erases which two.
  Widget _buildMhpssLens(bool isDark) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: DropdownButtonFormField<MhpssDistressLevel>(
                initialValue: _mhpssDistress,
                isExpanded: true,
                decoration: const InputDecoration(
                    labelText: 'Distress observed',
                    isDense: true,
                    border: OutlineInputBorder()),
                items: MhpssDistressLevel.values
                    .map((d) => DropdownMenuItem(
                        value: d,
                        child: Text(d.displayName,
                            style: const TextStyle(fontSize: 12))))
                    .toList(),
                onChanged: widget.canEdit
                    ? (val) =>
                        setState(() => _mhpssDistress = val ?? _mhpssDistress)
                    : null,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: DropdownButtonFormField<MhpssRiskLevel>(
                initialValue: _mhpssRisk,
                isExpanded: true,
                decoration: const InputDecoration(
                    labelText: 'Risk',
                    isDense: true,
                    border: OutlineInputBorder()),
                items: MhpssRiskLevel.values
                    .map((r) => DropdownMenuItem(
                        value: r,
                        child: Text(r.displayName,
                            style: const TextStyle(fontSize: 12))))
                    .toList(),
                onChanged: widget.canEdit
                    ? (val) => setState(() => _mhpssRisk = val ?? _mhpssRisk)
                    : null,
              ),
            ),
          ],
        ),
        if (_mhpssRisk == MhpssRiskLevel.notAssessed)
          const Padding(
            padding: EdgeInsets.only(top: 6),
            child: Text(
              'Not assessed is not the same as no risk.',
              style: TextStyle(fontSize: 11, color: Colors.grey),
            ),
          ),
        const SizedBox(height: 12),
        const Text('What is it stopping them doing?',
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final e in MhpssCatalog.functionalImpact.entries)
              FilterChip(
                label: Text(e.value, style: const TextStyle(fontSize: 12)),
                selected: _mhpssImpact.contains(e.key),
                onSelected: widget.canEdit
                    ? (on) => setState(() => on
                        ? _mhpssImpact.add(e.key)
                        : _mhpssImpact.remove(e.key))
                    : null,
              ),
          ],
        ),
      ],
    );
  }

  Widget _buildGeneralLens(bool isDark) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Systemic Physical Examination', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: _systemicNotes.entries.map((entry) {
            return Container(
              width: 280,
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(entry.key, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: AppTheme.action)),
                  const SizedBox(height: 2),
                  Text(entry.value, style: const TextStyle(fontSize: 12)),
                ],
              ),
            );
          }).toList(),
        ),
      ],
    );
  }

  Widget _buildCheckbox(String label, bool value, ValueChanged<bool> onChanged) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Checkbox(
          value: value,
          onChanged: widget.canEdit ? (val) => onChanged(val ?? false) : null,
          visualDensity: VisualDensity.compact,
        ),
        Text(label, style: const TextStyle(fontSize: 12)),
      ],
    );
  }

  Color _getModuleColor(ClinicalModule? module) {
    if (module == null) return const Color(0xFF2563EB);
    switch (module) {
      case ClinicalModule.maternity:
        return const Color(0xFFEC4899);
      case ClinicalModule.stomaClosure:
        return const Color(0xFF0D9488);
      case ClinicalModule.stumpRevision:
        return const Color(0xFF6366F1);
      case ClinicalModule.physiotherapy:
        return const Color(0xFF059669);
      case ClinicalModule.mhpss:
        return const Color(0xFF6366F1);
      default:
        return const Color(0xFF2563EB);
    }
  }

  IconData _getModuleIcon(ClinicalModule? module) {
    if (module == null) return LucideIcons.stethoscope;
    switch (module) {
      case ClinicalModule.maternity:
        return LucideIcons.baby;
      case ClinicalModule.stomaClosure:
        return LucideIcons.circleDot;
      case ClinicalModule.stumpRevision:
        return LucideIcons.footprints;
      case ClinicalModule.physiotherapy:
        return LucideIcons.activity;
      case ClinicalModule.mhpss:
        return LucideIcons.heartHandshake;
      default:
        return LucideIcons.stethoscope;
    }
  }
}
