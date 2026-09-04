import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../app/routes/app_routes.dart';
import '../../../../data/models/clinical_action_models.dart';
import '../../../../data/models/patient.dart';
import '../../../../data/models/surgical_dossier_models.dart';
import '../../patient/controllers/patient_controller.dart';
import '../controllers/surgery_controller.dart';
import '../widgets/surgical_dossier_dashboard_tab.dart';
import '../widgets/surgical_dossier_module_editors.dart';

class SurgicalDossierView extends StatefulWidget {
  final SurgeryActionOrder? surgery;
  final String? surgeryId;
  final int initialTabIndex;

  const SurgicalDossierView({
    super.key,
    this.surgery,
    this.surgeryId,
    this.initialTabIndex = 0,
  });

  @override
  State<SurgicalDossierView> createState() => _SurgicalDossierViewState();
}

class _SurgicalDossierViewState extends State<SurgicalDossierView>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  final SurgeryController _surgeryCtrl = Get.find<SurgeryController>();
  final PatientController _patientCtrl = Get.find<PatientController>();

  // Primary Theme Accent for Perioperative Medicine
  static const Color otAccent = Color(0xFF06B6D4); // Cyan / OT Teal
  static const Color anesthesiaAccent = Color(0xFF8B5CF6); // Purple
  static const Color surgeonAccent = Color(0xFF3B82F6); // Blue
  static const Color nursingAccent = Color(0xFF10B981); // Emerald
  static const Color pacuAccent = Color(0xFFF59E0B); // Amber / Warm Orange

  SurgeryActionOrder? get _activeSurgery {
    final targetId = widget.surgeryId ?? widget.surgery?.id;
    if (targetId == null) return widget.surgery;
    return _surgeryCtrl.surgeries.firstWhereOrNull((s) => s.id == targetId) ??
        widget.surgery;
  }

  SurgeryActionOrder get surgery =>
      _activeSurgery ??
      widget.surgery ??
      SurgeryActionOrder(
        id: widget.surgeryId ?? '',
        planId: '',
        patientId: '',
        encounterId: '',
        procedureName: '',
        requestedBy: '',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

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

  // --- Local Operative Notes & Procedures Form State ---
  final TextEditingController _surgeonNameCtrl = TextEditingController();
  final TextEditingController _assistantNameCtrl = TextEditingController();
  final TextEditingController _preOpDiagnosisCtrl = TextEditingController();
  final TextEditingController _postOpDiagnosisCtrl = TextEditingController();
  final TextEditingController _findingsCtrl = TextEditingController();
  final TextEditingController _procedureDescriptionCtrl = TextEditingController();
  final TextEditingController _surgicalNotesCtrl = TextEditingController();
  final TextEditingController _postOpPlanCtrl = TextEditingController();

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
      length: 6,
      vsync: this,
      initialIndex: widget.initialTabIndex.clamp(0, 5),
    );

    _tabController.addListener(() {
      if (_tabController.indexIsChanging) return;
      if (!mounted) return;
      setState(() {});
      try {
        final currentUri = GoRouterState.of(context).uri;
        final queryParams = Map<String, String>.from(currentUri.queryParameters);
        final newIndex = _tabController.index;
        if (newIndex > 0) {
          queryParams['tab'] = newIndex.toString();
        } else {
          queryParams.remove('tab');
        }
        final newUri = currentUri.replace(
          queryParameters: queryParams.isEmpty ? null : queryParams,
        );
        if (newUri.toString() != currentUri.toString()) {
          context.replace(newUri.toString());
        }
      } catch (_) {}
    });

    // Bind reactive streams for this surgery
    final targetId = widget.surgeryId ?? widget.surgery?.id ?? '';
    if (targetId.isNotEmpty) _surgeryCtrl.bindSurgicalDossier(targetId);

    // Initialize state defaults
    _signIn = const SignInChecklist();
    _timeOut = const TimeOutChecklist();
    _signOut = const SignOutChecklist();

    _asaGrade = 'ASA I';
    _isEmergency = (widget.surgery?.priority.level ?? 2) == 1;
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
    } else if (surgery.anesthesiaRecord != null) {
      _anesthetistNameCtrl.text =
          surgery.anesthesiaRecord?.providerName ?? '';
      _anesthesiaNotesCtrl.text =
          surgery.anesthesiaRecord?.intraOpNotes ?? '';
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

    final procs = _surgeryCtrl.selectedSurgeryProcedures.isNotEmpty
        ? _surgeryCtrl.selectedSurgeryProcedures
        : surgery.procedures;
    final primaryProc = procs.where((p) => p.isPrimary).firstOrNull ?? (procs.isNotEmpty ? procs.first : null);

    _surgeonNameCtrl.text = primaryProc?.surgeonName ?? surgery.surgeonName;
    _assistantNameCtrl.text = primaryProc?.assistantName ?? surgery.assistantSurgeon ?? '';
    _preOpDiagnosisCtrl.text = primaryProc?.preOpDiagnosis ?? surgery.preOpDiagnosis ?? '';
    _postOpDiagnosisCtrl.text = primaryProc?.postOpDiagnosis ?? surgery.postOpDiagnosis ?? '';
    _findingsCtrl.text = primaryProc?.findings ?? surgery.findings ?? '';
    _procedureDescriptionCtrl.text = primaryProc?.procedureDescription ?? surgery.procedureDescription ?? '';
    _surgicalNotesCtrl.text = primaryProc?.surgicalNotes ?? surgery.surgicalNotes ?? '';
    _postOpPlanCtrl.text = primaryProc?.postOpPlan ?? surgery.postOpPlan ?? '';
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
    _surgeonNameCtrl.dispose();
    _assistantNameCtrl.dispose();
    _preOpDiagnosisCtrl.dispose();
    _postOpDiagnosisCtrl.dispose();
    _findingsCtrl.dispose();
    _procedureDescriptionCtrl.dispose();
    _surgicalNotesCtrl.dispose();
    _postOpPlanCtrl.dispose();
    _scrubNurseCtrl.dispose();
    _circulatingNurseCtrl.dispose();
    _countsNoteCtrl.dispose();
    _nurseNotesCtrl.dispose();
    _pacuNurseCtrl.dispose();
    _pacuNotesCtrl.dispose();
    super.dispose();
  }

  void _navigateToPatientProfile(BuildContext context, Patient patient) {
    _patientCtrl.selectedPatient.value = patient;
    context.go('/patients/${patient.id}');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Obx(() {
      final s = surgery;
      final patient = _patientCtrl.patients.firstWhereOrNull(
        (p) => p.id == s.patientId,
      );

      return Scaffold(
        backgroundColor: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
        appBar: _buildTopAppBar(context, isDark, s, patient),
        body: Column(
          children: [
            // 1. PINNED HERO PATIENT & SURGERY HEADER BANNER
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
              child: _buildHeroHeader(context, isDark, s, patient),
            ),

            // 2. PRIMARY TAB BAR
            Container(
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF1E293B) : Colors.white,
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
                labelColor: otAccent,
                unselectedLabelColor: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
                indicatorColor: otAccent,
                indicatorWeight: 3,
                labelStyle: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                ),
                tabs: [
                  const Tab(
                    icon: Icon(LucideIcons.layoutDashboard, size: 17),
                    text: 'Case Dashboard',
                  ),
                  Tab(
                    icon: const Icon(LucideIcons.shieldCheck, size: 17),
                    text: 'WHO Safety Checklist (${_getWhoCompletedCount()}/3)',
                  ),
                  const Tab(
                    icon: Icon(LucideIcons.syringe, size: 17),
                    text: 'Anesthesia Record',
                  ),
                  Tab(
                    icon: const Icon(LucideIcons.fileText, size: 17),
                    text: s.isDamageControl
                        ? 'Surgeon Op Report & DCS'
                        : 'Surgeon Operative Report',
                  ),
                  const Tab(
                    icon: Icon(LucideIcons.clipboardCheck, size: 17),
                    text: 'Nursing & Counts',
                  ),
                  Tab(
                    icon: const Icon(LucideIcons.heartPulse, size: 17),
                    text: 'PACU Recovery (Aldrete: ${_calculateAldreteScore()}/10)',
                  ),
                ],
              ),
            ),

            // 3. TAB VIEWS WITH RESPONSIVE MAX-WIDTH CONTAINER
            Expanded(
              child: TabBarView(
                physics: const NeverScrollableScrollPhysics(),
                controller: _tabController,
                children: [
                  SurgicalDossierDashboardTab(
                    surgery: s,
                    patient: patient,
                    whoChecklist: _surgeryCtrl.activeWhoChecklist.value,
                    anesthesiaRecord: _surgeryCtrl.activeAnesthesiaRecord.value,
                    procedures: _surgeryCtrl.selectedSurgeryProcedures.isNotEmpty
                        ? _surgeryCtrl.selectedSurgeryProcedures
                        : s.procedures,
                    nurseRecord: _surgeryCtrl.activeNurseRecord.value,
                    pacuRecord: _surgeryCtrl.activePacuRecord.value,
                    onNavigateToTab: (idx) {
                      setState(() {
                        _tabController.animateTo(idx);
                      });
                    },
                    onRefresh: () {
                      setState(() {
                        _populateFromExisting();
                      });
                    },
                  ),
                  _wrapTabContent(_buildWhoChecklistTab(context, isDark, s)),
                  _wrapTabContent(_buildAnesthesiaTab(context, isDark, s)),
                  _wrapTabContent(_buildOpReportAndProceduresTab(context, isDark, s)),
                  _wrapTabContent(_buildNursingCountsTab(context, isDark, s)),
                  _wrapTabContent(_buildPacuRecoveryTab(context, isDark, s)),
                ],
              ),
            ),
          ],
        ),
        bottomNavigationBar: _buildDossierBottomBar(context, isDark, s),
      );
    });
  }

  Widget _wrapTabContent(Widget child) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1400),
          child: child,
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // 1. TOP APP BAR
  // ---------------------------------------------------------------------------

  PreferredSizeWidget _buildTopAppBar(
    BuildContext context,
    bool isDark,
    SurgeryActionOrder s,
    Patient? patient,
  ) {
    return AppBar(
      elevation: 0,
      backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
      foregroundColor: isDark ? Colors.white : const Color(0xFF0F172A),
      leading: IconButton(
        icon: const Icon(LucideIcons.arrowLeft, size: 20),
        tooltip: 'Back to OT Portal',
        onPressed: () {
          if (context.canPop()) {
            context.pop();
          } else {
            final currentUri = GoRouterState.of(context).uri;
            final queryParams = Map<String, String>.from(currentUri.queryParameters)..remove('tab');
            final otUri = Uri(
              path: Routes.OT_PORTAL,
              queryParameters: queryParams.isEmpty ? null : queryParams,
            );
            context.go(otUri.toString());
          }
        },
      ),
      title: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              color: otAccent.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(8),
            ),
            child: const Icon(LucideIcons.folderHeart, color: otAccent, size: 18),
          ),
          const SizedBox(width: 10),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Surgical Case Dossier',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
              ),
              if (s.procedureName.isNotEmpty)
                Text(
                  s.procedureName,
                  style: TextStyle(
                    fontSize: 12,
                    color: isDark ? Colors.grey[400] : Colors.grey[600],
                    fontWeight: FontWeight.normal,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
            ],
          ),
        ],
      ),
      actions: [
        if (patient != null)
          Container(
            margin: const EdgeInsets.only(right: 8),
            child: Tooltip(
              message: 'View Patient Profile & Medical History',
              child: TextButton.icon(
                onPressed: () => _navigateToPatientProfile(context, patient),
                icon: const Icon(LucideIcons.userCheck, size: 16),
                label: const Text('Patient Profile'),
                style: TextButton.styleFrom(
                  foregroundColor: otAccent,
                  backgroundColor: otAccent.withValues(alpha: 0.1),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(20),
                  ),
                ),
              ),
            ),
          ),
        if (_tabController.index > 0)
          Container(
            margin: const EdgeInsets.only(right: 16),
            child: ElevatedButton.icon(
              onPressed: _saveActiveTab,
              icon: const Icon(LucideIcons.save, size: 16),
              label: Text(
                _getSaveButtonLabel(),
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: _getSaveButtonColor(),
                foregroundColor: Colors.white,
                elevation: 0,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
          )
        else
          Container(
            margin: const EdgeInsets.only(right: 16),
            child: OutlinedButton.icon(
              onPressed: () => setState(() => _tabController.animateTo(1)),
              icon: const Icon(LucideIcons.edit3, size: 15),
              label: const Text('Document Modules'),
              style: OutlinedButton.styleFrom(
                foregroundColor: otAccent,
                side: const BorderSide(color: otAccent),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
          ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // 2. HERO PATIENT & CASE HEADER BANNER
  // ---------------------------------------------------------------------------

  Widget _buildHeroHeader(
    BuildContext context,
    bool isDark,
    SurgeryActionOrder s,
    Patient? patient,
  ) {
    final initials = patient?.name.trim().isNotEmpty == true
        ? patient!.name
            .trim()
            .split(' ')
            .map((e) => e[0])
            .take(2)
            .join()
            .toUpperCase()
        : 'PT';

    final priorityColor = s.priority.level == 1
        ? const Color(0xFFEF4444)
        : s.priority.level == 2
            ? const Color(0xFFF59E0B)
            : const Color(0xFF3B82F6);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.04),
            blurRadius: 10,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          return Row(
            children: [
              // Avatar
              GestureDetector(
                onTap: patient != null
                    ? () => _navigateToPatientProfile(context, patient)
                    : null,
                child: CircleAvatar(
                  radius: 22,
                  backgroundColor: otAccent,
                  child: Text(
                    initials,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 14),

              // Details
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Row 1: Name, Demographics, and Key Badges
                    Row(
                      children: [
                        Flexible(
                          child: GestureDetector(
                            onTap: patient != null
                                ? () => _navigateToPatientProfile(context, patient)
                                : null,
                            child: Text(
                              patient?.name ?? 'Case: ${s.id.substring(0, 8)}',
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        if (patient != null)
                          Text(
                            '${patient.gender.name.capitalizeFirst} • ${patient.ageString}',
                            style: TextStyle(
                              fontSize: 12,
                              color: isDark ? Colors.grey[400] : Colors.grey[600],
                            ),
                          ),
                        const SizedBox(width: 10),
                        // Priority Badge
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                          decoration: BoxDecoration(
                            color: priorityColor.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: priorityColor.withValues(alpha: 0.4)),
                          ),
                          child: Text(
                            'P${s.priority.level} ${s.priority.displayName}',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              color: priorityColor,
                            ),
                          ),
                        ),
                        if (s.isDamageControl) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF59E0B).withValues(alpha: 0.15),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: const Color(0xFFF59E0B)),
                            ),
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(LucideIcons.alertTriangle, size: 11, color: Color(0xFFF59E0B)),
                                SizedBox(width: 4),
                                Text(
                                  'DCS PROTOCOL',
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.bold,
                                    color: Color(0xFFF59E0B),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 4),

                    // Row 2: OR Location, Timing, Surgeon & Status
                    Wrap(
                      spacing: 12,
                      runSpacing: 4,
                      children: [
                        _buildInfoChip(
                          icon: LucideIcons.building2,
                          label: 'Room: ${s.operatingRoom ?? "Unassigned"}',
                          isDark: isDark,
                        ),
                        _buildInfoChip(
                          icon: LucideIcons.calendar,
                          label: DateFormat('MMM d, yyyy @ HH:mm').format(s.scheduledDateTime),
                          isDark: isDark,
                        ),
                        if (s.surgeonName.isNotEmpty)
                          _buildInfoChip(
                            icon: LucideIcons.user,
                            label: 'Surgeon: ${s.surgeonName}',
                            isDark: isDark,
                          ),
                        _buildStatusBadge(SurgeryStatus.fromString(s.status)),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildInfoChip({
    required IconData icon,
    required String label,
    required bool isDark,
  }) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 13, color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B)),
        const SizedBox(width: 4),
        Text(
          label,
          style: TextStyle(
            fontSize: 12,
            color: isDark ? const Color(0xFFCBD5E1) : const Color(0xFF475569),
          ),
        ),
      ],
    );
  }

  Widget _buildStatusBadge(SurgeryStatus status) {
    Color bg;
    Color fg;
    switch (status) {
      case SurgeryStatus.inProgress:
        bg = const Color(0xFF10B981).withValues(alpha: 0.15);
        fg = const Color(0xFF10B981);
        break;
      case SurgeryStatus.completed:
        bg = const Color(0xFF3B82F6).withValues(alpha: 0.15);
        fg = const Color(0xFF3B82F6);
        break;
      case SurgeryStatus.cancelled:
        bg = const Color(0xFFEF4444).withValues(alpha: 0.15);
        fg = const Color(0xFFEF4444);
        break;
      case SurgeryStatus.postponed:
        bg = const Color(0xFFF59E0B).withValues(alpha: 0.15);
        fg = const Color(0xFFF59E0B);
        break;
      case SurgeryStatus.scheduled:
      default:
        bg = const Color(0xFF64748B).withValues(alpha: 0.15);
        fg = const Color(0xFF64748B);
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        status.name.toUpperCase(),
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.bold,
          color: fg,
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // SECTION HEADER & CARD CONTAINER BUILDERS
  // ---------------------------------------------------------------------------

  Widget _buildCardContainer({
    required Widget child,
    required bool isDark,
    EdgeInsets padding = const EdgeInsets.all(20),
    Color? borderColor,
  }) {
    return Container(
      width: double.infinity,
      padding: padding,
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: borderColor ??
              (isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.03),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: child,
    );
  }

  Widget _buildSectionHeader({
    required String title,
    required IconData icon,
    required Color color,
    Widget? trailing,
  }) {
    return Row(
      children: [
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Icon(icon, size: 18, color: color),
        ),
        const SizedBox(width: 10),
        Text(
          title,
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.bold,
            color: color,
          ),
        ),
        if (trailing != null) ...[const Spacer(), trailing],
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // TAB 1: WHO SURGICAL SAFETY CHECKLIST
  // ---------------------------------------------------------------------------

  int _getWhoCompletedCount() {
    int count = 0;
    if (_signIn.isComplete) count++;
    if (_timeOut.isComplete) count++;
    if (_signOut.isComplete) count++;
    return count;
  }

  Widget _buildWhoChecklistTab(BuildContext context, bool isDark, SurgeryActionOrder s) {
    final completedCount = _getWhoCompletedCount();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Progress Banner
        _buildCardContainer(
          isDark: isDark,
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(LucideIcons.shieldCheck, color: otAccent, size: 20),
                        const SizedBox(width: 8),
                        Text(
                          'WHO Safe Surgery Checklist Compliance: $completedCount / 3 Completed',
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: LinearProgressIndicator(
                        value: completedCount / 3.0,
                        backgroundColor: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
                        valueColor: AlwaysStoppedAnimation<Color>(
                          completedCount == 3 ? const Color(0xFF10B981) : otAccent,
                        ),
                        minHeight: 8,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 16),
              ElevatedButton.icon(
                onPressed: _saveWhoChecklist,
                icon: const Icon(LucideIcons.save, size: 15),
                label: const Text('Save Checklist'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: otAccent,
                  foregroundColor: Colors.white,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // 3 Distinct Phases (Sign In, Time Out, Sign Out)
        LayoutBuilder(
          builder: (context, constraints) {
            final isWide = constraints.maxWidth > 900;
            if (isWide) {
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: _buildSignInCard(isDark)),
                  const SizedBox(width: 16),
                  Expanded(child: _buildTimeOutCard(isDark)),
                  const SizedBox(width: 16),
                  Expanded(child: _buildSignOutCard(isDark)),
                ],
              );
            }
            return Column(
              children: [
                _buildSignInCard(isDark),
                const SizedBox(height: 16),
                _buildTimeOutCard(isDark),
                const SizedBox(height: 16),
                _buildSignOutCard(isDark),
              ],
            );
          },
        ),
      ],
    );
  }

  Widget _buildSignInCard(bool isDark) {
    return _buildCardContainer(
      isDark: isDark,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildSectionHeader(
            title: '1. SIGN IN',
            icon: LucideIcons.logIn,
            color: const Color(0xFF06B6D4),
            trailing: _buildPhaseBadge(_signIn.isComplete),
          ),
          const SizedBox(height: 8),
          Text(
            'Before induction of anesthesia, with nurse and anesthetist',
            style: TextStyle(fontSize: 12, color: isDark ? Colors.grey[400] : Colors.grey[600]),
          ),
          const Divider(height: 24),
          _buildCheckboxTile('Patient Identity, Site, Procedure & Consent Confirmed', _signIn.patientConfirmed, (v) => setState(() => _signIn = _signIn.copyWith(patientConfirmed: v)), isDark),
          _buildCheckboxTile('Surgical Site Marked (or N/A)', _signIn.siteMarked, (v) => setState(() => _signIn = _signIn.copyWith(siteMarked: v)), isDark),
          _buildCheckboxTile('Anesthesia Machine & Medication Check Complete', _signIn.anesthesiaCheckDone, (v) => setState(() => _signIn = _signIn.copyWith(anesthesiaCheckDone: v)), isDark),
          _buildCheckboxTile('Pulse Oximeter On & Functioning', _signIn.pulseOxOn, (v) => setState(() => _signIn = _signIn.copyWith(pulseOxOn: v)), isDark),
          _buildCheckboxTile('Known Allergy Checked & Verified', _signIn.knownAllergy, (v) => setState(() => _signIn = _signIn.copyWith(knownAllergy: v)), isDark),
          _buildCheckboxTile('Difficult Airway / Aspiration Risk Assessed & Equipment Ready', _signIn.difficultAirwayRisk, (v) => setState(() => _signIn = _signIn.copyWith(difficultAirwayRisk: v)), isDark),
          _buildCheckboxTile('Risk of >500ml Blood Loss Assessed (>7ml/kg in children)', _signIn.bloodLossRisk, (v) => setState(() => _signIn = _signIn.copyWith(bloodLossRisk: v)), isDark),
        ],
      ),
    );
  }

  Widget _buildTimeOutCard(bool isDark) {
    return _buildCardContainer(
      isDark: isDark,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildSectionHeader(
            title: '2. TIME OUT',
            icon: LucideIcons.clock,
            color: const Color(0xFF6366F1),
            trailing: _buildPhaseBadge(_timeOut.isComplete),
          ),
          const SizedBox(height: 8),
          Text(
            'Before skin incision, with entire OR team introduced & paused',
            style: TextStyle(fontSize: 12, color: isDark ? Colors.grey[400] : Colors.grey[600]),
          ),
          const Divider(height: 24),
          _buildCheckboxTile('All Team Members Introduced by Name & Role', _timeOut.teamIntroduced, (v) => setState(() => _timeOut = _timeOut.copyWith(teamIntroduced: v)), isDark),
          _buildCheckboxTile('Surgeon, Anesthetist & Nurse Confirm Patient, Site & Procedure', _timeOut.patientProcedureConfirmed, (v) => setState(() => _timeOut = _timeOut.copyWith(patientProcedureConfirmed: v)), isDark),
          _buildCheckboxTile('Surgeon Reviews: Critical steps, operative duration, anticipated blood loss', _timeOut.surgeonCriticalReviewed, (v) => setState(() => _timeOut = _timeOut.copyWith(surgeonCriticalReviewed: v)), isDark),
          _buildCheckboxTile('Anesthesia Reviews: Patient-specific concerns & resuscitation preparedness', _timeOut.anesthesiaCriticalReviewed, (v) => setState(() => _timeOut = _timeOut.copyWith(anesthesiaCriticalReviewed: v)), isDark),
          _buildCheckboxTile('Nursing Reviews: Sterility indicators, equipment issues, implant readiness', _timeOut.nurseSterilityReviewed, (v) => setState(() => _timeOut = _timeOut.copyWith(nurseSterilityReviewed: v)), isDark),
          _buildCheckboxTile('Antibiotic Prophylaxis Administered within 60 min before incision', _timeOut.antibioticWithin60Min, (v) => setState(() => _timeOut = _timeOut.copyWith(antibioticWithin60Min: v)), isDark),
          _buildCheckboxTile('Essential Imaging Displayed & Correctly Oriented', _timeOut.imagingDisplayed, (v) => setState(() => _timeOut = _timeOut.copyWith(imagingDisplayed: v)), isDark),
        ],
      ),
    );
  }

  Widget _buildSignOutCard(bool isDark) {
    return _buildCardContainer(
      isDark: isDark,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildSectionHeader(
            title: '3. SIGN OUT',
            icon: LucideIcons.logOut,
            color: const Color(0xFF10B981),
            trailing: _buildPhaseBadge(_signOut.isComplete),
          ),
          const SizedBox(height: 8),
          Text(
            'Before patient leaves the operating room, final team debrief',
            style: TextStyle(fontSize: 12, color: isDark ? Colors.grey[400] : Colors.grey[600]),
          ),
          const Divider(height: 24),
          _buildCheckboxTile('Nurse Confirms Recorded Name of Surgical Procedure', _signOut.procedureConfirmed, (v) => setState(() => _signOut = _signOut.copyWith(procedureConfirmed: v)), isDark),
          _buildCheckboxTile('Instrument, Sponge & Needle Counts Reconciled & Correct', _signOut.countsCorrect, (v) => setState(() => _signOut = _signOut.copyWith(countsCorrect: v)), isDark),
          _buildCheckboxTile('Specimen Labeled (Patient Name & Anatomical Site)', _signOut.specimenLabeled, (v) => setState(() => _signOut = _signOut.copyWith(specimenLabeled: v)), isDark),
          _buildCheckboxTile('Equipment Problems to Be Addressed Identified', _signOut.equipmentIssues, (v) => setState(() => _signOut = _signOut.copyWith(equipmentIssues: v)), isDark),
          _buildCheckboxTile('Surgeon, Anesthetist & Nurse Review Post-Op Recovery & PACU Plan', _signOut.recoveryKeyConcernsReviewed, (v) => setState(() => _signOut = _signOut.copyWith(recoveryKeyConcernsReviewed: v)), isDark),
        ],
      ),
    );
  }

  Widget _buildPhaseBadge(bool complete) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: complete
            ? const Color(0xFF10B981).withValues(alpha: 0.15)
            : const Color(0xFFF59E0B).withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: complete ? const Color(0xFF10B981) : const Color(0xFFF59E0B),
        ),
      ),
      child: Text(
        complete ? 'COMPLETE' : 'INCOMPLETE',
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.bold,
          color: complete ? const Color(0xFF10B981) : const Color(0xFFF59E0B),
        ),
      ),
    );
  }

  Widget _buildCheckboxTile(
    String label,
    bool value,
    ValueChanged<bool> onChanged,
    bool isDark,
  ) {
    return InkWell(
      onTap: () => onChanged(!value),
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              height: 22,
              width: 22,
              child: Checkbox(
                value: value,
                onChanged: (val) => onChanged(val ?? false),
                activeColor: const Color(0xFF10B981),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: value ? FontWeight.w600 : FontWeight.normal,
                  color: value
                      ? (isDark ? Colors.white : const Color(0xFF0F172A))
                      : (isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B)),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // TAB 2: ANESTHESIA RECORD
  // ---------------------------------------------------------------------------

  Widget _buildAnesthesiaTab(BuildContext context, bool isDark, SurgeryActionOrder s) {
    final crystalloids = int.tryParse(_crystalloidsCtrl.text) ?? 0;
    final colloids = int.tryParse(_colloidsCtrl.text) ?? 0;
    final bloodProducts = int.tryParse(_bloodProductsCtrl.text) ?? 0;
    final totalIn = crystalloids + colloids + bloodProducts;

    final ebl = int.tryParse(_eblCtrl.text) ?? 0;
    final urine = int.tryParse(_urineOutputCtrl.text) ?? 0;
    final totalOut = ebl + urine;

    final netFluid = totalIn - totalOut;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Top Pre-op Assessment & ASA Matrix
        _buildCardContainer(
          isDark: isDark,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildSectionHeader(
                title: 'Anesthetic Assessment & Technique',
                icon: LucideIcons.syringe,
                color: anesthesiaAccent,
                trailing: ElevatedButton.icon(
                  onPressed: _saveAnesthesiaRecord,
                  icon: const Icon(LucideIcons.save, size: 15),
                  label: const Text('Save Anesthesia'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: anesthesiaAccent,
                    foregroundColor: Colors.white,
                  ),
                ),
              ),
              const Divider(height: 24),
              LayoutBuilder(
                builder: (context, constraints) {
                  final isWide = constraints.maxWidth > 800;
                  return Wrap(
                    spacing: 20,
                    runSpacing: 16,
                    children: [
                      // ASA Physical Status
                      SizedBox(
                        width: isWide ? (constraints.maxWidth - 40) / 2 : double.infinity,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'ASA Physical Status Grade',
                              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 8,
                              children: [
                                for (final grade in ['ASA I', 'ASA II', 'ASA III', 'ASA IV', 'ASA V', 'ASA VI'])
                                  ChoiceChip(
                                    label: Text(grade),
                                    selected: _asaGrade == grade,
                                    selectedColor: anesthesiaAccent.withValues(alpha: 0.2),
                                    onSelected: (sel) {
                                      if (sel) setState(() => _asaGrade = grade);
                                    },
                                  ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            CheckboxListTile(
                              title: const Text('Emergency Procedure (E Modifier)', style: TextStyle(fontSize: 13)),
                              value: _isEmergency,
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              onChanged: (val) => setState(() => _isEmergency = val ?? false),
                            ),
                          ],
                        ),
                      ),

                      // Mallampati & Fasting
                      SizedBox(
                        width: isWide ? (constraints.maxWidth - 40) / 2 : double.infinity,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Airway & Mallampati Classification',
                              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 8,
                              children: [
                                for (final m in ['Class I', 'Class II', 'Class III', 'Class IV'])
                                  ChoiceChip(
                                    label: Text(m),
                                    selected: _mallampatiClass == m,
                                    selectedColor: anesthesiaAccent.withValues(alpha: 0.2),
                                    onSelected: (sel) {
                                      if (sel) setState(() => _mallampatiClass = m);
                                    },
                                  ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            Row(
                              children: [
                                Expanded(
                                  child: TextFormField(
                                    controller: _npoSolidsCtrl,
                                    keyboardType: TextInputType.number,
                                    decoration: const InputDecoration(
                                      labelText: 'NPO Solids (Hours)',
                                      border: OutlineInputBorder(),
                                      isDense: true,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: TextFormField(
                                    controller: _npoLiquidsCtrl,
                                    keyboardType: TextInputType.number,
                                    decoration: const InputDecoration(
                                      labelText: 'NPO Clear Liquids (Hours)',
                                      border: OutlineInputBorder(),
                                      isDense: true,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  );
                },
              ),
              const Divider(height: 28),
              // Anesthesia Details
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _anesthetistNameCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Anesthesiologist / Anesthetist Name',
                        prefixIcon: Icon(LucideIcons.userCheck, size: 18),
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      value: _primaryTechnique,
                      decoration: const InputDecoration(
                        labelText: 'Primary Anesthetic Technique',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      items: [
                        'General Anesthesia (ETT)',
                        'General Anesthesia (LMA)',
                        'Spinal Anesthesia',
                        'Epidural Anesthesia',
                        'Regional Nerve Block',
                        'Monitored Anesthesia Care (MAC)',
                        'Local Infiltration',
                      ].map((t) => DropdownMenuItem(value: t, child: Text(t, style: const TextStyle(fontSize: 13)))).toList(),
                      onChanged: (val) {
                        if (val != null) setState(() => _primaryTechnique = val);
                      },
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // Fluid Balance & Hemodynamics Matrix Card
        _buildCardContainer(
          isDark: isDark,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildSectionHeader(
                title: 'Intraoperative Fluid & Hemodynamic Balance',
                icon: LucideIcons.droplets,
                color: const Color(0xFF3B82F6),
                trailing: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: (netFluid >= 0 ? const Color(0xFF10B981) : const Color(0xFFEF4444)).withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    'Net Balance: ${netFluid >= 0 ? "+$netFluid" : "$netFluid"} mL',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 13,
                      color: netFluid >= 0 ? const Color(0xFF10B981) : const Color(0xFFEF4444),
                    ),
                  ),
                ),
              ),
              const Divider(height: 24),
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _crystalloidsCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Crystalloids (mL)',
                        suffixText: 'mL',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextFormField(
                      controller: _colloidsCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Colloids (mL)',
                        suffixText: 'mL',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextFormField(
                      controller: _bloodProductsCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Blood Products / PRBC (mL)',
                        suffixText: 'mL',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextFormField(
                      controller: _eblCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Estimated Blood Loss (mL)',
                        suffixText: 'mL',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextFormField(
                      controller: _urineOutputCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Urine Output (mL)',
                        suffixText: 'mL',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _maintenanceAgentsCtrl,
                decoration: const InputDecoration(
                  labelText: 'Maintenance Agents, Gases & Infusions (e.g. Sevoflurane, Propofol, Norepinephrine)',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _anesthesiaNotesCtrl,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Intraoperative Anesthesia Narrative & Critical Events',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // TAB 3: SURGEON OP REPORT & DCS
  // ---------------------------------------------------------------------------

  Widget _buildOpReportAndProceduresTab(BuildContext context, bool isDark, SurgeryActionOrder s) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Damage Control Alert Banner if DCS
        if (s.isDamageControl)
          Container(
            width: double.infinity,
            margin: const EdgeInsets.only(bottom: 16),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: const Color(0xFFF59E0B).withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFFF59E0B)),
            ),
            child: Row(
              children: [
                const Icon(LucideIcons.alertTriangle, color: Color(0xFFF59E0B), size: 28),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'DAMAGE CONTROL SURGERY PROTOCOL ACTIVE',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                          color: Color(0xFFD97706),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Packs Retained: ${s.effectiveDamageControl.packsRetained} • Closure: ${s.effectiveDamageControl.temporaryClosureMethod ?? "Open/Vacuum"} • Locations: ${s.effectiveDamageControl.packLocations ?? "Not specified"}',
                        style: TextStyle(
                          fontSize: 13,
                          color: isDark ? Colors.white70 : Colors.black87,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

        // Operative Procedures Itemized Card
        _buildCardContainer(
          isDark: isDark,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  _buildSectionHeader(
                    title: 'Itemized Surgical Procedures (${_surgeryCtrl.selectedSurgeryProcedures.isNotEmpty ? _surgeryCtrl.selectedSurgeryProcedures.length : s.procedures.length})',
                    icon: LucideIcons.stethoscope,
                    color: surgeonAccent,
                  ),
                  OutlinedButton.icon(
                    onPressed: () => _showAddProcedureDialog(context, s),
                    icon: const Icon(LucideIcons.plus, size: 14),
                    label: const Text('Add Procedure', style: TextStyle(fontSize: 12)),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: surgeonAccent,
                      side: const BorderSide(color: surgeonAccent),
                    ),
                  ),
                ],
              ),
              const Divider(height: 24),
              Builder(
                builder: (context) {
                  final procs = _surgeryCtrl.selectedSurgeryProcedures.isNotEmpty
                      ? _surgeryCtrl.selectedSurgeryProcedures
                      : s.procedures;
                  if (procs.isEmpty) {
                    return Text(
                      'Primary Procedure: ${s.procedureName}',
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                    );
                  }
                  return ListView.separated(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: procs.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 10),
                    itemBuilder: (context, idx) {
                      final proc = procs[idx];
                      return Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
                          ),
                        ),
                        child: Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(8),
                              decoration: BoxDecoration(
                                color: surgeonAccent.withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                '#${idx + 1}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  color: surgeonAccent,
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Text(
                                        proc.procedureName,
                                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                                      ),
                                      if (proc.isPrimary) ...[
                                        const SizedBox(width: 8),
                                        Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                          decoration: BoxDecoration(
                                            color: surgeonAccent.withValues(alpha: 0.15),
                                            borderRadius: BorderRadius.circular(4),
                                          ),
                                          child: const Text(
                                            'PRIMARY',
                                            style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: surgeonAccent),
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    '${proc.anatomicalRegion.label} • ${proc.laterality.label} • ${proc.specialty ?? "General"} • Surgeon: ${proc.surgeonName ?? s.surgeonName}',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: isDark ? Colors.grey[400] : Colors.grey[600],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  );
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // Operative Findings & Narrative Form (Single Source of Truth in surgery_procedures)
        _buildCardContainer(
          isDark: isDark,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildSectionHeader(
                title: 'Surgeon Operative Narrative & Findings (Stored in Procedure)',
                icon: LucideIcons.fileSignature,
                color: surgeonAccent,
              ),
              const Divider(height: 24),
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _surgeonNameCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Primary Surgeon Name',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: TextFormField(
                      controller: _assistantNameCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Assistant Surgeon Name',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _preOpDiagnosisCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Pre-Operative Diagnosis',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: TextFormField(
                      controller: _postOpDiagnosisCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Post-Operative Diagnosis',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _procedureDescriptionCtrl,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Operative Technique & Procedure Description',
                  hintText: 'Describe surgical incisions, exposure, techniques, and procedures performed...',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _findingsCtrl,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Intraoperative Anatomical & Pathological Findings',
                  hintText: 'Record pathological findings, organs inspected, and intraoperative observations...',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _surgicalNotesCtrl,
                      maxLines: 2,
                      decoration: const InputDecoration(
                        labelText: 'Surgical Notes & Complications',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: TextFormField(
                      controller: _postOpPlanCtrl,
                      maxLines: 2,
                      decoration: const InputDecoration(
                        labelText: 'Post-Operative Orders / PACU Plan',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  void _showAddProcedureDialog(BuildContext context, SurgeryActionOrder s) {
    final formKey = GlobalKey<FormState>();
    final nameCtrl = TextEditingController();
    final specialtyCtrl = TextEditingController();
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
                      surgeryId: s.id,
                      patientId: s.patientId,
                      encounterId: s.encounterId,
                      procedureName: nameCtrl.text.trim(),
                      anatomicalRegion: selectedRegion,
                      laterality: selectedLaterality,
                      specialty: specialtyCtrl.text.trim().isNotEmpty ? specialtyCtrl.text.trim() : null,
                      procedureDescription: descCtrl.text.trim().isNotEmpty ? descCtrl.text.trim() : null,
                      isPrimary: isPrimary,
                      surgeonName: s.surgeonName,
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
  // TAB 4: NURSING & COUNTS
  // ---------------------------------------------------------------------------

  Widget _buildNursingCountsTab(BuildContext context, bool isDark, SurgeryActionOrder s) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Staffing & Position Card
        _buildCardContainer(
          isDark: isDark,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildSectionHeader(
                title: 'Perioperative Nursing Staff & Patient Setup',
                icon: LucideIcons.clipboardCheck,
                color: nursingAccent,
                trailing: ElevatedButton.icon(
                  onPressed: _saveNurseRecord,
                  icon: const Icon(LucideIcons.save, size: 15),
                  label: const Text('Save Nursing'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: nursingAccent,
                    foregroundColor: Colors.white,
                  ),
                ),
              ),
              const Divider(height: 24),
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _scrubNurseCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Scrub Nurse Name',
                        prefixIcon: Icon(LucideIcons.user, size: 18),
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: TextFormField(
                      controller: _circulatingNurseCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Circulating Nurse Name',
                        prefixIcon: Icon(LucideIcons.userCheck, size: 18),
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      value: _patientPosition,
                      decoration: const InputDecoration(
                        labelText: 'Patient Position',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      items: [
                        'Supine',
                        'Prone',
                        'Lateral (Left)',
                        'Lateral (Right)',
                        'Lithotomy',
                        'Trendelenburg',
                        'Reverse Trendelenburg',
                        'Fowler / Semi-Fowler',
                        'Jackknife',
                      ].map((p) => DropdownMenuItem(value: p, child: Text(p, style: const TextStyle(fontSize: 13)))).toList(),
                      onChanged: (val) {
                        if (val != null) setState(() => _patientPosition = val);
                      },
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      value: _woundClass,
                      decoration: const InputDecoration(
                        labelText: 'Wound Classification',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      items: [
                        'Class I (Clean)',
                        'Class II (Clean-Contaminated)',
                        'Class III (Contaminated)',
                        'Class IV (Dirty-Infected)',
                      ].map((w) => DropdownMenuItem(value: w, child: Text(w, style: const TextStyle(fontSize: 13)))).toList(),
                      onChanged: (val) {
                        if (val != null) setState(() => _woundClass = val);
                      },
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // Surgical Counts Table Card
        _buildCardContainer(
          isDark: isDark,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  _buildSectionHeader(
                    title: 'Surgical Counts Reconciliation',
                    icon: LucideIcons.table,
                    color: nursingAccent,
                  ),
                  OutlinedButton.icon(
                    onPressed: () {
                      AddCountItemModalDialog.show(
                        context,
                        onAdd: (item) {
                          setState(() {
                            _counts.add(item);
                          });
                        },
                      );
                    },
                    icon: const Icon(LucideIcons.plus, size: 14),
                    label: const Text('Add Count Item', style: TextStyle(fontSize: 12)),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: nursingAccent,
                      side: const BorderSide(color: nursingAccent),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: DataTable(
                  columns: const [
                    DataColumn(label: Text('Item Category', style: TextStyle(fontWeight: FontWeight.bold))),
                    DataColumn(label: Text('Initial Count', style: TextStyle(fontWeight: FontWeight.bold))),
                    DataColumn(label: Text('Added', style: TextStyle(fontWeight: FontWeight.bold))),
                    DataColumn(label: Text('Final Count', style: TextStyle(fontWeight: FontWeight.bold))),
                    DataColumn(label: Text('Verified Status', style: TextStyle(fontWeight: FontWeight.bold))),
                  ],
                  rows: [
                    for (int i = 0; i < _counts.length; i++)
                      DataRow(
                        cells: [
                          DataCell(Text(_counts[i].itemName, style: const TextStyle(fontWeight: FontWeight.w600))),
                          DataCell(Text('${_counts[i].initialCount}')),
                          DataCell(Text('${_counts[i].addedCount}')),
                          DataCell(Text('${_counts[i].finalCount}')),
                          DataCell(
                            Row(
                              children: [
                                Icon(
                                  _counts[i].isCorrect ? LucideIcons.checkCircle : LucideIcons.alertCircle,
                                  size: 16,
                                  color: _counts[i].isCorrect ? const Color(0xFF10B981) : const Color(0xFFEF4444),
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  _counts[i].isCorrect ? 'Reconciled' : 'Discrepancy',
                                  style: TextStyle(
                                    color: _counts[i].isCorrect ? const Color(0xFF10B981) : const Color(0xFFEF4444),
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _countsNoteCtrl,
                decoration: const InputDecoration(
                  labelText: 'Discrepancy or Count Clarification Note',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // TAB 5: PACU RECOVERY & ALDRETE SCORE
  // ---------------------------------------------------------------------------

  int _calculateAldreteScore() {
    return _activityScore +
        _respirationScore +
        _circulationScore +
        _consciousnessScore +
        _o2SatScore;
  }

  Widget _buildPacuRecoveryTab(BuildContext context, bool isDark, SurgeryActionOrder s) {
    final totalScore = _calculateAldreteScore();
    final isReady = totalScore >= 9;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Score Badge Card
        _buildCardContainer(
          isDark: isDark,
          borderColor: isReady ? const Color(0xFF10B981) : const Color(0xFFF59E0B),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: (isReady ? const Color(0xFF10B981) : const Color(0xFFF59E0B)).withValues(alpha: 0.15),
                  shape: BoxShape.circle,
                ),
                child: Text(
                  '$totalScore/10',
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                    color: isReady ? const Color(0xFF10B981) : const Color(0xFFF59E0B),
                  ),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isReady ? 'Safe for PACU Discharge / Transfer' : 'Under Recovery Observation (< 9)',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                        color: isReady ? const Color(0xFF10B981) : const Color(0xFFF59E0B),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Modified Aldrete Score: Minimum score of 9 is required for safe transfer to destination ward or ICU.',
                      style: TextStyle(fontSize: 12, color: isDark ? Colors.grey[400] : Colors.grey[600]),
                    ),
                  ],
                ),
              ),
              ElevatedButton.icon(
                onPressed: _savePacuRecord,
                icon: const Icon(LucideIcons.save, size: 15),
                label: const Text('Save PACU Record'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: pacuAccent,
                  foregroundColor: Colors.white,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // 5 Interactive Aldrete Scoring Rows
        _buildCardContainer(
          isDark: isDark,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildSectionHeader(
                title: 'Modified Aldrete Criteria',
                icon: LucideIcons.activity,
                color: pacuAccent,
              ),
              const Divider(height: 24),
              _buildAldreteScoringRow('1. Activity', _activityScore, [
                const DropdownMenuItem(value: 2, child: Text('2 - Able to move 4 extremities voluntarily or on command')),
                const DropdownMenuItem(value: 1, child: Text('1 - Able to move 2 extremities voluntarily')),
                const DropdownMenuItem(value: 0, child: Text('0 - Unable to move extremities voluntarily')),
              ], (v) => setState(() => _activityScore = v)),
              const Divider(height: 16),
              _buildAldreteScoringRow('2. Respiration', _respirationScore, [
                const DropdownMenuItem(value: 2, child: Text('2 - Able to breathe deeply and cough freely')),
                const DropdownMenuItem(value: 1, child: Text('1 - Dyspneic, shallow or limited breathing')),
                const DropdownMenuItem(value: 0, child: Text('0 - Apneic or on mechanical ventilation')),
              ], (v) => setState(() => _respirationScore = v)),
              const Divider(height: 16),
              _buildAldreteScoringRow('3. Circulation (BP)', _circulationScore, [
                const DropdownMenuItem(value: 2, child: Text('2 - BP within ±20% of pre-anesthetic level')),
                const DropdownMenuItem(value: 1, child: Text('1 - BP within ±20–49% of pre-anesthetic level')),
                const DropdownMenuItem(value: 0, child: Text('0 - BP within ±50% of pre-anesthetic level')),
              ], (v) => setState(() => _circulationScore = v)),
              const Divider(height: 16),
              _buildAldreteScoringRow('4. Consciousness', _consciousnessScore, [
                const DropdownMenuItem(value: 2, child: Text('2 - Fully awake and oriented')),
                const DropdownMenuItem(value: 1, child: Text('1 - Arousable on calling / verbal stimulation')),
                const DropdownMenuItem(value: 0, child: Text('0 - Unresponsive to verbal stimulation')),
              ], (v) => setState(() => _consciousnessScore = v)),
              const Divider(height: 16),
              _buildAldreteScoringRow('5. O2 Saturation', _o2SatScore, [
                const DropdownMenuItem(value: 2, child: Text('2 - Maintains SpO2 >92% on room air')),
                const DropdownMenuItem(value: 1, child: Text('1 - Requires supplemental O2 to maintain SpO2 >90%')),
                const DropdownMenuItem(value: 0, child: Text('0 - SpO2 <90% even with supplemental O2')),
              ], (v) => setState(() => _o2SatScore = v)),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // Destination & Handoff Card
        _buildCardContainer(
          isDark: isDark,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildSectionHeader(
                title: 'PACU Disposition & Handoff',
                icon: LucideIcons.send,
                color: pacuAccent,
              ),
              const Divider(height: 24),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      value: _dischargeDestination,
                      decoration: const InputDecoration(
                        labelText: 'Transfer / Discharge Destination',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      items: [
                        'Surgical Ward',
                        'Intensive Care Unit (ICU)',
                        'High Dependency Unit (HDU)',
                        'Daycare Surgical Discharge',
                        'Emergency Department',
                      ].map((d) => DropdownMenuItem(value: d, child: Text(d, style: const TextStyle(fontSize: 13)))).toList(),
                      onChanged: (val) {
                        if (val != null) setState(() => _dischargeDestination = val);
                      },
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: TextFormField(
                      controller: _pacuNurseCtrl,
                      decoration: const InputDecoration(
                        labelText: 'PACU Recovery Nurse Name',
                        prefixIcon: Icon(LucideIcons.user, size: 18),
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _pacuNotesCtrl,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'PACU Recovery Clinical Notes & Handoff Summary',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildAldreteScoringRow(
    String title,
    int currentValue,
    List<DropdownMenuItem<int>> items,
    ValueChanged<int> onChanged,
  ) {
    return Row(
      children: [
        SizedBox(
          width: 180,
          child: Text(
            title,
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
          ),
        ),
        Expanded(
          child: DropdownButtonFormField<int>(
            value: currentValue,
            decoration: const InputDecoration(
              border: OutlineInputBorder(),
              isDense: true,
            ),
            items: items,
            onChanged: (val) {
              if (val != null) onChanged(val);
            },
          ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // SAVE HANDLERS & BOTTOM BAR
  // ---------------------------------------------------------------------------

  String _getModuleName(int index) {
    switch (index) {
      case 0:
        return 'Dashboard';
      case 1:
        return 'WHO Checklist';
      case 2:
        return 'Anesthesia Record';
      case 3:
        return 'Operative Report';
      case 4:
        return 'Nursing & Counts';
      case 5:
        return 'PACU Record';
      default:
        return 'Module';
    }
  }

  String _getSaveButtonLabel() {
    switch (_tabController.index) {
      case 1:
        return 'Save WHO Checklist Only';
      case 2:
        return 'Save Anesthesia Only';
      case 3:
        return 'Save Op Report Only';
      case 4:
        return 'Save Nursing Only';
      case 5:
        return 'Save PACU Only';
      default:
        return 'Save Active Module';
    }
  }

  Color _getSaveButtonColor() {
    switch (_tabController.index) {
      case 1:
        return otAccent;
      case 2:
        return anesthesiaAccent;
      case 3:
        return surgeonAccent;
      case 4:
        return nursingAccent;
      case 5:
        return pacuAccent;
      default:
        return otAccent;
    }
  }

  void _saveActiveTab() {
    switch (_tabController.index) {
      case 0:
        Get.snackbar(
          'Dashboard View',
          'Select a specific module tab or card to edit and save that clinical record.',
          snackPosition: SnackPosition.BOTTOM,
          backgroundColor: otAccent.withValues(alpha: 0.9),
          colorText: Colors.white,
        );
        break;
      case 1:
        _saveWhoChecklist();
        break;
      case 2:
        _saveAnesthesiaRecord();
        break;
      case 3:
        _saveSurgeryProcedures();
        break;
      case 4:
        _saveNurseRecord();
        break;
      case 5:
        _savePacuRecord();
        break;
    }
  }

  void _saveWhoChecklist() {
    final existing = _surgeryCtrl.activeWhoChecklist.value;
    final checklist = WhoSurgicalChecklist(
      id: existing?.id ?? '',
      surgeryId: surgery.id,
      patientId: surgery.patientId,
      encounterId: surgery.encounterId,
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
    Get.snackbar(
      'WHO Checklist Saved',
      'WHO Safe Surgery Checklist updated successfully.',
      snackPosition: SnackPosition.BOTTOM,
      backgroundColor: const Color(0xFF10B981).withValues(alpha: 0.9),
      colorText: Colors.white,
    );
  }

  void _saveAnesthesiaRecord() {
    final existing = _surgeryCtrl.activeAnesthesiaRecord.value;
    final record = SurgicalAnesthesiaRecord(
      id: existing?.id ?? '',
      surgeryId: surgery.id,
      patientId: surgery.patientId,
      encounterId: surgery.encounterId,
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
    Get.snackbar(
      'Anesthesia Record Saved',
      'Intraoperative anesthesia record updated successfully.',
      snackPosition: SnackPosition.BOTTOM,
      backgroundColor: const Color(0xFF8B5CF6).withValues(alpha: 0.9),
      colorText: Colors.white,
    );
  }

  Future<void> _saveSurgeryProcedures() async {
    final procs = _surgeryCtrl.selectedSurgeryProcedures.isNotEmpty
        ? _surgeryCtrl.selectedSurgeryProcedures
        : surgery.procedures;
    final primaryProc = procs.where((p) => p.isPrimary).firstOrNull ?? (procs.isNotEmpty ? procs.first : null);

    if (primaryProc != null) {
      final updated = primaryProc.copyWith(
        surgeonName: _surgeonNameCtrl.text.trim().isNotEmpty ? _surgeonNameCtrl.text.trim() : primaryProc.surgeonName,
        assistantName: _assistantNameCtrl.text.trim().isNotEmpty ? _assistantNameCtrl.text.trim() : primaryProc.assistantName,
        preOpDiagnosis: _preOpDiagnosisCtrl.text.trim(),
        postOpDiagnosis: _postOpDiagnosisCtrl.text.trim(),
        findings: _findingsCtrl.text.trim(),
        procedureDescription: _procedureDescriptionCtrl.text.trim(),
        surgicalNotes: _surgicalNotesCtrl.text.trim(),
        postOpPlan: _postOpPlanCtrl.text.trim(),
      );
      await _surgeryCtrl.updateProcedure(updated);
    } else {
      await _surgeryCtrl.addProcedure(
        surgeryId: surgery.id,
        patientId: surgery.patientId,
        encounterId: surgery.encounterId,
        procedureName: surgery.procedureName.isNotEmpty ? surgery.procedureName : 'Surgical Procedure',
        isPrimary: true,
        surgeonName: _surgeonNameCtrl.text.trim(),
        assistantName: _assistantNameCtrl.text.trim(),
        preOpDiagnosis: _preOpDiagnosisCtrl.text.trim(),
        postOpDiagnosis: _postOpDiagnosisCtrl.text.trim(),
        findings: _findingsCtrl.text.trim(),
        procedureDescription: _procedureDescriptionCtrl.text.trim(),
        surgicalNotes: _surgicalNotesCtrl.text.trim(),
        postOpPlan: _postOpPlanCtrl.text.trim(),
      );
    }
    Get.snackbar(
      'Operative Report Saved',
      'Operative notes and surgical procedures updated in procedure record.',
      snackPosition: SnackPosition.BOTTOM,
      backgroundColor: const Color(0xFF3B82F6).withValues(alpha: 0.9),
      colorText: Colors.white,
    );
  }

  void _saveNurseRecord() {
    final existing = _surgeryCtrl.activeNurseRecord.value;
    final record = PerioperativeNurseRecord(
      id: existing?.id ?? '',
      surgeryId: surgery.id,
      patientId: surgery.patientId,
      encounterId: surgery.encounterId,
      scrubNurseName: _scrubNurseCtrl.text.trim(),
      circulatingNurseName: _circulatingNurseCtrl.text.trim(),
      patientPosition: _patientPosition,
      skinPrepSolution: _skinPrep,
      woundClassification: _woundClass,
      countsData: _counts,
      countsCorrect: _counts.every((c) => c.isCorrect),
      countsDiscrepancyNote: _countsNoteCtrl.text.trim(),
      nurseNotes: _nurseNotesCtrl.text.trim(),
      createdAt: existing?.createdAt ?? DateTime.now(),
      updatedAt: DateTime.now(),
    );
    _surgeryCtrl.saveNurseRecord(record);
    Get.snackbar(
      'Nursing Record Saved',
      'Perioperative nursing & counts record updated successfully.',
      snackPosition: SnackPosition.BOTTOM,
      backgroundColor: const Color(0xFF10B981).withValues(alpha: 0.9),
      colorText: Colors.white,
    );
  }

  void _savePacuRecord() {
    final existing = _surgeryCtrl.activePacuRecord.value;
    final total = _calculateAldreteScore();
    final record = PacuRecoveryRecord(
      id: existing?.id ?? '',
      surgeryId: surgery.id,
      patientId: surgery.patientId,
      encounterId: surgery.encounterId,
      pacuNurseName: _pacuNurseCtrl.text.trim(),
      dischargeAldreteScore: total,
      aldreteDetails: AldreteScore(
        activity: _activityScore,
        respiration: _respirationScore,
        circulation: _circulationScore,
        consciousness: _consciousnessScore,
        o2Saturation: _o2SatScore,
      ),
      dischargeCriteriaMet: total >= 9,
      painScore: _painScore,
      dischargeDestination: _dischargeDestination,
      pacuClinicalNotes: _pacuNotesCtrl.text.trim(),
      createdAt: existing?.createdAt ?? DateTime.now(),
      updatedAt: DateTime.now(),
    );
    _surgeryCtrl.savePacuRecord(record);
    Get.snackbar(
      'PACU Record Saved',
      'PACU post-anesthesia recovery record updated successfully.',
      snackPosition: SnackPosition.BOTTOM,
      backgroundColor: const Color(0xFFF59E0B).withValues(alpha: 0.9),
      colorText: Colors.white,
    );
  }

  Widget _buildDossierBottomBar(BuildContext context, bool isDark, SurgeryActionOrder s) {
    final activeIdx = _tabController.index;
    final isDashboard = activeIdx == 0;
    final moduleName = _getModuleName(activeIdx);
    final buttonColor = _getSaveButtonColor();

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        border: Border(
          top: BorderSide(
            color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
          ),
        ),
      ),
      child: SafeArea(
        child: Row(
          children: [
            Icon(
              isDashboard ? LucideIcons.layoutDashboard : LucideIcons.checkCircle2,
              size: 16,
              color: isDark ? Colors.grey[400] : Colors.grey[600],
            ),
            const SizedBox(width: 8),
            Text(
              isDashboard
                  ? 'Surgical Case #${s.id.length > 8 ? s.id.substring(0, 8) : s.id} • Live Perioperative Dashboard • Select any module to edit'
                  : 'Active Module: $moduleName • Saves independently to database without whole-dossier bundling',
              style: TextStyle(fontSize: 12, color: isDark ? Colors.grey[400] : Colors.grey[600]),
            ),
            const Spacer(),
            if (!isDashboard) ...[
              TextButton.icon(
                onPressed: () => setState(() => _tabController.animateTo(0)),
                icon: const Icon(LucideIcons.layoutDashboard, size: 16),
                label: const Text('Back to Dashboard'),
              ),
              const SizedBox(width: 12),
              ElevatedButton.icon(
                onPressed: _saveActiveTab,
                icon: const Icon(LucideIcons.save, size: 16),
                label: Text(
                  'Save $moduleName Only',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: buttonColor,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
              ),
            ] else ...[
              TextButton.icon(
                onPressed: () {
                  if (context.canPop()) {
                    context.pop();
                  } else {
                    final currentUri = GoRouterState.of(context).uri;
                    final queryParams = Map<String, String>.from(currentUri.queryParameters)..remove('tab');
                    final otUri = Uri(
                      path: Routes.OT_PORTAL,
                      queryParameters: queryParams.isEmpty ? null : queryParams,
                    );
                    context.go(otUri.toString());
                  }
                },
                icon: const Icon(LucideIcons.arrowLeft, size: 16),
                label: const Text('Return to OT Calendar'),
              ),
              const SizedBox(width: 12),
              ElevatedButton.icon(
                onPressed: () => setState(() => _tabController.animateTo(1)),
                icon: const Icon(LucideIcons.edit3, size: 16),
                label: const Text('Document Modules', style: TextStyle(fontWeight: FontWeight.bold)),
                style: ElevatedButton.styleFrom(
                  backgroundColor: otAccent,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
