import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/models/clinical_action_models.dart';
import '../../../../data/models/surgical_dossier_models.dart';
import '../controllers/surgery_controller.dart';

class SurgicalDossierDialog extends StatefulWidget {
  final SurgeryActionOrder surgery;
  final int initialTabIndex;

  const SurgicalDossierDialog({
    super.key,
    required this.surgery,
    this.initialTabIndex = 0,
  });

  @override
  State<SurgicalDossierDialog> createState() => _SurgicalDossierDialogState();
}

class _SurgicalDossierDialogState extends State<SurgicalDossierDialog>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  final SurgeryController _surgeryCtrl = Get.find<SurgeryController>();

  // --- Local WHO Form State ---
  late SignInChecklist _signIn;
  late TimeOutChecklist _timeOut;
  late SignOutChecklist _signOut;

  // --- Local Anesthesia Form State ---
  late String _asaGrade;
  late bool _isEmergency;
  late String _mallampatiClass;
  final TextEditingController _npoSolidsCtrl = TextEditingController();
  final TextEditingController _npoLiquidsCtrl = TextEditingController();
  late String _primaryTechnique;
  late String _airwayDevice;
  final TextEditingController _anesthetistNameCtrl = TextEditingController();
  final TextEditingController _maintenanceAgentsCtrl = TextEditingController();
  final TextEditingController _crystalloidsCtrl = TextEditingController();
  final TextEditingController _colloidsCtrl = TextEditingController();
  final TextEditingController _bloodProductsCtrl = TextEditingController();
  final TextEditingController _eblCtrl = TextEditingController();
  final TextEditingController _urineOutputCtrl = TextEditingController();
  final TextEditingController _anesthesiaNotesCtrl = TextEditingController();

  // --- Local Nursing & Counts Form State ---
  final TextEditingController _scrubNurseCtrl = TextEditingController();
  final TextEditingController _circulatingNurseCtrl = TextEditingController();
  late String _patientPosition;
  late String _skinPrep;
  late String _woundClass;
  late List<SurgicalCountItem> _counts;
  final TextEditingController _countsNoteCtrl = TextEditingController();
  final TextEditingController _nurseNotesCtrl = TextEditingController();

  // --- Local PACU Form State ---
  final TextEditingController _pacuNurseCtrl = TextEditingController();
  late int _activityScore;
  late int _respirationScore;
  late int _circulationScore;
  late int _consciousnessScore;
  late int _o2SatScore;
  late int _painScore;
  late String _dischargeDestination;
  final TextEditingController _pacuNotesCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _tabController = TabController(
      length: 5,
      vsync: this,
      initialIndex: widget.initialTabIndex,
    );

    // Bind reactive streams for this surgery
    _surgeryCtrl.bindSurgicalDossier(widget.surgery.id);

    // Initialize state defaults
    _signIn = const SignInChecklist();
    _timeOut = const TimeOutChecklist();
    _signOut = const SignOutChecklist();

    _asaGrade = 'ASA I';
    _isEmergency = widget.surgery.priority.level == 1;
    _mallampatiClass = 'Class I';
    _primaryTechnique = 'General Anesthesia (ETT)';
    _airwayDevice = 'Endotracheal Tube';
    _crystalloidsCtrl.text = '0';
    _colloidsCtrl.text = '0';
    _bloodProductsCtrl.text = '0';
    _eblCtrl.text = '0';
    _urineOutputCtrl.text = '0';

    _patientPosition = 'Supine';
    _skinPrep = 'Chlorhexidine 2% in Alcohol';
    _woundClass = 'Class I (Clean)';
    _counts = List.from(PerioperativeNurseRecord.standardInitialCounts);

    _activityScore = 2;
    _respirationScore = 2;
    _circulationScore = 2;
    _consciousnessScore = 2;
    _o2SatScore = 2;
    _painScore = 0;
    _dischargeDestination = 'Surgical Ward';

    // Populate from existing records if available
    _populateFromExisting();
  }

  void _populateFromExisting() {
    final who = _surgeryCtrl.activeWhoChecklist.value;
    if (who != null) {
      _signIn = who.signIn;
      _timeOut = who.timeOut;
      _signOut = who.signOut;
    }

    final anes = _surgeryCtrl.activeAnesthesiaRecord.value;
    if (anes != null) {
      _asaGrade = anes.asaGrade;
      _isEmergency = anes.isEmergency;
      _mallampatiClass = anes.mallampatiClass;
      _npoSolidsCtrl.text = anes.npoHoursSolids?.toString() ?? '';
      _npoLiquidsCtrl.text = anes.npoHoursLiquids?.toString() ?? '';
      _primaryTechnique = anes.primaryTechnique;
      _airwayDevice = anes.airwayDevice;
      _anesthetistNameCtrl.text = anes.anesthetistName ?? '';
      _maintenanceAgentsCtrl.text = anes.maintenanceAgents ?? '';
      _crystalloidsCtrl.text = anes.crystalloidsMl.toString();
      _colloidsCtrl.text = anes.colloidsMl.toString();
      _bloodProductsCtrl.text = anes.bloodProductsMl.toString();
      _eblCtrl.text = anes.estimatedBloodLossMl.toString();
      _urineOutputCtrl.text = anes.urineOutputMl.toString();
      _anesthesiaNotesCtrl.text = anes.intraOpEvents ?? '';
    } else if (widget.surgery.anesthesiaRecord != null) {
      _anesthetistNameCtrl.text =
          widget.surgery.anesthesiaRecord?.providerName ?? '';
      _anesthesiaNotesCtrl.text =
          widget.surgery.anesthesiaRecord?.intraOpNotes ?? '';
    }

    final nurse = _surgeryCtrl.activeNurseRecord.value;
    if (nurse != null) {
      _scrubNurseCtrl.text = nurse.scrubNurseName ?? '';
      _circulatingNurseCtrl.text = nurse.circulatingNurseName ?? '';
      _patientPosition = nurse.patientPosition;
      _skinPrep = nurse.skinPrepSolution;
      _woundClass = nurse.woundClassification;
      if (nurse.countsData.isNotEmpty) {
        _counts = List.from(nurse.countsData);
      }
      _countsNoteCtrl.text = nurse.countsDiscrepancyNote ?? '';
      _nurseNotesCtrl.text = nurse.nurseNotes ?? '';
    }

    final pacu = _surgeryCtrl.activePacuRecord.value;
    if (pacu != null) {
      _pacuNurseCtrl.text = pacu.pacuNurseName ?? '';
      _activityScore = pacu.aldreteDetails.activity;
      _respirationScore = pacu.aldreteDetails.respiration;
      _circulationScore = pacu.aldreteDetails.circulation;
      _consciousnessScore = pacu.aldreteDetails.consciousness;
      _o2SatScore = pacu.aldreteDetails.o2Saturation;
      _painScore = pacu.painScore;
      _dischargeDestination = pacu.dischargeDestination;
      _pacuNotesCtrl.text = pacu.pacuClinicalNotes ?? '';
    }
  }

  @override
  void dispose() {
    _tabController.dispose();
    _npoSolidsCtrl.dispose();
    _npoLiquidsCtrl.dispose();
    _anesthetistNameCtrl.dispose();
    _maintenanceAgentsCtrl.dispose();
    _crystalloidsCtrl.dispose();
    _colloidsCtrl.dispose();
    _bloodProductsCtrl.dispose();
    _eblCtrl.dispose();
    _urineOutputCtrl.dispose();
    _anesthesiaNotesCtrl.dispose();
    _scrubNurseCtrl.dispose();
    _circulatingNurseCtrl.dispose();
    _countsNoteCtrl.dispose();
    _nurseNotesCtrl.dispose();
    _pacuNurseCtrl.dispose();
    _pacuNotesCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Dialog(
      backgroundColor: isDark ? const Color(0xFF0F172A) : Colors.white,
      surfaceTintColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      child: Container(
        width: MediaQuery.of(context).size.width * 0.92,
        height: MediaQuery.of(context).size.height * 0.90,
        constraints: const BoxConstraints(maxWidth: 1200, maxHeight: 900),
        child: Column(
          children: [
            // 1. Top Dossier Patient Header
            _buildDossierHeader(context, isDark),

            // 2. Tab Navigation Rail
            Container(
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF1E293B) : const Color(0xFFF8FAFC),
                border: Border(
                  bottom: BorderSide(
                    color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
                  ),
                ),
              ),
              child: TabBar(
                controller: _tabController,
                isScrollable: true,
                tabAlignment: TabAlignment.start,
                labelColor: theme.colorScheme.primary,
                unselectedLabelColor: isDark ? Colors.white60 : Colors.black54,
                indicatorColor: theme.colorScheme.primary,
                indicatorWeight: 3,
                tabs: const [
                  Tab(icon: Icon(LucideIcons.clipboardCheck, size: 16), text: '1. WHO Safety Checklist'),
                  Tab(icon: Icon(LucideIcons.syringe, size: 16), text: '2. Anesthesia Record'),
                  Tab(icon: Icon(LucideIcons.fileText, size: 16), text: '3. Op Report & Procedures'),
                  Tab(icon: Icon(LucideIcons.bandage, size: 16), text: '4. Nursing & Counts'),
                  Tab(icon: Icon(LucideIcons.bed, size: 16), text: '5. PACU Recovery'),
                ],
              ),
            ),

            // 3. Main Tab Content
            Expanded(
              child: TabBarView(
                controller: _tabController,
                children: [
                  _buildWhoChecklistTab(context, isDark),
                  _buildAnesthesiaTab(context, isDark),
                  _buildOpReportAndProceduresTab(context, isDark),
                  _buildNursingCountsTab(context, isDark),
                  _buildPacuRecoveryTab(context, isDark),
                ],
              ),
            ),

            // 4. Bottom Action Footer
            _buildDossierFooter(context, isDark),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // HEADER & FOOTER
  // ---------------------------------------------------------------------------

  Widget _buildDossierHeader(BuildContext context, bool isDark) {
    final theme = Theme.of(context);
    final s = widget.surgery;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(18)),
        border: Border(
          bottom: BorderSide(
            color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
          ),
        ),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: theme.colorScheme.primary.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(LucideIcons.folderHeart, color: theme.colorScheme.primary, size: 22),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      'Surgical Case Dossier',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: isDark ? Colors.white : const Color(0xFF0F172A),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.primary.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        'OT: ${s.operatingRoom ?? "Unassigned"}',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: theme.colorScheme.primary,
                        ),
                      ),
                    ),
                    if (s.isDamageControl) ...[
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(
                          color: Colors.amber.withValues(alpha: 0.18),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: Colors.amber),
                        ),
                        child: const Text(
                          'DCS PROTOCOL',
                          style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Colors.amber),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  'Patient ID: ${s.patientId} • Scheduled: ${DateFormat("MMM d, yyyy @ HH:mm").format(s.scheduledDateTime)} • Surgeon: ${s.surgeonName}',
                  style: TextStyle(fontSize: 12, color: isDark ? Colors.white60 : Colors.black54),
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          IconButton(
            icon: const Icon(LucideIcons.x, size: 20),
            onPressed: () => Navigator.of(context).pop(),
          ),
        ],
      ),
    );
  }

  Widget _buildDossierFooter(BuildContext context, bool isDark) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: const BorderRadius.vertical(bottom: Radius.circular(18)),
        border: Border(
          top: BorderSide(
            color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
          ),
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            'Changes are saved concurrently to the patient\'s active surgical file.',
            style: TextStyle(fontSize: 12, color: isDark ? Colors.white54 : Colors.black45),
          ),
          Row(
            children: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Close'),
              ),
              const SizedBox(width: 8),
              ElevatedButton.icon(
                onPressed: _saveActiveTab,
                icon: const Icon(LucideIcons.save, size: 16),
                label: const Text('Save Active Module'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  void _saveActiveTab() {
    switch (_tabController.index) {
      case 0:
        _saveWhoChecklist();
        break;
      case 1:
        _saveAnesthesiaRecord();
        break;
      case 2:
        Navigator.of(context).pop();
        break;
      case 3:
        _saveNurseRecord();
        break;
      case 4:
        _savePacuRecord();
        break;
    }
  }

  // ---------------------------------------------------------------------------
  // TAB 1: WHO SURGICAL SAFETY CHECKLIST
  // ---------------------------------------------------------------------------

  Widget _buildWhoChecklistTab(BuildContext context, bool isDark) {
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        _buildSectionHeader('Phase 1: Sign In (Before Induction of Anesthesia)', LucideIcons.logIn, Colors.blue),
        const SizedBox(height: 10),
        _buildCheckboxTile(
          'Patient confirmed identity, site, procedure, and consent',
          _signIn.patientConfirmed,
          (val) => setState(() => _signIn = _signIn.copyWith(patientConfirmed: val)),
          isDark,
        ),
        _buildCheckboxTile(
          'Site marked / Not applicable',
          _signIn.siteMarked,
          (val) => setState(() => _signIn = _signIn.copyWith(siteMarked: val)),
          isDark,
        ),
        _buildCheckboxTile(
          'Anesthesia machine & medication check complete',
          _signIn.anesthesiaCheckDone,
          (val) => setState(() => _signIn = _signIn.copyWith(anesthesiaCheckDone: val)),
          isDark,
        ),
        _buildCheckboxTile(
          'Pulse oximeter on patient and functioning',
          _signIn.pulseOxOn,
          (val) => setState(() => _signIn = _signIn.copyWith(pulseOxOn: val)),
          isDark,
        ),
        _buildCheckboxTile(
          'Known allergy? (Check patient wristband & allergy chart)',
          _signIn.knownAllergy,
          (val) => setState(() => _signIn = _signIn.copyWith(knownAllergy: val)),
          isDark,
        ),
        _buildCheckboxTile(
          'Difficult airway / aspiration risk? Equipment & assistance available',
          _signIn.difficultAirwayRisk,
          (val) => setState(() => _signIn = _signIn.copyWith(difficultAirwayRisk: val)),
          isDark,
        ),
        _buildCheckboxTile(
          'Risk of >500 mL blood loss (7 mL/kg in children)? Adequate IV access & fluids planned',
          _signIn.bloodLossRisk,
          (val) => setState(() => _signIn = _signIn.copyWith(bloodLossRisk: val)),
          isDark,
        ),

        const SizedBox(height: 24),
        _buildSectionHeader('Phase 2: Time Out (Before Skin Incision)', LucideIcons.clock, Colors.amber),
        const SizedBox(height: 10),
        _buildCheckboxTile(
          'Confirm all team members have introduced themselves by name and role',
          _timeOut.teamIntroduced,
          (val) => setState(() => _timeOut = _timeOut.copyWith(teamIntroduced: val)),
          isDark,
        ),
        _buildCheckboxTile(
          'Surgeon, Anesthetist & Nurse verbally confirm patient name, procedure, and incision site',
          _timeOut.patientProcedureConfirmed,
          (val) => setState(() => _timeOut = _timeOut.copyWith(patientProcedureConfirmed: val)),
          isDark,
        ),
        _buildCheckboxTile(
          'Surgeon reviews critical/unexpected steps, operative duration, anticipated blood loss',
          _timeOut.surgeonCriticalReviewed,
          (val) => setState(() => _timeOut = _timeOut.copyWith(surgeonCriticalReviewed: val)),
          isDark,
        ),
        _buildCheckboxTile(
          'Anesthetist reviews patient-specific concerns & resuscitation readiness',
          _timeOut.anesthesiaCriticalReviewed,
          (val) => setState(() => _timeOut = _timeOut.copyWith(anesthesiaCriticalReviewed: val)),
          isDark,
        ),
        _buildCheckboxTile(
          'Nursing team confirms sterility (including indicator results) and equipment readiness',
          _timeOut.nurseSterilityReviewed,
          (val) => setState(() => _timeOut = _timeOut.copyWith(nurseSterilityReviewed: val)),
          isDark,
        ),
        _buildCheckboxTile(
          'Antibiotic prophylaxis administered within the past 60 minutes',
          _timeOut.antibioticWithin60Min,
          (val) => setState(() => _timeOut = _timeOut.copyWith(antibioticWithin60Min: val)),
          isDark,
        ),
        _buildCheckboxTile(
          'Essential imaging displayed',
          _timeOut.imagingDisplayed,
          (val) => setState(() => _timeOut = _timeOut.copyWith(imagingDisplayed: val)),
          isDark,
        ),

        const SizedBox(height: 24),
        _buildSectionHeader('Phase 3: Sign Out (Before Patient Leaves Operating Room)', LucideIcons.logOut, Colors.green),
        const SizedBox(height: 10),
        _buildCheckboxTile(
          'Nurse verbally confirms name of the procedure recorded',
          _signOut.procedureConfirmed,
          (val) => setState(() => _signOut = _signOut.copyWith(procedureConfirmed: val)),
          isDark,
        ),
        _buildCheckboxTile(
          'Instrument, sponge, and needle counts are confirmed CORRECT',
          _signOut.countsCorrect,
          (val) => setState(() => _signOut = _signOut.copyWith(countsCorrect: val)),
          isDark,
        ),
        _buildCheckboxTile(
          'Specimen labeled (including patient name and anatomical site)',
          _signOut.specimenLabeled,
          (val) => setState(() => _signOut = _signOut.copyWith(specimenLabeled: val)),
          isDark,
        ),
        _buildCheckboxTile(
          'Equipment issues to be addressed identified',
          _signOut.equipmentIssues,
          (val) => setState(() => _signOut = _signOut.copyWith(equipmentIssues: val)),
          isDark,
        ),
        _buildCheckboxTile(
          'Surgeon, Anesthetist, and Nurse review key concerns for recovery and post-op care',
          _signOut.recoveryKeyConcernsReviewed,
          (val) => setState(() => _signOut = _signOut.copyWith(recoveryKeyConcernsReviewed: val)),
          isDark,
        ),
      ],
    );
  }

  void _saveWhoChecklist() {
    final existing = _surgeryCtrl.activeWhoChecklist.value;
    final checklist = WhoSurgicalChecklist(
      id: existing?.id ?? '',
      surgeryId: widget.surgery.id,
      patientId: widget.surgery.patientId,
      encounterId: widget.surgery.encounterId,
      signIn: _signIn,
      timeOut: _timeOut,
      signOut: _signOut,
      signInCompleted: _signIn.isComplete,
      timeOutCompleted: _timeOut.isComplete,
      signOutCompleted: _signOut.isComplete,
      createdAt: existing?.createdAt ?? DateTime.now(),
      updatedAt: DateTime.now(),
    );
    _surgeryCtrl.saveWhoChecklist(checklist);
  }

  // ---------------------------------------------------------------------------
  // TAB 2: ANESTHESIA RECORD
  // ---------------------------------------------------------------------------

  Widget _buildAnesthesiaTab(BuildContext context, bool isDark) {
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        _buildSectionHeader('Pre-Anesthetic Evaluation & ASA Physical Status', LucideIcons.userCheck, Colors.blue),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: _buildDropdownField(
                label: 'ASA Physical Status',
                value: _asaGrade,
                items: const ['ASA I', 'ASA II', 'ASA III', 'ASA IV', 'ASA V', 'ASA VI'],
                onChanged: (val) => setState(() => _asaGrade = val!),
                isDark: isDark,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: _buildCheckboxTile(
                'Emergency Case (Suffix E)',
                _isEmergency,
                (val) => setState(() => _isEmergency = val ?? false),
                isDark,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: _buildDropdownField(
                label: 'Mallampati Class',
                value: _mallampatiClass,
                items: const ['Class I', 'Class II', 'Class III', 'Class IV'],
                onChanged: (val) => setState(() => _mallampatiClass = val!),
                isDark: isDark,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: _buildTextField(
                controller: _npoSolidsCtrl,
                label: 'NPO Fasting (Solids - Hours)',
                hint: 'e.g. 8',
                isDark: isDark,
                keyboardType: TextInputType.number,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: _buildTextField(
                controller: _npoLiquidsCtrl,
                label: 'NPO Fasting (Clear Fluids - Hours)',
                hint: 'e.g. 2',
                isDark: isDark,
                keyboardType: TextInputType.number,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: _buildTextField(
                controller: _anesthetistNameCtrl,
                label: 'Responsible Anesthetist',
                hint: 'Dr. Name',
                isDark: isDark,
              ),
            ),
          ],
        ),

        const SizedBox(height: 24),
        _buildSectionHeader('Technique & Airway Management', LucideIcons.wind, Colors.purple),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: _buildDropdownField(
                label: 'Primary Anesthesia Technique',
                value: _primaryTechnique,
                items: const [
                  'General Anesthesia (ETT)',
                  'General Anesthesia (LMA)',
                  'General Anesthesia (Mask)',
                  'Spinal Anesthesia',
                  'Epidural Anesthesia',
                  'Combined Spinal-Epidural',
                  'Regional Nerve Block',
                  'MAC / Sedation',
                  'Local Infiltration',
                ],
                onChanged: (val) => setState(() => _primaryTechnique = val!),
                isDark: isDark,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: _buildDropdownField(
                label: 'Airway Device',
                value: _airwayDevice,
                items: const [
                  'Endotracheal Tube',
                  'Laryngeal Mask Airway (LMA)',
                  'Face Mask',
                  'Tracheostomy',
                  'None (Spontaneous)',
                ],
                onChanged: (val) => setState(() => _airwayDevice = val!),
                isDark: isDark,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        _buildTextField(
          controller: _maintenanceAgentsCtrl,
          label: 'Maintenance Agents & Gases',
          hint: 'e.g. Sevoflurane 2%, Fentanyl, Rocuronium, Propofol TIVA',
          isDark: isDark,
        ),

        const SizedBox(height: 24),
        _buildSectionHeader('Intra-Operative Fluid & Blood Balance (mL)', LucideIcons.droplets, Colors.teal),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: _buildTextField(
                controller: _crystalloidsCtrl,
                label: 'Crystalloids (mL)',
                isDark: isDark,
                keyboardType: TextInputType.number,
                onChanged: (_) => setState(() {}),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _buildTextField(
                controller: _colloidsCtrl,
                label: 'Colloids (mL)',
                isDark: isDark,
                keyboardType: TextInputType.number,
                onChanged: (_) => setState(() {}),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _buildTextField(
                controller: _bloodProductsCtrl,
                label: 'Blood Products (mL)',
                isDark: isDark,
                keyboardType: TextInputType.number,
                onChanged: (_) => setState(() {}),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _buildTextField(
                controller: _eblCtrl,
                label: 'Est. Blood Loss (mL)',
                isDark: isDark,
                keyboardType: TextInputType.number,
                onChanged: (_) => setState(() {}),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _buildTextField(
                controller: _urineOutputCtrl,
                label: 'Urine Output (mL)',
                isDark: isDark,
                keyboardType: TextInputType.number,
                onChanged: (_) => setState(() {}),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        // Live Net Fluid Calculation Card
        _buildFluidBalanceSummaryCard(isDark),

        const SizedBox(height: 20),
        _buildTextField(
          controller: _anesthesiaNotesCtrl,
          label: 'Anesthesia Events & Post-Anesthesia Plan',
          hint: 'Line placement, extubation status, hemodynamic stability notes...',
          maxLines: 3,
          isDark: isDark,
        ),
      ],
    );
  }

  Widget _buildFluidBalanceSummaryCard(bool isDark) {
    final cry = int.tryParse(_crystalloidsCtrl.text) ?? 0;
    final col = int.tryParse(_colloidsCtrl.text) ?? 0;
    final bld = int.tryParse(_bloodProductsCtrl.text) ?? 0;
    final ebl = int.tryParse(_eblCtrl.text) ?? 0;
    final uri = int.tryParse(_urineOutputCtrl.text) ?? 0;

    final totalIn = cry + col + bld;
    final totalOut = ebl + uri;
    final net = totalIn - totalOut;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceAround,
        children: [
          Text('Total Fluids In: $totalIn mL', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
          Text('Total Output: $totalOut mL', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.orange)),
          Text(
            'Net Fluid Balance: ${net >= 0 ? "+$net" : "$net"} mL',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.bold,
              color: net >= 0 ? const Color(0xFF10B981) : Colors.red,
            ),
          ),
        ],
      ),
    );
  }

  void _saveAnesthesiaRecord() {
    final existing = _surgeryCtrl.activeAnesthesiaRecord.value;
    final record = SurgicalAnesthesiaRecord(
      id: existing?.id ?? '',
      surgeryId: widget.surgery.id,
      patientId: widget.surgery.patientId,
      encounterId: widget.surgery.encounterId,
      asaGrade: _asaGrade,
      isEmergency: _isEmergency,
      mallampatiClass: _mallampatiClass,
      npoHoursSolids: int.tryParse(_npoSolidsCtrl.text),
      npoHoursLiquids: int.tryParse(_npoLiquidsCtrl.text),
      primaryTechnique: _primaryTechnique,
      airwayDevice: _airwayDevice,
      anesthetistName: _anesthetistNameCtrl.text.trim(),
      maintenanceAgents: _maintenanceAgentsCtrl.text.trim(),
      crystalloidsMl: int.tryParse(_crystalloidsCtrl.text) ?? 0,
      colloidsMl: int.tryParse(_colloidsCtrl.text) ?? 0,
      bloodProductsMl: int.tryParse(_bloodProductsCtrl.text) ?? 0,
      estimatedBloodLossMl: int.tryParse(_eblCtrl.text) ?? 0,
      urineOutputMl: int.tryParse(_urineOutputCtrl.text) ?? 0,
      intraOpEvents: _anesthesiaNotesCtrl.text.trim(),
      createdAt: existing?.createdAt ?? DateTime.now(),
      updatedAt: DateTime.now(),
    );
    _surgeryCtrl.saveAnesthesiaRecord(record);
  }

  // ---------------------------------------------------------------------------
  // TAB 3: SURGEON OP REPORT & PROCEDURES
  // ---------------------------------------------------------------------------

  Widget _buildOpReportAndProceduresTab(BuildContext context, bool isDark) {
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            _buildSectionHeader('Surgical Procedures Performed', LucideIcons.activity, Colors.indigo),
            ElevatedButton.icon(
              onPressed: () => _openAddProcedureModal(context),
              icon: const Icon(LucideIcons.plus, size: 15),
              label: const Text('Add Procedure'),
              style: ElevatedButton.styleFrom(visualDensity: VisualDensity.compact),
            ),
          ],
        ),
        const SizedBox(height: 12),
        // Live Procedures List
        Obx(() {
          final procs = _surgeryCtrl.selectedSurgeryProcedures;
          if (procs.isEmpty) {
            return Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF1E293B) : const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
                ),
              ),
              child: const Center(
                child: Text('No procedures documented yet. Click [+ Add Procedure] above.', style: TextStyle(color: Colors.grey, fontSize: 13)),
              ),
            );
          }
          return Column(
            children: procs.map((p) => _buildProcedureCard(p, isDark)).toList(),
          );
        }),

        const SizedBox(height: 24),
        _buildSectionHeader('Damage Control Surgery (DCS) Protocol', LucideIcons.shieldAlert, Colors.amber),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF1E293B) : const Color(0xFFFFFBEB),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Colors.amber.withValues(alpha: 0.5)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(LucideIcons.package, size: 16, color: Colors.amber),
                  const SizedBox(width: 8),
                  Text(
                    'Retained Cavity Packs: ${widget.surgery.effectiveDamageControl.packsRetained}',
                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
                  ),
                  const Spacer(),
                  if (widget.surgery.effectiveDamageControl.temporaryClosureMethod != null)
                    Text(
                      'Closure: ${widget.surgery.effectiveDamageControl.temporaryClosureMethod}',
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                    ),
                ],
              ),
              if (widget.surgery.effectiveDamageControl.packLocations != null &&
                  widget.surgery.effectiveDamageControl.packLocations!.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  'Pack Locations: ${widget.surgery.effectiveDamageControl.packLocations}',
                  style: TextStyle(
                    fontSize: 12,
                    color: isDark ? Colors.white70 : Colors.black87,
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildProcedureCard(SurgicalProcedure p, bool isDark) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
      ),
      child: Row(
        children: [
          Icon(
            p.isPrimary ? LucideIcons.star : LucideIcons.gitCommit,
            size: 16,
            color: p.isPrimary ? Colors.amber : Colors.blue,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  p.procedureName,
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold),
                ),
                Text(
                  'Region: ${p.anatomicalRegion.label} (${p.laterality.label}) • Surgeon: ${p.surgeonName ?? "Primary"}',
                  style: const TextStyle(fontSize: 11, color: Colors.grey),
                ),
              ],
            ),
          ),
          IconButton(
            icon: const Icon(LucideIcons.trash2, size: 16, color: Colors.redAccent),
            onPressed: () => _surgeryCtrl.deleteProcedure(p.id),
          ),
        ],
      ),
    );
  }

  void _openAddProcedureModal(BuildContext context) {
    final formKey = GlobalKey<FormState>();
    final nameCtrl = TextEditingController();
    final specialtyCtrl = TextEditingController(text: 'General Surgery');
    final descCtrl = TextEditingController();
    AnatomicalRegion selectedRegion = AnatomicalRegion.abdomen;
    Laterality selectedLaterality = Laterality.na;
    bool isPrimary = false;

    showDialog(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          return AlertDialog(
            title: const Row(
              children: [
                Icon(LucideIcons.activity, size: 18, color: Colors.blue),
                SizedBox(width: 8),
                Text('Add Surgical Procedure', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
              ],
            ),
            content: SizedBox(
              width: 480,
              child: Form(
                key: formKey,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TextFormField(
                        controller: nameCtrl,
                        decoration: const InputDecoration(labelText: 'Procedure Name *', hintText: 'e.g. Exploratory Laparotomy'),
                        validator: (v) => v?.trim().isEmpty == true ? 'Required' : null,
                      ),
                      const SizedBox(height: 10),
                      DropdownButtonFormField<AnatomicalRegion>(
                        initialValue: selectedRegion,
                        decoration: const InputDecoration(labelText: 'Anatomical Region'),
                        items: AnatomicalRegion.values.map((r) => DropdownMenuItem(value: r, child: Text(r.label))).toList(),
                        onChanged: (val) => setModalState(() => selectedRegion = val ?? AnatomicalRegion.abdomen),
                      ),
                      const SizedBox(height: 10),
                      DropdownButtonFormField<Laterality>(
                        initialValue: selectedLaterality,
                        decoration: const InputDecoration(labelText: 'Laterality'),
                        items: Laterality.values.map((l) => DropdownMenuItem(value: l, child: Text(l.label))).toList(),
                        onChanged: (val) => setModalState(() => selectedLaterality = val ?? Laterality.na),
                      ),
                      const SizedBox(height: 10),
                      TextFormField(
                        controller: specialtyCtrl,
                        decoration: const InputDecoration(labelText: 'Surgical Specialty'),
                      ),
                      const SizedBox(height: 10),
                      TextFormField(
                        controller: descCtrl,
                        maxLines: 2,
                        decoration: const InputDecoration(labelText: 'Procedure Description & Findings'),
                      ),
                      const SizedBox(height: 10),
                      CheckboxListTile(
                        value: isPrimary,
                        onChanged: (v) => setModalState(() => isPrimary = v ?? false),
                        title: const Text('Primary Procedure of this Operation', style: TextStyle(fontSize: 12)),
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                      ),
                    ],
                  ),
                ),
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(dialogCtx), child: const Text('Cancel')),
              ElevatedButton.icon(
                onPressed: () async {
                  if (formKey.currentState?.validate() == true) {
                    await _surgeryCtrl.addProcedure(
                      surgeryId: widget.surgery.id,
                      patientId: widget.surgery.patientId,
                      encounterId: widget.surgery.encounterId,
                      procedureName: nameCtrl.text.trim(),
                      anatomicalRegion: selectedRegion,
                      laterality: selectedLaterality,
                      specialty: specialtyCtrl.text.trim(),
                      procedureDescription: descCtrl.text.trim(),
                      isPrimary: isPrimary,
                      surgeonName: widget.surgery.surgeonName,
                    );
                    if (dialogCtx.mounted) Navigator.pop(dialogCtx);
                  }
                },
                icon: const Icon(LucideIcons.save, size: 16),
                label: const Text('Add Procedure'),
              ),
            ],
          );
        },
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // TAB 4: NURSING & SAFETY COUNTS
  // ---------------------------------------------------------------------------

  Widget _buildNursingCountsTab(BuildContext context, bool isDark) {
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        _buildSectionHeader('Surgical Staff & Patient Positioning', LucideIcons.users, Colors.teal),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: _buildTextField(
                controller: _scrubNurseCtrl,
                label: 'Scrub Nurse',
                hint: 'Nurse Name',
                isDark: isDark,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: _buildTextField(
                controller: _circulatingNurseCtrl,
                label: 'Circulating Nurse',
                hint: 'Nurse Name',
                isDark: isDark,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: _buildDropdownField(
                label: 'Patient Position',
                value: _patientPosition,
                items: const ['Supine', 'Prone', 'Lithotomy', 'Lateral (Left)', 'Lateral (Right)', 'Trendelenburg', 'Reverse Trendelenburg'],
                onChanged: (val) => setState(() => _patientPosition = val!),
                isDark: isDark,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: _buildDropdownField(
                label: 'Wound Classification',
                value: _woundClass,
                items: const ['Class I (Clean)', 'Class II (Clean-Contaminated)', 'Class III (Contaminated)', 'Class IV (Dirty/Infected)'],
                onChanged: (val) => setState(() => _woundClass = val!),
                isDark: isDark,
              ),
            ),
          ],
        ),

        const SizedBox(height: 24),
        _buildSectionHeader('Surgical Instrument, Sponge & Needle Safety Counts', LucideIcons.hash, Colors.green),
        const SizedBox(height: 12),
        // Count Items Table
        ...List.generate(_counts.length, (idx) {
          final item = _counts[idx];
          return Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF1E293B) : Colors.white,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
              ),
            ),
            child: Row(
              children: [
                Expanded(
                  flex: 3,
                  child: Text(item.itemName, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
                ),
                _buildCountCounter('Initial', item.initialCount, (newVal) {
                  setState(() => _counts[idx] = item.copyWith(initialCount: newVal));
                }),
                const SizedBox(width: 10),
                _buildCountCounter('Added', item.addedCount, (newVal) {
                  setState(() => _counts[idx] = item.copyWith(addedCount: newVal));
                }),
                const SizedBox(width: 10),
                _buildCountCounter('Final', item.finalCount, (newVal) {
                  setState(() => _counts[idx] = item.copyWith(finalCount: newVal));
                }),
                const SizedBox(width: 14),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: (item.finalCount == item.totalExpected && item.finalCount > 0)
                        ? Colors.green.withValues(alpha: 0.15)
                        : Colors.grey.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    item.finalCount == item.totalExpected && item.finalCount > 0 ? 'CORRECT' : 'PENDING',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      color: item.finalCount == item.totalExpected && item.finalCount > 0 ? Colors.green : Colors.grey,
                    ),
                  ),
                ),
              ],
            ),
          );
        }),

        const SizedBox(height: 16),
        _buildTextField(
          controller: _nurseNotesCtrl,
          label: 'Circulating / Scrub Nurse Clinical Notes',
          hint: 'Skin prep solution, drains, dressing applied, safety checks...',
          maxLines: 3,
          isDark: isDark,
        ),
      ],
    );
  }

  Widget _buildCountCounter(String label, int value, ValueChanged<int> onChanged) {
    return Column(
      children: [
        Text(label, style: const TextStyle(fontSize: 10, color: Colors.grey)),
        const SizedBox(height: 2),
        Row(
          children: [
            InkWell(
              onTap: () {
                if (value > 0) onChanged(value - 1);
              },
              child: const Icon(LucideIcons.minusCircle, size: 18, color: Colors.grey),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Text('$value', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
            ),
            InkWell(
              onTap: () => onChanged(value + 1),
              child: const Icon(LucideIcons.plusCircle, size: 18, color: Colors.blue),
            ),
          ],
        ),
      ],
    );
  }

  void _saveNurseRecord() {
    final existing = _surgeryCtrl.activeNurseRecord.value;
    final allCorrect = _counts.every((c) => c.finalCount == c.totalExpected || c.totalExpected == 0);
    final record = PerioperativeNurseRecord(
      id: existing?.id ?? '',
      surgeryId: widget.surgery.id,
      patientId: widget.surgery.patientId,
      encounterId: widget.surgery.encounterId,
      scrubNurseName: _scrubNurseCtrl.text.trim(),
      circulatingNurseName: _circulatingNurseCtrl.text.trim(),
      patientPosition: _patientPosition,
      skinPrepSolution: _skinPrep,
      woundClassification: _woundClass,
      countsCorrect: allCorrect,
      countsData: _counts,
      countsDiscrepancyNote: _countsNoteCtrl.text.trim(),
      nurseNotes: _nurseNotesCtrl.text.trim(),
      createdAt: existing?.createdAt ?? DateTime.now(),
      updatedAt: DateTime.now(),
    );
    _surgeryCtrl.saveNurseRecord(record);
  }

  // ---------------------------------------------------------------------------
  // TAB 5: PACU RECOVERY & ALDRETE SCORE
  // ---------------------------------------------------------------------------

  Widget _buildPacuRecoveryTab(BuildContext context, bool isDark) {
    final totalAldrete = _activityScore + _respirationScore + _circulationScore + _consciousnessScore + _o2SatScore;
    final isDischargeReady = totalAldrete >= 9;

    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Row(
          children: [
            _buildSectionHeader('Aldrete Post-Anesthesia Recovery Score (PARS)', LucideIcons.heartPulse, Colors.redAccent),
            const Spacer(),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              decoration: BoxDecoration(
                color: isDischargeReady ? Colors.green.withValues(alpha: 0.15) : Colors.amber.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: isDischargeReady ? Colors.green : Colors.amber),
              ),
              child: Text(
                'Aldrete Score: $totalAldrete / 10 • ${isDischargeReady ? "DISCHARGE READY (>= 9)" : "OBSERVE IN PACU"}',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                  color: isDischargeReady ? Colors.green : Colors.amber.shade800,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),

        _buildAldreteCriteriaRow('1. Motor Activity', _activityScore, const [
          '0 - Unable to move extremities voluntarily or on command',
          '1 - Moves 2 extremities voluntarily or on command',
          '2 - Moves 4 extremities voluntarily or on command',
        ], (val) => setState(() => _activityScore = val), isDark),

        _buildAldreteCriteriaRow('2. Respiration', _respirationScore, const [
          '0 - Apneic',
          '1 - Dyspnea or limited breathing / shallow',
          '2 - Able to breathe deeply and cough freely',
        ], (val) => setState(() => _respirationScore = val), isDark),

        _buildAldreteCriteriaRow('3. Circulation (Blood Pressure)', _circulationScore, const [
          '0 - BP ± 50% of pre-anesthetic level',
          '1 - BP ± 20% to 49% of pre-anesthetic level',
          '2 - BP ± 20% of pre-anesthetic level',
        ], (val) => setState(() => _circulationScore = val), isDark),

        _buildAldreteCriteriaRow('4. Consciousness', _consciousnessScore, const [
          '0 - Unresponsive',
          '1 - Arousable on calling',
          '2 - Fully awake',
        ], (val) => setState(() => _consciousnessScore = val), isDark),

        _buildAldreteCriteriaRow('5. Oxygen Saturation (SpO2)', _o2SatScore, const [
          '0 - SpO2 < 90% with supplemental oxygen',
          '1 - Requires supplemental O2 to maintain SpO2 > 90%',
          '2 - Maintains SpO2 > 92% on room air',
        ], (val) => setState(() => _o2SatScore = val), isDark),

        const SizedBox(height: 24),
        _buildSectionHeader('PACU Handover & Discharge Destination', LucideIcons.logOut, Colors.blue),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: _buildTextField(
                controller: _pacuNurseCtrl,
                label: 'PACU Recovery Nurse',
                hint: 'Nurse Name',
                isDark: isDark,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: _buildDropdownField(
                label: 'Post-Op Destination',
                value: _dischargeDestination,
                items: const ['Surgical Ward', 'Intensive Care Unit (ICU)', 'High Dependency Unit (HDU)', 'Discharge Home'],
                onChanged: (val) => setState(() => _dischargeDestination = val!),
                isDark: isDark,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        _buildTextField(
          controller: _pacuNotesCtrl,
          label: 'PACU Clinical Handover Notes & Post-Op Orders',
          hint: 'Analgesia administered, antiemetics, vital trends, surgical dressing status...',
          maxLines: 3,
          isDark: isDark,
        ),
      ],
    );
  }

  Widget _buildAldreteCriteriaRow(
    String title,
    int selectedValue,
    List<String> options,
    ValueChanged<int> onChanged,
    bool isDark,
  ) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
          const SizedBox(height: 6),
          Row(
            children: List.generate(options.length, (val) {
              final isSelected = selectedValue == val;
              return Expanded(
                child: InkWell(
                  onTap: () => onChanged(val),
                  borderRadius: BorderRadius.circular(8),
                  child: Container(
                    margin: const EdgeInsets.symmetric(horizontal: 4),
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                    decoration: BoxDecoration(
                      color: isSelected
                          ? (val == 2 ? Colors.green.withValues(alpha: 0.15) : Colors.blue.withValues(alpha: 0.15))
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: isSelected ? (val == 2 ? Colors.green : Colors.blue) : Colors.grey.withValues(alpha: 0.3),
                      ),
                    ),
                    child: Text(
                      options[val],
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                        color: isSelected
                            ? (val == 2 ? Colors.green : Colors.blue)
                            : (isDark ? Colors.white70 : Colors.black87),
                      ),
                    ),
                  ),
                ),
              );
            }),
          ),
        ],
      ),
    );
  }

  void _savePacuRecord() {
    final existing = _surgeryCtrl.activePacuRecord.value;
    final totalAldrete = _activityScore + _respirationScore + _circulationScore + _consciousnessScore + _o2SatScore;
    final record = PacuRecoveryRecord(
      id: existing?.id ?? '',
      surgeryId: widget.surgery.id,
      patientId: widget.surgery.patientId,
      encounterId: widget.surgery.encounterId,
      pacuNurseName: _pacuNurseCtrl.text.trim(),
      initialAldreteScore: existing?.initialAldreteScore ?? totalAldrete,
      dischargeAldreteScore: totalAldrete,
      aldreteDetails: AldreteScore(
        activity: _activityScore,
        respiration: _respirationScore,
        circulation: _circulationScore,
        consciousness: _consciousnessScore,
        o2Saturation: _o2SatScore,
      ),
      painScore: _painScore,
      dischargeDestination: _dischargeDestination,
      dischargeCriteriaMet: totalAldrete >= 9,
      pacuClinicalNotes: _pacuNotesCtrl.text.trim(),
      createdAt: existing?.createdAt ?? DateTime.now(),
      updatedAt: DateTime.now(),
    );
    _surgeryCtrl.savePacuRecord(record);
  }

  // ---------------------------------------------------------------------------
  // HELPER WIDGETS
  // ---------------------------------------------------------------------------

  Widget _buildSectionHeader(String title, IconData icon, Color color) {
    return Row(
      children: [
        Icon(icon, size: 16, color: color),
        const SizedBox(width: 8),
        Text(
          title,
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
        ),
      ],
    );
  }

  Widget _buildCheckboxTile(String title, bool value, ValueChanged<bool?> onChanged, bool isDark) {
    return CheckboxListTile(
      value: value,
      onChanged: onChanged,
      title: Text(title, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500)),
      controlAffinity: ListTileControlAffinity.leading,
      dense: true,
      contentPadding: EdgeInsets.zero,
    );
  }

  Widget _buildTextField({
    required TextEditingController controller,
    required String label,
    String? hint,
    int maxLines = 1,
    TextInputType keyboardType = TextInputType.text,
    ValueChanged<String>? onChanged,
    required bool isDark,
  }) {
    return TextField(
      controller: controller,
      maxLines: maxLines,
      keyboardType: keyboardType,
      onChanged: onChanged,
      style: const TextStyle(fontSize: 13),
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        filled: true,
        fillColor: isDark ? const Color(0xFF1E293B) : Colors.white,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      ),
    );
  }

  Widget _buildDropdownField({
    required String label,
    required String value,
    required List<String> items,
    required ValueChanged<String?> onChanged,
    required bool isDark,
  }) {
    return DropdownButtonFormField<String>(
      initialValue: items.contains(value) ? value : items.first,
      items: items.map((i) => DropdownMenuItem(value: i, child: Text(i, style: const TextStyle(fontSize: 13)))).toList(),
      onChanged: onChanged,
      dropdownColor: isDark ? const Color(0xFF1E293B) : Colors.white,
      decoration: InputDecoration(
        labelText: label,
        filled: true,
        fillColor: isDark ? const Color(0xFF1E293B) : Colors.white,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      ),
    );
  }
}
