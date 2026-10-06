import 'package:flutter/material.dart';
import 'package:icrc_fieldhospital/ui/features/common/widgets/app_toast.dart';
import 'package:get/get.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../app/routes/app_routes.dart';
import '../../../../data/models/app_permissions.dart';
import '../../../../data/models/clinical_action_models.dart';
import '../../../../data/models/patient.dart';
import '../../../../data/models/surgical_dossier_models.dart';
import '../../auth/controllers/auth_controller.dart';
import '../../patient/controllers/patient_controller.dart';
import '../controllers/surgery_controller.dart';
import '../widgets/surgical_dossier_dashboard_tab.dart';
import '../widgets/surgical_dossier_module_editors.dart';
import '../../patient/widgets/consents/consent_gate.dart';
import '../../../../app/routes/app_links.dart';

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

  // Primary Theme Accent Colors for Perioperative Medicine
  static const Color otAccent = Color(0xFF06B6D4); // Cyan / OT Teal
  static const Color whoAccent = Color(0xFF06B6D4); // Cyan
  static const Color anesthesiaAccent = Color(0xFF8B5CF6); // Purple
  static const Color surgeonAccent = Color(0xFF3B82F6); // Blue
  static const Color nursingAccent = Color(0xFF10B981); // Emerald
  static const Color countsAccent = Color(0xFF0D9488); // Teal
  static const Color pacuAccent = Color(0xFFF59E0B); // Warm Amber

  SurgeryActionOrder? get _activeSurgery {
    final targetId = widget.surgeryId ?? widget.surgery?.id;
    if (targetId == null) return widget.surgery;
    return _surgeryCtrl.surgeries.firstWhereOrNull((s) => s.id == targetId) ??
        widget.surgery;
  }

  /// The case this dossier is for, or null while the queue is still loading
  /// or if the id does not resolve.
  ///
  /// This used to fall back to a blank placeholder surgery, so a deep link
  /// rendered a fully-populated-looking dossier for a patient with no name,
  /// and anything saved in that window was written against an empty id.
  SurgeryActionOrder? get surgery => _activeSurgery;

  /// Whether the current user may write to [permission]'s module of this case.
  ///
  /// Two separate reasons to refuse: the case is closed to further
  /// documentation, or this discipline does not own that module. The route
  /// guard only checks that the user may open the OT portal at all.
  bool _canWrite(String permission) {
    if (_locked) return false;
    // Deny rather than throw when auth is not available: an unknown role is
    // not a permitted one, and a missing controller must not take the dossier
    // down with it.
    if (!Get.isRegistered<AuthController>()) return false;
    return Get.find<AuthController>().can(permission);
  }

  /// Whether this case is closed to further documentation. Write controls are
  /// disabled when it is; the controller refuses the write regardless.
  bool get _locked {
    final s = surgery;
    // Nothing resolved: refuse writes rather than defaulting to editable.
    if (s == null) return true;
    return _surgeryCtrl.isCaseLocked(s.id);
  }

  /// Procedures streamed for *this* case, falling back to the snapshot carried
  /// on the surgery itself before the stream has emitted.
  List<SurgicalProcedure> _proceduresFor(SurgeryActionOrder s) {
    final streamed = _surgeryCtrl.proceduresFor(s.id);
    return streamed.isNotEmpty ? streamed : s.procedures;
  }

  @override
  void initState() {
    super.initState();
    _tabController = TabController(
      length: 7,
      vsync: this,
      initialIndex: widget.initialTabIndex.clamp(0, 6),
    );

    _tabController.addListener(() {
      if (!mounted) return;
      // Rebuild as soon as the index changes rather than waiting for the
      // indicator animation to settle: the body is built from
      // _tabController.index now, so waiting would leave the previous tab on
      // screen for the length of the transition.
      setState(() {});
      if (_tabController.indexIsChanging) return;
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
    if (targetId.isNotEmpty) {
      _surgeryCtrl.bindSurgicalDossier(targetId);
    }
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  void _navigateToPatientProfile(BuildContext context, Patient patient) {
    context.go(AppLinks.patient(patient.id));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    // Only case resolution and the patient lookup are observed here. The tab
    // strip and the tab body observe their own modules below, so documenting
    // one module no longer rebuilds the entire dossier.
    return Obx(() {
      final s = surgery;
      if (s == null) {
        return _surgeryCtrl.surgeriesLoaded.value
            ? _buildCaseNotFound(context, isDark)
            : _buildLoadingCase(isDark);
      }
      final patient = _patientCtrl.patients.firstWhereOrNull(
        (p) => p.id == s.patientId,
      );

      return Scaffold(
        backgroundColor:
            isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
        appBar: _buildTopAppBar(context, isDark, s, patient),
        body: Column(
          children: [
            // 1. PINNED HERO PATIENT & SURGERY HEADER BANNER
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
              child: _buildHeroHeader(context, isDark, s, patient),
            ),

            // 1b. CLOSED-CASE NOTICE
            if (_locked)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFF64748B).withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: const Color(0xFF64748B).withValues(alpha: 0.4),
                    ),
                  ),
                  child: Row(
                    children: [
                      const Icon(LucideIcons.lock,
                          size: 16, color: Color(0xFF64748B)),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'This case is ${SurgeryStatus.fromString(s.status).displayName.toLowerCase()}. '
                          'The dossier is read-only — correcting a closed record needs an addendum, not an edit.',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: isDark
                                ? Colors.grey[300]
                                : const Color(0xFF475569),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),

            // 1c. CONSENT: what stops the case going ahead, or an override
            // still waiting for its second doctor.
            if (!_locked)
              Obx(() {
                final standing = _surgeryCtrl.consentFor(s);
                final show =
                    !standing.coverage.allows ||
                    (standing.record?.awaitsCosign ?? false);
                if (!show) return const SizedBox.shrink();
                return Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
                  child: ConsentNotice(order: s, standing: standing),
                );
              }),

            // 2. PRIMARY 7-TAB NAVIGATION BAR. Its labels count WHO phases and
            // the Aldrete score, so it observes those two modules only.
            Obx(() => _buildTabStrip(isDark, s)),

            // 3. THE ACTIVE TAB, AND ONLY THE ACTIVE TAB. A TabBarView builds
            // every child eagerly, so all seven tab bodies were constructed on
            // every rebuild of the dossier.
            Expanded(
              child: Obx(() => _buildActiveTab(context, isDark, s, patient)),
            ),
          ],
        ),
      );
    });
  }

  Widget _buildTabStrip(bool isDark, SurgeryActionOrder s) {
    final who = _surgeryCtrl.whoChecklistFor(s.id);
    final whoCompletedCount = (who?.signInCompleted == true ? 1 : 0) +
        (who?.timeOutCompleted == true ? 1 : 0) +
        (who?.signOutCompleted == true ? 1 : 0);

    // The live assessment. dischargeAldreteScore is only stamped at discharge,
    // so reading it here would show 0 for a scored patient.
    final aldreteScore =
        _surgeryCtrl.pacuRecordFor(s.id)?.aldreteDetails.totalScore ?? 0;

    return Container(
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
        unselectedLabelColor:
            isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
        indicatorColor: otAccent,
        indicatorWeight: 3,
        labelStyle: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
        tabs: [
          const Tab(
            icon: Icon(LucideIcons.layoutDashboard, size: 17),
            text: 'Case Dashboard',
          ),
          Tab(
            icon: const Icon(LucideIcons.shieldCheck, size: 17),
            text: 'WHO Safety ($whoCompletedCount/3)',
          ),
          const Tab(
            icon: Icon(LucideIcons.syringe, size: 17),
            text: 'Anesthesia',
          ),
          Tab(
            icon: const Icon(LucideIcons.fileText, size: 17),
            text: s.isDamageControl ? 'Surgical (DCS)' : 'Surgical',
          ),
          const Tab(
            icon: Icon(LucideIcons.userCheck, size: 17),
            text: 'Nursing',
          ),
          const Tab(
            icon: Icon(LucideIcons.table, size: 17),
            text: 'Nursing Count',
          ),
          Tab(
            icon: const Icon(LucideIcons.heartPulse, size: 17),
            text: 'PACU Recovery ($aldreteScore/10)',
          ),
        ],
      ),
    );
  }

  Widget _buildActiveTab(
    BuildContext context,
    bool isDark,
    SurgeryActionOrder s,
    Patient? patient,
  ) {
    switch (_tabController.index) {
      case 1:
        return _wrapTabContent(_buildWhoChecklistTab(context, isDark, s));
      case 2:
        return _wrapTabContent(_buildAnesthesiaTab(context, isDark, s));
      case 3:
        return _wrapTabContent(
          _buildOpReportAndProceduresTab(context, isDark, s),
        );
      case 4:
        return _wrapTabContent(_buildNursingTab(context, isDark, s));
      case 5:
        return _wrapTabContent(_buildNursingCountTab(context, isDark, s));
      case 6:
        return _wrapTabContent(_buildPacuRecoveryTab(context, isDark, s));
      case 0:
      default:
        return SurgicalDossierDashboardTab(
          surgery: s,
          patient: patient,
          whoChecklist: _surgeryCtrl.whoChecklistFor(s.id),
          anesthesiaRecord: _surgeryCtrl.anesthesiaRecordFor(s.id),
          procedures: _proceduresFor(s),
          nurseRecord: _surgeryCtrl.nurseRecordFor(s.id),
          pacuRecord: _surgeryCtrl.pacuRecordFor(s.id),
          consent: _surgeryCtrl.consentFor(s),
          onNavigateToTab: _tabController.animateTo,
          onRefresh: () {},
          canWrite: _canWrite,
        );
    }
  }

  Widget _buildLoadingCase(bool isDark) {
    return Scaffold(
      backgroundColor:
          isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
      appBar: AppBar(title: const Text('Surgical Case Dossier')),
      body: const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 28,
              height: 28,
              child: CircularProgressIndicator(strokeWidth: 3),
            ),
            SizedBox(height: 14),
            Text('Loading surgical case…', style: TextStyle(fontSize: 13)),
          ],
        ),
      ),
    );
  }

  Widget _buildCaseNotFound(BuildContext context, bool isDark) {
    final id = widget.surgeryId ?? widget.surgery?.id ?? '';
    return Scaffold(
      backgroundColor:
          isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
      appBar: AppBar(title: const Text('Surgical Case Dossier')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: const Color(0xFFF59E0B).withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
                child: const Icon(LucideIcons.fileQuestion,
                    size: 30, color: Color(0xFFF59E0B)),
              ),
              const SizedBox(height: 16),
              const Text(
                'Surgical case not found',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              Text(
                id.isEmpty
                    ? 'No case was specified for this dossier.'
                    : 'No case matches id "$id". It may have been cancelled '
                        'and removed, or the link may be out of date.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13,
                  height: 1.4,
                  color: isDark ? Colors.grey[400] : Colors.grey[600],
                ),
              ),
              const SizedBox(height: 20),
              ElevatedButton.icon(
                onPressed: () => context.go(Routes.OT_PORTAL),
                icon: const Icon(LucideIcons.arrowLeft, size: 16),
                label: const Text('Back to OT Portal'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: otAccent,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 12,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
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
  // TOP APP BAR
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
                ),
            ],
          ),
        ],
      ),
      actions: [
        if (s.operatingRoom?.isNotEmpty == true)
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Chip(
              avatar: const Icon(LucideIcons.doorOpen, size: 14, color: otAccent),
              label: Text(
                s.operatingRoom!,
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: otAccent),
              ),
              backgroundColor: otAccent.withValues(alpha: 0.1),
              side: BorderSide.none,
            ),
          ),
        IconButton(
          icon: const Icon(LucideIcons.refreshCw, size: 18),
          tooltip: 'Refresh Case Data',
          onPressed: () {
            if (s.id.isNotEmpty) {
              _surgeryCtrl.bindSurgicalDossier(s.id);
            }
          },
        ),
        const SizedBox(width: 8),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // HERO PATIENT & SURGERY HEADER BANNER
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

    final priorityColor = s.priority.color;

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

              // Patient details
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: InkWell(
                            onTap: patient != null
                                ? () => _navigateToPatientProfile(context, patient)
                                : null,
                            child: Text(
                              patient?.name ?? 'Unknown Patient',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                                color: isDark ? Colors.white : const Color(0xFF0F172A),
                                decoration: TextDecoration.underline,
                                decorationStyle: TextDecorationStyle.dotted,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        if (patient != null) ...[
                          Text(
                            '${patient.age}y • ${patient.gender.name.toUpperCase()}',
                            style: TextStyle(
                              fontSize: 12,
                              color: isDark ? Colors.grey[400] : Colors.grey[600],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: isDark ? const Color(0xFF334155) : const Color(0xFFF1F5F9),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              'MRN: ${patient.nationalId.isNotEmpty ? patient.nationalId : patient.id.substring(0, 8)}',
                              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, fontFamily: 'monospace'),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 12,
                      runSpacing: 4,
                      children: [
                        _buildInfoChip(
                          icon: LucideIcons.activity,
                          label: s.procedureName.isNotEmpty ? s.procedureName : 'Procedure not stated',
                          color: surgeonAccent,
                        ),
                        _buildInfoChip(
                          icon: LucideIcons.user,
                          label: s.surgeonName.isNotEmpty ? 'Surgeon: ${s.surgeonName}' : 'Surgeon unassigned',
                          color: isDark ? Colors.grey[300]! : Colors.grey[700]!,
                        ),
                        if (s.preferredDate != null)
                          _buildInfoChip(
                            icon: LucideIcons.calendar,
                            label: DateFormat('dd MMM yyyy • HH:mm').format(s.preferredDate!),
                            color: isDark ? Colors.grey[300]! : Colors.grey[700]!,
                          ),
                      ],
                    ),
                  ],
                ),
              ),

              // Priority & Status badges
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: priorityColor.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: priorityColor.withValues(alpha: 0.3)),
                    ),
                    child: Text(
                      s.priority.displayName.toUpperCase(),
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: priorityColor,
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  _buildStatusBadge(s.status),
                ],
              ),
            ],
          );
        },
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // TAB 1: WHO SAFETY CHECKLIST
  // ---------------------------------------------------------------------------

  Widget _buildWhoChecklistTab(BuildContext context, bool isDark, SurgeryActionOrder s) {
    final who = _surgeryCtrl.whoChecklistFor(s.id);
    // Consent is read from its record, not ticked (20261117100000).
    final consent = _surgeryCtrl.consentFor(s);
    // Sign Out's counts item is reported from the nursing record, so it stays
    // true to the reconciliation table even after the checklist was signed.
    final nurse = _surgeryCtrl.nurseRecordFor(s.id);
    final countsDocumented = nurse?.countsData.isNotEmpty == true;
    final countsReconciled = nurse?.countsReconciled == true;
    // Structured as a null check rather than a bool so `who` promotes to
    // non-null for the rest of the method.
    if (who == null || !who.hasAnyEntry) {
      return _buildEmptyStateCard(
        isDark: isDark,
        icon: LucideIcons.shieldCheck,
        accentColor: whoAccent,
        title: 'WHO Surgical Safety Checklist Not Started',
        description:
            'Conduct the perioperative 3-phase checklist: Sign In (before induction), Time Out (before skin incision), and Sign Out (before patient leaves OR) to protect patient safety.',
        actions: [
          ElevatedButton.icon(
            onPressed: !_canWrite(AppPermissions.editSurgicalChecklist) ? null : () {
              WhoChecklistFormDialog.show(
                context,
                existingChecklist: who,
                surgeryId: s.id,
                patientId: s.patientId,
                encounterId: s.encounterId,
              );
            },
            icon: const Icon(LucideIcons.clipboardCheck, size: 16),
            label: const Text('Start WHO Safety Checklist'),
            style: ElevatedButton.styleFrom(
              backgroundColor: whoAccent,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            ),
          ),
        ],
      );
    }

    final whoDoneCount = (who.signInCompleted ? 1 : 0) +
        (who.timeOutCompleted ? 1 : 0) +
        (who.signOutCompleted ? 1 : 0);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Top Header Banner
        _buildCardContainer(
          isDark: isDark,
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: whoAccent.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(LucideIcons.shieldCheck, color: whoAccent, size: 24),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Text(
                          'WHO Safe Surgery Checklist',
                          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(width: 10),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: whoDoneCount == 3
                                ? const Color(0xFF10B981).withValues(alpha: 0.15)
                                : const Color(0xFFF59E0B).withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            whoDoneCount == 3 ? 'FULLY VERIFIED (3/3)' : 'IN PROGRESS ($whoDoneCount/3 PHASES)',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              color: whoDoneCount == 3 ? const Color(0xFF10B981) : const Color(0xFFF59E0B),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Universal surgical protocol verified by surgeon, anesthetist, and perioperative nursing staff.',
                      style: TextStyle(fontSize: 12, color: isDark ? Colors.grey[400] : Colors.grey[600]),
                    ),
                  ],
                ),
              ),
              ElevatedButton.icon(
                onPressed: !_canWrite(AppPermissions.editSurgicalChecklist) ? null : () {
                  WhoChecklistFormDialog.show(
                    context,
                    existingChecklist: who,
                    surgeryId: s.id,
                    patientId: s.patientId,
                    encounterId: s.encounterId,
                  );
                },
                icon: const Icon(LucideIcons.edit3, size: 15),
                label: const Text('Edit Checklist'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: whoAccent,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // Sign Out and the count sheet are two records of the same fact. If
        // they drift apart — the sheet edited after Sign Out was signed — say
        // so rather than letting the checklist quietly assert the count was
        // correct.
        if (who.signOutCompleted && !countsReconciled) ...[
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFFEF4444).withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: const Color(0xFFEF4444).withValues(alpha: 0.4),
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(LucideIcons.alertTriangle,
                    size: 20, color: Color(0xFFEF4444)),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Sign Out conflicts with the count sheet',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFFEF4444),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        countsDocumented
                            ? 'Sign Out is signed off, but the reconciliation '
                                'table still shows a count discrepancy.'
                            : 'Sign Out is signed off, but no surgical count '
                                'sheet has been documented for this case.',
                        style: const TextStyle(fontSize: 13),
                      ),
                    ],
                  ),
                ),
                TextButton.icon(
                  onPressed: () => _tabController.animateTo(5),
                  icon: const Icon(LucideIcons.table, size: 15),
                  label: const Text('Open Nursing Count'),
                  style: TextButton.styleFrom(
                    foregroundColor: const Color(0xFFEF4444),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
        ],

        // Phase Cards
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Phase 1: Sign In
            Expanded(
              child: _buildWhoPhaseSummaryCard(
                title: 'Phase 1: Sign In',
                subtitle: 'Before induction of anesthesia',
                isComplete: who.signInCompleted,
                signedBy: who.signInBy,
                signedAt: who.signInAt,
                accentColor: const Color(0xFF06B6D4),
                isDark: isDark,
                items: [
                  _ChecklistItem('Identity, site & procedure confirmed', who.signIn.patientConfirmed),
                  _ChecklistItem(
                    'Consent: ${consent.record?.summaryLine ?? 'none recorded'}',
                    consent.coverage.allows,
                  ),
                  _ChecklistItem('Surgical site marked / NA', who.signIn.siteMarked),
                  _ChecklistItem('Pulse oximeter functioning on patient', who.signIn.pulseOxOn),
                  _ChecklistItem('Anesthesia machine & medication check done', who.signIn.anesthesiaCheckDone),
                  _ChecklistItem.risk(
                    present: 'Known allergy',
                    absent: 'No known allergy',
                    flagged: who.signIn.knownAllergy,
                    detail: who.signIn.allergyDetails,
                  ),
                  _ChecklistItem.risk(
                    present: 'Difficult airway / aspiration risk',
                    absent: 'No difficult airway or aspiration risk',
                    flagged: who.signIn.difficultAirwayRisk,
                    detail: who.signIn.difficultAirwayPlan,
                  ),
                  _ChecklistItem.risk(
                    present: 'Risk of >500 mL blood loss',
                    absent: 'No anticipated blood loss >500 mL',
                    flagged: who.signIn.bloodLossRisk,
                    detail: who.signIn.bloodAccessPlan,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 14),

            // Phase 2: Time Out
            Expanded(
              child: _buildWhoPhaseSummaryCard(
                title: 'Phase 2: Time Out',
                subtitle: 'Before skin incision',
                isComplete: who.timeOutCompleted,
                signedBy: who.timeOutBy,
                signedAt: who.timeOutAt,
                accentColor: const Color(0xFF3B82F6),
                isDark: isDark,
                items: [
                  _ChecklistItem('All team members introduced by name & role', who.timeOut.teamIntroduced),
                  _ChecklistItem('Patient name, procedure, incision site confirmed', who.timeOut.patientProcedureConfirmed),
                  _ChecklistItem('Surgeon critical events & duration reviewed', who.timeOut.surgeonCriticalReviewed),
                  _ChecklistItem('Anesthetist critical concerns reviewed', who.timeOut.anesthesiaCriticalReviewed),
                  _ChecklistItem('Nursing sterility & equipment indicators confirmed', who.timeOut.nurseSterilityReviewed),
                  _ChecklistItem(
                    who.timeOut.antibioticDetails?.isNotEmpty == true
                        ? 'Antibiotic prophylaxis given <60 min — ${who.timeOut.antibioticDetails}'
                        : 'Antibiotic prophylaxis given <60 min',
                    who.timeOut.antibioticWithin60Min,
                  ),
                  _ChecklistItem('Essential imaging displayed in OR', who.timeOut.imagingDisplayed),
                ],
              ),
            ),
            const SizedBox(width: 14),

            // Phase 3: Sign Out
            Expanded(
              child: _buildWhoPhaseSummaryCard(
                title: 'Phase 3: Sign Out',
                subtitle: 'Before patient leaves OR',
                isComplete: who.signOutCompleted,
                signedBy: who.signOutBy,
                signedAt: who.signOutAt,
                accentColor: const Color(0xFF10B981),
                isDark: isDark,
                items: [
                  _ChecklistItem('Procedure name verbally confirmed by nurse', who.signOut.procedureConfirmed),
                  _ChecklistItem(
                    countsDocumented
                        ? 'Instrument, sponge, needle counts reconciled '
                            '(${nurse!.countsData.length} items)'
                        : 'Instrument, sponge, needle counts — no count sheet documented',
                    countsReconciled,
                  ),
                  _ChecklistItem('Surgical specimen correctly labeled aloud', who.signOut.specimenLabeled),
                  _ChecklistItem.risk(
                    present: 'Equipment problem reported',
                    absent: 'No equipment problems',
                    flagged: who.signOut.equipmentIssues,
                    detail: who.signOut.equipmentIssuesDetails,
                  ),
                  _ChecklistItem('Key recovery & post-op management concerns reviewed', who.signOut.recoveryKeyConcernsReviewed),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildWhoPhaseSummaryCard({
    required String title,
    required String subtitle,
    required bool isComplete,
    required Color accentColor,
    required bool isDark,
    required List<_ChecklistItem> items,
    String? signedBy,
    DateTime? signedAt,
  }) {
    return _buildCardContainer(
      isDark: isDark,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: isComplete ? const Color(0xFF10B981) : Colors.grey,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                    Text(subtitle, style: TextStyle(fontSize: 11, color: isDark ? Colors.grey[400] : Colors.grey[600])),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: (isComplete ? const Color(0xFF10B981) : Colors.grey).withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  isComplete ? 'VERIFIED' : 'PENDING',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                    color: isComplete ? const Color(0xFF10B981) : Colors.grey,
                  ),
                ),
              ),
            ],
          ),
          const Divider(height: 20),
          for (final item in items) _buildChecklistRow(item, isDark),
          if (isComplete) ...[
            const Divider(height: 18),
            Row(
              children: [
                Icon(
                  signedBy != null ? LucideIcons.penLine : LucideIcons.alertCircle,
                  size: 12,
                  color: signedBy != null
                      ? (isDark ? Colors.grey[400] : Colors.grey[600])
                      : const Color(0xFFF59E0B),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    signedBy != null && signedAt != null
                        ? 'Attested by $signedBy • '
                            '${DateFormat('dd MMM HH:mm').format(signedAt)}'
                        : 'Attestation not recorded',
                    style: TextStyle(
                      fontSize: 11,
                      fontStyle: signedBy != null
                          ? FontStyle.normal
                          : FontStyle.italic,
                      color: signedBy != null
                          ? (isDark ? Colors.grey[400] : Colors.grey[600])
                          : const Color(0xFFF59E0B),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  /// Who wrote a module record and who last changed it. Records saved before
  /// attribution was wired up read 'System'.
  Widget _buildAuditLine({
    required String createdBy,
    required String? updatedBy,
    required DateTime updatedAt,
    required bool isDark,
  }) {
    final editor = updatedBy ?? createdBy;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        children: [
          Icon(LucideIcons.userCheck,
              size: 12, color: isDark ? Colors.grey[500] : Colors.grey[600]),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              'Recorded by $createdBy • Last edited by $editor '
              '${DateFormat('dd MMM HH:mm').format(updatedAt)}',
              style: TextStyle(
                fontSize: 11,
                color: isDark ? Colors.grey[500] : Colors.grey[600],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildChecklistRow(_ChecklistItem item, bool isDark) {
    const riskColor = Color(0xFFF59E0B);
    const doneColor = Color(0xFF10B981);
    const missingColor = Color(0xFFEF4444);

    if (item.isRisk) {
      final flagged = item.isChecked;
      // A cleared risk is a neutral statement of fact, not a pending step.
      final color = flagged ? riskColor : Colors.grey[500];
      final hasPlan = item.detail?.trim().isNotEmpty == true;
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              flagged ? LucideIcons.alertTriangle : LucideIcons.shieldCheck,
              size: 15,
              color: color,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    flagged ? item.label : (item.clearedLabel ?? item.label),
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: flagged ? FontWeight.w600 : FontWeight.normal,
                      color: flagged
                          ? riskColor
                          : (isDark ? Colors.grey[400] : Colors.grey[600]),
                    ),
                  ),
                  if (flagged)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        hasPlan ? item.detail!.trim() : 'No plan documented',
                        style: TextStyle(
                          fontSize: 11,
                          fontStyle: hasPlan ? FontStyle.normal : FontStyle.italic,
                          fontWeight:
                              hasPlan ? FontWeight.normal : FontWeight.w600,
                          color: hasPlan
                              ? (isDark ? Colors.grey[300] : Colors.grey[700])
                              : missingColor,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            item.isChecked ? LucideIcons.checkCircle2 : LucideIcons.circle,
            size: 15,
            color: item.isChecked ? doneColor : Colors.grey[400],
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              item.label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: item.isChecked ? FontWeight.w600 : FontWeight.normal,
                color: item.isChecked
                    ? (isDark ? Colors.white : const Color(0xFF0F172A))
                    : Colors.grey[500],
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // TAB 2: ANESTHESIA RECORD
  // ---------------------------------------------------------------------------

  Widget _buildAnesthesiaTab(BuildContext context, bool isDark, SurgeryActionOrder s) {
    final anes = _surgeryCtrl.anesthesiaRecordFor(s.id);

    if (anes == null) {
      return _buildEmptyStateCard(
        isDark: isDark,
        icon: LucideIcons.syringe,
        accentColor: anesthesiaAccent,
        title: 'No Intraoperative Anesthesia Record Documented',
        description:
            'Log intraoperative anesthetic technique, airway device, ASA classification, fasting status, fluid balance, blood loss, and intra-op events.',
        actions: [
          ElevatedButton.icon(
            onPressed: !_canWrite(AppPermissions.editAnesthesiaRecord) ? null : () {
              AnesthesiaRecordFormDialog.show(
                context,
                existingRecord: anes,
                surgeryId: s.id,
                patientId: s.patientId,
                encounterId: s.encounterId,
              );
            },
            icon: const Icon(LucideIcons.plus, size: 16),
            label: const Text('Document Anesthesia Record'),
            style: ElevatedButton.styleFrom(
              backgroundColor: anesthesiaAccent,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            ),
          ),
        ],
      );
    }

    final netFluid = anes.netFluidBalanceMl;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Header card
        _buildCardContainer(
          isDark: isDark,
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: anesthesiaAccent.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(LucideIcons.syringe, color: anesthesiaAccent, size: 24),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          anes.anesthetistName?.isNotEmpty == true
                              ? 'Anesthetist: ${anes.anesthetistName}'
                              : 'Intraoperative Anesthesia Record',
                          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(width: 10),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: anesthesiaAccent.withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            anes.effectiveAsaDisplay,
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              color: anesthesiaAccent,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${anes.primaryTechnique} • Airway: ${anes.airwayDevice}',
                      style: TextStyle(fontSize: 12, color: isDark ? Colors.grey[400] : Colors.grey[600]),
                    ),
                    _buildAuditLine(
                      createdBy: anes.createdBy,
                      updatedBy: anes.updatedBy,
                      updatedAt: anes.updatedAt,
                      isDark: isDark,
                    ),
                  ],
                ),
              ),
              ElevatedButton.icon(
                onPressed: !_canWrite(AppPermissions.editAnesthesiaRecord) ? null : () {
                  AnesthesiaRecordFormDialog.show(
                    context,
                    existingRecord: anes,
                    surgeryId: s.id,
                    patientId: s.patientId,
                    encounterId: s.encounterId,
                  );
                },
                icon: const Icon(LucideIcons.edit3, size: 15),
                label: const Text('Edit Anesthesia Record'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: anesthesiaAccent,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // 3 Structured Information Cards
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Card 1: Airway & Assessment
            Expanded(
              flex: 4,
              child: _buildCardContainer(
                isDark: isDark,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _buildSectionHeader(
                      title: 'Pre-op Assessment & Airway',
                      icon: LucideIcons.wind,
                      color: anesthesiaAccent,
                    ),
                    const Divider(height: 20),
                    _buildDataRow('ASA Physical Status', anes.effectiveAsaDisplay, isDark),
                    _buildDataRow('Emergency Status', anes.isEmergency ? 'Emergency Case (E)' : 'Elective', isDark),
                    _buildDataRow('Mallampati Score', anes.mallampatiClass, isDark),
                    _buildDataRow('NPO Solids', '${anes.npoHoursSolids ?? "N/A"} hours', isDark),
                    _buildDataRow('NPO Liquids', '${anes.npoHoursLiquids ?? "N/A"} hours', isDark),
                    _buildDataRow('Primary Technique', anes.primaryTechnique, isDark),
                    _buildDataRow('Airway Device', anes.airwayDevice, isDark),
                    if (anes.maintenanceAgents?.isNotEmpty == true)
                      _buildDataRow('Maintenance Agents', anes.maintenanceAgents!, isDark),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 14),

            // Card 2: Fluids, Hemodynamics & Balance
            Expanded(
              flex: 5,
              child: _buildCardContainer(
                isDark: isDark,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _buildSectionHeader(
                      title: 'Intraoperative Fluids & Hemodynamics',
                      icon: LucideIcons.droplets,
                      color: anesthesiaAccent,
                    ),
                    const Divider(height: 20),
                    Row(
                      children: [
                        _buildMetricBox('Crystalloids', '${anes.crystalloidsMl} mL', isDark),
                        const SizedBox(width: 8),
                        _buildMetricBox('Colloids', '${anes.colloidsMl} mL', isDark),
                        const SizedBox(width: 8),
                        _buildMetricBox('Blood Products', '${anes.bloodProductsMl} mL', isDark),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        _buildMetricBox('Blood Loss (EBL)', '${anes.estimatedBloodLossMl} mL', isDark, isAlert: anes.estimatedBloodLossMl > 500),
                        const SizedBox(width: 8),
                        _buildMetricBox('Urine Output', '${anes.urineOutputMl} mL', isDark),
                        const SizedBox(width: 8),
                        _buildMetricBox('Net Fluid Balance', '${netFluid >= 0 ? "+$netFluid" : "$netFluid"} mL', isDark, isHighlight: true),
                      ],
                    ),
                    if (anes.intraOpEvents?.isNotEmpty == true) ...[
                      const SizedBox(height: 16),
                      const Text(
                        'Intraoperative Events & Vitals Stability:',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 6),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF1F5F9),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
                        ),
                        child: Text(
                          anes.intraOpEvents!,
                          style: const TextStyle(fontSize: 13, height: 1.4),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // TAB 3: SURGEON OPERATIVE REPORT & PROCEDURES
  // ---------------------------------------------------------------------------

  Widget _buildOpReportAndProceduresTab(BuildContext context, bool isDark, SurgeryActionOrder s) {
    final procs = _proceduresFor(s);
    final primaryProc = procs.where((p) => p.isPrimary).firstOrNull ?? (procs.isNotEmpty ? procs.first : null);

    final hasData = procs.isNotEmpty ||
        (s.procedureDescription != null && s.procedureDescription!.isNotEmpty) ||
        (s.findings != null && s.findings!.isNotEmpty);

    if (!hasData) {
      return _buildEmptyStateCard(
        isDark: isDark,
        icon: LucideIcons.fileText,
        accentColor: surgeonAccent,
        title: 'No Surgeon Operative Report Documented',
        description:
            'Document surgical techniques, intraoperative anatomical findings, pre/post-operative diagnoses, specimen handling, and post-op care orders.',
        actions: [
          ElevatedButton.icon(
            onPressed: !_canWrite(AppPermissions.editOperativeNote) ? null : () {
              OperativeReportFormDialog.show(
                context,
                primaryProcedure: primaryProc,
                surgery: s,
                surgeryId: s.id,
                patientId: s.patientId,
                encounterId: s.encounterId,
              );
            },
            icon: const Icon(LucideIcons.fileText, size: 16),
            label: const Text('Document Operative Report'),
            style: ElevatedButton.styleFrom(
              backgroundColor: surgeonAccent,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            ),
          ),
          const SizedBox(width: 10),
          OutlinedButton.icon(
            onPressed: !_canWrite(AppPermissions.editOperativeNote) ? null : () {
              AddProcedureModalDialog.show(
                context,
                surgeryId: s.id,
                patientId: s.patientId,
                encounterId: s.encounterId,
                defaultSurgeon: s.surgeonName,
              );
            },
            icon: const Icon(LucideIcons.plus, size: 16),
            label: const Text('Add Procedure'),
            style: OutlinedButton.styleFrom(
              foregroundColor: surgeonAccent,
              side: const BorderSide(color: surgeonAccent),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            ),
          ),
        ],
      );
    }

    final leadSurgeon = primaryProc?.surgeonName?.isNotEmpty == true
        ? primaryProc!.surgeonName!
        : (s.surgeonName.isNotEmpty ? s.surgeonName : 'Unassigned');
    final assistant = primaryProc?.assistantName?.isNotEmpty == true
        ? primaryProc!.assistantName!
        : (s.assistantSurgeon?.isNotEmpty == true ? s.assistantSurgeon! : 'None');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Header
        _buildCardContainer(
          isDark: isDark,
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: surgeonAccent.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(LucideIcons.fileText, color: surgeonAccent, size: 24),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          primaryProc?.procedureName ?? s.procedureName,
                          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                        ),
                        if (s.isDamageControl) ...[
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: Colors.red.withValues(alpha: 0.15),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: const Text(
                              'DAMAGE CONTROL SURGERY (DCS)',
                              style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.red),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Surgeon: $leadSurgeon • Assistant: $assistant',
                      style: TextStyle(fontSize: 12, color: isDark ? Colors.grey[400] : Colors.grey[600]),
                    ),
                  ],
                ),
              ),
              OutlinedButton.icon(
                onPressed: !_canWrite(AppPermissions.editOperativeNote) ? null : () {
                  AddProcedureModalDialog.show(
                    context,
                    surgeryId: s.id,
                    patientId: s.patientId,
                    encounterId: s.encounterId,
                    defaultSurgeon: s.surgeonName,
                  );
                },
                icon: const Icon(LucideIcons.plus, size: 15),
                label: const Text('Add Procedure'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: surgeonAccent,
                  side: const BorderSide(color: surgeonAccent),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                ),
              ),
              const SizedBox(width: 8),
              ElevatedButton.icon(
                onPressed: !_canWrite(AppPermissions.editOperativeNote) ? null : () {
                  OperativeReportFormDialog.show(
                    context,
                    primaryProcedure: primaryProc,
                    surgery: s,
                    surgeryId: s.id,
                    patientId: s.patientId,
                    encounterId: s.encounterId,
                  );
                },
                icon: const Icon(LucideIcons.edit3, size: 15),
                label: const Text('Edit Operative Report'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: surgeonAccent,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // Procedures List
        if (procs.isNotEmpty) ...[
          _buildCardContainer(
            isDark: isDark,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildSectionHeader(
                  title: 'Logged Surgical Procedures (${procs.length})',
                  icon: LucideIcons.scissors,
                  color: surgeonAccent,
                ),
                const Divider(height: 20),
                for (final p in procs)
                  Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: p.isPrimary ? surgeonAccent.withValues(alpha: 0.5) : (isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
                      ),
                    ),
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: p.isPrimary ? surgeonAccent.withValues(alpha: 0.15) : Colors.grey.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            p.isPrimary ? 'PRIMARY' : 'SECONDARY',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                              color: p.isPrimary ? surgeonAccent : Colors.grey,
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(p.procedureName, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                              Text(
                                '${p.anatomicalRegion.label} • Laterality: ${p.laterality.label} • Surgeon: ${p.surgeonName ?? s.surgeonName}',
                                style: TextStyle(fontSize: 12, color: isDark ? Colors.grey[400] : Colors.grey[600]),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 16),
        ],

        // Diagnoses & Findings
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: _buildCardContainer(
                isDark: isDark,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _buildSectionHeader(
                      title: 'Pre & Post-Operative Diagnoses',
                      icon: LucideIcons.stethoscope,
                      color: surgeonAccent,
                    ),
                    const Divider(height: 20),
                    _buildDataRow('Pre-op Diagnosis', primaryProc?.preOpDiagnosis ?? s.preOpDiagnosis ?? 'Not stated', isDark),
                    _buildDataRow('Post-op Diagnosis', primaryProc?.postOpDiagnosis ?? s.postOpDiagnosis ?? 'Not stated', isDark),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: _buildCardContainer(
                isDark: isDark,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _buildSectionHeader(
                      title: 'Intraoperative Findings',
                      icon: LucideIcons.eye,
                      color: surgeonAccent,
                    ),
                    const Divider(height: 20),
                    Text(
                      primaryProc?.findings?.isNotEmpty == true
                          ? primaryProc!.findings!
                          : (s.findings?.isNotEmpty == true ? s.findings! : 'No findings documented.'),
                      style: const TextStyle(fontSize: 13, height: 1.4),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),

        // Operative Technique & Description
        _buildCardContainer(
          isDark: isDark,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildSectionHeader(
                title: 'Operative Technique & Procedure Description',
                icon: LucideIcons.fileCode2,
                color: surgeonAccent,
              ),
              const Divider(height: 20),
              Text(
                primaryProc?.procedureDescription?.isNotEmpty == true
                    ? primaryProc!.procedureDescription!
                    : (s.procedureDescription?.isNotEmpty == true
                        ? s.procedureDescription!
                        : 'No detailed operative description recorded.'),
                style: const TextStyle(fontSize: 13, height: 1.5),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // Post-Op Plan & Orders
        _buildCardContainer(
          isDark: isDark,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildSectionHeader(
                title: 'Post-operative Plan, Orders & Drain Management',
                icon: LucideIcons.clipboardList,
                color: surgeonAccent,
              ),
              const Divider(height: 20),
              Text(
                primaryProc?.postOpPlan?.isNotEmpty == true
                    ? primaryProc!.postOpPlan!
                    : (s.postOpPlan?.isNotEmpty == true
                        ? s.postOpPlan!
                        : 'Routine surgical post-operative monitoring and pain control.'),
                style: const TextStyle(fontSize: 13, height: 1.5),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // TAB 4: PERIOPERATIVE NURSING
  // ---------------------------------------------------------------------------

  Widget _buildNursingTab(BuildContext context, bool isDark, SurgeryActionOrder s) {
    final nurse = _surgeryCtrl.nurseRecordFor(s.id);
    final hasData = nurse != null &&
        (nurse.scrubNurseName?.isNotEmpty == true ||
            nurse.circulatingNurseName?.isNotEmpty == true ||
            nurse.nurseNotes?.isNotEmpty == true);

    if (!hasData) {
      return _buildEmptyStateCard(
        isDark: isDark,
        icon: LucideIcons.userCheck,
        accentColor: nursingAccent,
        title: 'No Perioperative Nursing Record Documented',
        description:
            'Document scrub and circulating nursing staff, patient positioning on the operating table, skin antisepsis prep solution, wound classification, and nursing intra-op notes.',
        actions: [
          ElevatedButton.icon(
            onPressed: !_canWrite(AppPermissions.editPerioperativeNursing) ? null : () {
              NursingRecordFormDialog.show(
                context,
                existingRecord: nurse,
                surgeryId: s.id,
                patientId: s.patientId,
                encounterId: s.encounterId,
              );
            },
            icon: const Icon(LucideIcons.plus, size: 16),
            label: const Text('Document Nursing Record'),
            style: ElevatedButton.styleFrom(
              backgroundColor: nursingAccent,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            ),
          ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Header
        _buildCardContainer(
          isDark: isDark,
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: nursingAccent.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(LucideIcons.userCheck, color: nursingAccent, size: 24),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Perioperative Nursing Setup & Staffing',
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Scrub: ${nurse.scrubNurseName ?? "Unassigned"} • Circulating: ${nurse.circulatingNurseName ?? "Unassigned"}',
                      style: TextStyle(fontSize: 12, color: isDark ? Colors.grey[400] : Colors.grey[600]),
                    ),
                    _buildAuditLine(
                      createdBy: nurse.createdBy,
                      updatedBy: nurse.updatedBy,
                      updatedAt: nurse.updatedAt,
                      isDark: isDark,
                    ),
                  ],
                ),
              ),
              ElevatedButton.icon(
                onPressed: !_canWrite(AppPermissions.editPerioperativeNursing) ? null : () {
                  NursingRecordFormDialog.show(
                    context,
                    existingRecord: nurse,
                    surgeryId: s.id,
                    patientId: s.patientId,
                    encounterId: s.encounterId,
                  );
                },
                icon: const Icon(LucideIcons.edit3, size: 15),
                label: const Text('Edit Nursing Record'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: nursingAccent,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // Staffing & Setup Grid
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Staffing
            Expanded(
              child: _buildCardContainer(
                isDark: isDark,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _buildSectionHeader(
                      title: 'Operating Room Nursing Personnel',
                      icon: LucideIcons.users,
                      color: nursingAccent,
                    ),
                    const Divider(height: 20),
                    _buildDataRow('Scrub Nurse', nurse.scrubNurseName ?? 'Unassigned', isDark),
                    _buildDataRow('Circulating Nurse', nurse.circulatingNurseName ?? 'Unassigned', isDark),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 14),

            // Setup & Safety
            Expanded(
              child: _buildCardContainer(
                isDark: isDark,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _buildSectionHeader(
                      title: 'Patient Setup & Antisepsis',
                      icon: LucideIcons.shieldAlert,
                      color: nursingAccent,
                    ),
                    const Divider(height: 20),
                    _buildDataRow('Patient Position', nurse.patientPosition, isDark),
                    _buildDataRow('Skin Prep Solution', nurse.skinPrepSolution, isDark),
                    _buildDataRow('Wound Classification', nurse.woundClassification, isDark),
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),

        // Nursing Notes
        _buildCardContainer(
          isDark: isDark,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildSectionHeader(
                title: 'Perioperative Nursing Care & Intra-Op Notes',
                icon: LucideIcons.clipboardCheck,
                color: nursingAccent,
              ),
              const Divider(height: 20),
              Text(
                nurse.nurseNotes?.isNotEmpty == true
                    ? nurse.nurseNotes!
                    : 'No specific nursing notes recorded for this procedure.',
                style: const TextStyle(fontSize: 13, height: 1.4),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // TAB 5: NURSING COUNT
  // ---------------------------------------------------------------------------

  Widget _buildNursingCountTab(BuildContext context, bool isDark, SurgeryActionOrder s) {
    final nurse = _surgeryCtrl.nurseRecordFor(s.id);
    final counts = nurse?.countsData ?? [];

    if (counts.isEmpty) {
      return _buildEmptyStateCard(
        isDark: isDark,
        icon: LucideIcons.table,
        accentColor: countsAccent,
        title: 'No Surgical Counts Documented',
        description:
            'Reconcile surgical sponges, sharps, needles, instruments, and miscellaneous items before skin incision and after closure to prevent retained foreign objects.',
        actions: [
          ElevatedButton.icon(
            onPressed: !_canWrite(AppPermissions.editPerioperativeNursing) ? null : () => _initializeStandardCounts(s),
            icon: const Icon(LucideIcons.listPlus, size: 16),
            label: const Text('Initialize Standard Counts (5 Trays)'),
            style: ElevatedButton.styleFrom(
              backgroundColor: countsAccent,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            ),
          ),
          const SizedBox(width: 10),
          OutlinedButton.icon(
            onPressed: !_canWrite(AppPermissions.editPerioperativeNursing) ? null : () {
              AddCountItemModalDialog.show(
                context,
                onAdd: (item) => _addCountItem(s, item),
              );
            },
            icon: const Icon(LucideIcons.plus, size: 16),
            label: const Text('Add Custom Item'),
            style: OutlinedButton.styleFrom(
              foregroundColor: countsAccent,
              side: const BorderSide(color: countsAccent),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            ),
          ),
        ],
      );
    }

    final allCorrect = nurse?.countsReconciled == true;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Top Banner
        _buildCardContainer(
          isDark: isDark,
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: countsAccent.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(LucideIcons.table, color: countsAccent, size: 24),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Text(
                          'Surgical Counts Reconciliation',
                          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(width: 10),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: allCorrect
                                ? const Color(0xFF10B981).withValues(alpha: 0.15)
                                : const Color(0xFFEF4444).withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            allCorrect ? 'ALL COUNTS VERIFIED CORRECT' : 'COUNT DISCREPANCY DETECTED',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              color: allCorrect ? const Color(0xFF10B981) : const Color(0xFFEF4444),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${counts.length} surgical count items tracked across scrub nurse & circulating nurse.',
                      style: TextStyle(fontSize: 12, color: isDark ? Colors.grey[400] : Colors.grey[600]),
                    ),
                  ],
                ),
              ),
              OutlinedButton.icon(
                onPressed: !_canWrite(AppPermissions.editPerioperativeNursing) ? null : () {
                  CountsDiscrepancyDialog.show(
                    context,
                    initialNote: nurse?.countsDiscrepancyNote ?? '',
                    onSave: (note) => _saveDiscrepancyNote(s, note),
                  );
                },
                icon: const Icon(LucideIcons.alertTriangle, size: 15),
                label: const Text('Discrepancy Note'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.orange,
                  side: const BorderSide(color: Colors.orange),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                ),
              ),
              const SizedBox(width: 8),
              ElevatedButton.icon(
                onPressed: !_canWrite(AppPermissions.editPerioperativeNursing) ? null : () {
                  AddCountItemModalDialog.show(
                    context,
                    onAdd: (item) => _addCountItem(s, item),
                  );
                },
                icon: const Icon(LucideIcons.plus, size: 15),
                label: const Text('Add Count Item'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: countsAccent,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // Discrepancy Note Banner if present
        if (nurse?.countsDiscrepancyNote?.isNotEmpty == true) ...[
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.orange.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Colors.orange.withValues(alpha: 0.4)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(LucideIcons.alertTriangle, color: Colors.orange, size: 20),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Count Discrepancy Incident & Resolution Note:',
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Colors.orange),
                      ),
                      const SizedBox(height: 4),
                      Text(nurse!.countsDiscrepancyNote!, style: const TextStyle(fontSize: 13)),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
        ],

        // Counts Reconciliation Table
        _buildCardContainer(
          isDark: isDark,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: DataTable(
                  columnSpacing: 24,
                  columns: const [
                    DataColumn(label: Text('Item Category', style: TextStyle(fontWeight: FontWeight.bold))),
                    DataColumn(label: Text('Initial', style: TextStyle(fontWeight: FontWeight.bold))),
                    DataColumn(label: Text('Added', style: TextStyle(fontWeight: FontWeight.bold))),
                    DataColumn(label: Text('Final Count', style: TextStyle(fontWeight: FontWeight.bold))),
                    DataColumn(label: Text('Verified Status', style: TextStyle(fontWeight: FontWeight.bold))),
                    DataColumn(label: Text('Actions', style: TextStyle(fontWeight: FontWeight.bold))),
                  ],
                  rows: [
                    for (int i = 0; i < counts.length; i++)
                      DataRow(
                        cells: [
                          DataCell(Text(counts[i].itemName, style: const TextStyle(fontWeight: FontWeight.w600))),
                          DataCell(Text('${counts[i].initialCount}')),
                          DataCell(Text('${counts[i].addedCount}')),
                          DataCell(Text('${counts[i].finalCount}')),
                          DataCell(
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: counts[i].reconciles
                                    ? const Color(0xFF10B981).withValues(alpha: 0.15)
                                    : const Color(0xFFEF4444).withValues(alpha: 0.15),
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(
                                counts[i].reconciles
                                    ? '✓ CORRECT'
                                    : '✕ DISCREPANCY',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                  color: counts[i].reconciles
                                      ? const Color(0xFF10B981)
                                      : const Color(0xFFEF4444),
                                ),
                              ),
                            ),
                          ),
                          DataCell(
                            IconButton(
                              icon: const Icon(LucideIcons.edit3, size: 16),
                              tooltip: 'Edit Count Item',
                              onPressed: !_canWrite(AppPermissions.editPerioperativeNursing) ? null : () {
                                EditCountItemModalDialog.show(
                                  context,
                                  item: counts[i],
                                  onSave: (updated) => _updateCountItem(s, i, updated),
                                  onDelete: () => _deleteCountItem(s, i),
                                );
                              },
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // Count Item Operations
  //
  // Every write starts from the existing record (or a seed) and goes through
  // copyWith / withCounts. Rebuilding the record field-by-field here used to
  // reset drains, specimens, dressing, catheter, pad site and nurse ids
  // whenever anyone touched the count sheet.

  PerioperativeNurseRecord _nurseRecordFor(SurgeryActionOrder s) =>
      _surgeryCtrl.nurseRecordFor(s.id) ??
      PerioperativeNurseRecord.seed(
        surgeryId: s.id,
        patientId: s.patientId,
        encounterId: s.encounterId,
      );

  Future<void> _initializeStandardCounts(SurgeryActionOrder s) async {
    final record = _nurseRecordFor(s);
    final saved = await _surgeryCtrl.saveNurseRecord(
      record.withCounts(PerioperativeNurseRecord.standardInitialCounts),
    );
    // The controller has already said why if this failed; do not follow a
    // refusal with a success message.
    if (!saved) return;
    AppToast.snackbar(
      'Counts Initialized',
      'Standard surgical trays added for reconciliation.',
      backgroundColor: countsAccent.withValues(alpha: 0.9),
      colorText: Colors.white,
      snackPosition: SnackPosition.BOTTOM,
    );
  }

  Future<void> _addCountItem(SurgeryActionOrder s, SurgicalCountItem item) async {
    final record = _nurseRecordFor(s);
    await _surgeryCtrl.saveNurseRecord(
      record.withCounts([...record.countsData, item]),
    );
  }

  Future<void> _updateCountItem(
    SurgeryActionOrder s,
    int index,
    SurgicalCountItem item,
  ) async {
    final record = _nurseRecordFor(s);
    if (index < 0 || index >= record.countsData.length) return;
    final counts = List<SurgicalCountItem>.from(record.countsData);
    counts[index] = item;
    await _surgeryCtrl.saveNurseRecord(record.withCounts(counts));
  }

  Future<void> _deleteCountItem(SurgeryActionOrder s, int index) async {
    final record = _nurseRecordFor(s);
    if (index < 0 || index >= record.countsData.length) return;
    final counts = List<SurgicalCountItem>.from(record.countsData);
    counts.removeAt(index);
    await _surgeryCtrl.saveNurseRecord(record.withCounts(counts));
  }

  Future<void> _saveDiscrepancyNote(SurgeryActionOrder s, String note) async {
    final record = _nurseRecordFor(s);
    await _surgeryCtrl.saveNurseRecord(
      record.copyWith(countsDiscrepancyNote: note, updatedAt: DateTime.now()),
    );
  }

  // ---------------------------------------------------------------------------
  // TAB 6: PACU RECOVERY
  // ---------------------------------------------------------------------------

  Widget _buildPacuRecoveryTab(BuildContext context, bool isDark, SurgeryActionOrder s) {
    final pacu = _surgeryCtrl.pacuRecordFor(s.id);

    if (pacu == null) {
      return _buildEmptyStateCard(
        isDark: isDark,
        icon: LucideIcons.heartPulse,
        accentColor: pacuAccent,
        title: 'No PACU Recovery Record Documented',
        description:
            'Assess post-anesthesia recovery using Aldrete scoring (activity, respiration, circulation, consciousness, O₂ saturation), pain score, destination, and discharge criteria.',
        actions: [
          ElevatedButton.icon(
            onPressed: !_canWrite(AppPermissions.managePacu) ? null : () {
              QuickAldreteModalDialog.show(
                context,
                existingRecord: pacu,
                surgeryId: s.id,
                patientId: s.patientId,
                encounterId: s.encounterId,
              );
            },
            icon: const Icon(LucideIcons.heartPulse, size: 16),
            label: const Text('Record PACU Assessment'),
            style: ElevatedButton.styleFrom(
              backgroundColor: pacuAccent,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            ),
          ),
        ],
      );
    }

    final aldrete = pacu.aldreteDetails;
    final total = aldrete.totalScore;
    final isDischargeReady = aldrete.isDischargeReady;
    final isDischarged = pacu.dischargeTime != null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Header Banner
        _buildCardContainer(
          isDark: isDark,
          child: Row(
            children: [
              Container(
                width: 60,
                height: 60,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: (isDischargeReady ? const Color(0xFF10B981) : pacuAccent).withValues(alpha: 0.15),
                  border: Border.all(
                    color: isDischargeReady ? const Color(0xFF10B981) : pacuAccent,
                    width: 2.5,
                  ),
                ),
                child: Center(
                  child: Text(
                    '$total/10',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: isDischargeReady ? const Color(0xFF10B981) : pacuAccent,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Text(
                          'Post-Anesthesia Care Unit (PACU) Recovery',
                          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(width: 10),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: (isDischargeReady ? const Color(0xFF10B981) : pacuAccent).withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            isDischargeReady ? 'READY FOR WARD DISCHARGE (≥9)' : 'IN PACU MONITORING',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              color: isDischargeReady ? const Color(0xFF10B981) : pacuAccent,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Nurse: ${pacu.pacuNurseName ?? "Unassigned"} • Discharge Dest: ${pacu.dischargeDestination}',
                      style: TextStyle(fontSize: 12, color: isDark ? Colors.grey[400] : Colors.grey[600]),
                    ),
                    _buildAuditLine(
                      createdBy: pacu.createdBy,
                      updatedBy: pacu.updatedBy,
                      updatedAt: pacu.updatedAt,
                      isDark: isDark,
                    ),
                  ],
                ),
              ),
              OutlinedButton.icon(
                onPressed: !_canWrite(AppPermissions.managePacu) ? null : () {
                  QuickAldreteModalDialog.show(
                    context,
                    existingRecord: pacu,
                    surgeryId: s.id,
                    patientId: s.patientId,
                    encounterId: s.encounterId,
                  );
                },
                icon: const Icon(LucideIcons.edit3, size: 15),
                label: const Text('Edit PACU Assessment'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: pacuAccent,
                  side: const BorderSide(color: pacuAccent),
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                ),
              ),
              const SizedBox(width: 8),
              if (isDischarged)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    color: const Color(0xFF10B981).withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: const Color(0xFF10B981).withValues(alpha: 0.5),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(LucideIcons.checkCircle2,
                          size: 15, color: Color(0xFF10B981)),
                      const SizedBox(width: 6),
                      Text(
                        'Discharged ${DateFormat('dd MMM HH:mm').format(pacu.dischargeTime!)}',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF10B981),
                        ),
                      ),
                      const SizedBox(width: 6),
                      IconButton(
                        onPressed: !_canWrite(AppPermissions.managePacu)
                            ? null
                            : () => _undoPacuDischarge(context, pacu),
                        icon: const Icon(LucideIcons.undo2, size: 15),
                        tooltip: 'Undo discharge',
                        visualDensity: VisualDensity.compact,
                        color: const Color(0xFF10B981),
                      ),
                    ],
                  ),
                )
              else
                ElevatedButton.icon(
                  onPressed: !_canWrite(AppPermissions.managePacu) ? null : () => _confirmPacuDischarge(context, isDark, pacu),
                  icon: const Icon(LucideIcons.logOut, size: 15),
                  label: const Text('Record PACU Discharge'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: pacuAccent,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // Criteria scorecard & clinical details
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Left: Aldrete 5-parameter detailed criteria
            Expanded(
              flex: 5,
              child: _buildCardContainer(
                isDark: isDark,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _buildSectionHeader(
                      title: 'Aldrete Recovery Criteria Breakdown',
                      icon: LucideIcons.heartPulse,
                      color: pacuAccent,
                    ),
                    const Divider(height: 20),
                    _buildAldreteCriteriaTile('1. Motor Activity', aldrete.activity, [
                      'Moves 4 extremities voluntarily or on command (2)',
                      'Moves 2 extremities (1)',
                      'Unable to move extremities (0)',
                    ], isDark),
                    _buildAldreteCriteriaTile('2. Respiration', aldrete.respiration, [
                      'Deep breath and cough freely (2)',
                      'Dyspnea, shallow, or limited breathing (1)',
                      'Apneic / requires airway support (0)',
                    ], isDark),
                    _buildAldreteCriteriaTile('3. Circulation (Blood Pressure)', aldrete.circulation, [
                      'BP within ±20% of pre-anesthetic level (2)',
                      'BP ±20% to 49% of pre-anesthetic level (1)',
                      'BP ±50% of pre-anesthetic level (0)',
                    ], isDark),
                    _buildAldreteCriteriaTile('4. Consciousness', aldrete.consciousness, [
                      'Fully awake, alert and oriented (2)',
                      'Arousable on calling (1)',
                      'Unresponsive (0)',
                    ], isDark),
                    _buildAldreteCriteriaTile('5. Oxygen Saturation (SpO₂)', aldrete.o2Saturation, [
                      'Maintains SpO₂ >92% on room air (2)',
                      'Requires supplemental O₂ to maintain SpO₂ >90% (1)',
                      'SpO₂ <90% even with supplemental O₂ (0)',
                    ], isDark),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 14),

            // Right: Handover & Vitals
            Expanded(
              flex: 4,
              child: Column(
                children: [
                  _buildCardContainer(
                    isDark: isDark,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _buildSectionHeader(
                          title: 'PACU Handover & Discharge',
                          icon: LucideIcons.logOut,
                          color: pacuAccent,
                        ),
                        const Divider(height: 20),
                        _buildDataRow('PACU Nurse', pacu.pacuNurseName ?? 'Unassigned', isDark),
                        _buildDataRow('Destination', pacu.dischargeDestination, isDark),
                        _buildDataRow('NRS Pain Score', '${pacu.painScore} / 10', isDark),
                        _buildDataRow(
                          'Criteria Met (live)',
                          isDischargeReady
                              ? 'Yes (Score ≥9)'
                              : 'No (Requires Monitoring)',
                          isDark,
                        ),
                        _buildDataRow(
                          'Admitted to PACU',
                          pacu.admissionTime != null
                              ? DateFormat('dd MMM yyyy HH:mm')
                                  .format(pacu.admissionTime!)
                              : 'Not recorded',
                          isDark,
                        ),
                        _buildDataRow(
                          'Discharged from PACU',
                          isDischarged
                              ? '${DateFormat('dd MMM yyyy HH:mm').format(pacu.dischargeTime!)} '
                                  '(Aldrete ${pacu.dischargeAldreteScore}/10)'
                              : 'Still in PACU',
                          isDark,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  _buildCardContainer(
                    isDark: isDark,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _buildSectionHeader(
                          title: 'Recovery Timeline',
                          icon: LucideIcons.activity,
                          color: pacuAccent,
                        ),
                        const Divider(height: 20),
                        if (pacu.currentObservations.isEmpty)
                          Text(
                            'No assessments recorded yet. Each Aldrete '
                            'assessment is added here as its own entry.',
                            style: TextStyle(
                              fontSize: 12,
                              color: isDark ? Colors.grey[400] : Colors.grey[600],
                            ),
                          )
                        else
                          for (final o in pacu.currentObservations.reversed)
                            _buildObservationRow(context, pacu, o, isDark),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  _buildCardContainer(
                    isDark: isDark,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _buildSectionHeader(
                          title: 'PACU Recovery & Handover Notes',
                          icon: LucideIcons.fileText,
                          color: pacuAccent,
                        ),
                        const Divider(height: 20),
                        Text(
                          pacu.pacuClinicalNotes?.isNotEmpty == true
                              ? pacu.pacuClinicalNotes!
                              : 'No specific recovery notes recorded.',
                          style: const TextStyle(fontSize: 13, height: 1.4),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }

  /// Records the patient actually leaving PACU.
  ///
  /// Discharge is an event someone performs, not something the Aldrete score
  /// implies: the score is re-assessed repeatedly during recovery, so deriving
  /// the discharge stamp from it marked a patient who arrived already scoring
  /// 9 as discharged on arrival and moved the timestamp on every re-score.
  Future<void> _confirmPacuDischarge(
    BuildContext context,
    bool isDark,
    PacuRecoveryRecord pacu,
  ) async {
    final score = pacu.aldreteDetails;
    final meetsCriteria = score.isDischargeReady;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Record PACU Discharge'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Aldrete score ${score.totalScore}/10 will be recorded as the '
              'discharge score, with the discharge time set to now.',
              style: const TextStyle(fontSize: 13, height: 1.4),
            ),
            const SizedBox(height: 10),
            Text(
              'Destination: ${pacu.dischargeDestination}',
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
            if (!meetsCriteria) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFFEF4444).withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: const Color(0xFFEF4444).withValues(alpha: 0.4),
                  ),
                ),
                child: const Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(LucideIcons.alertTriangle,
                        size: 16, color: Color(0xFFEF4444)),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Discharge criteria are not met (score below 9). This '
                        'will be recorded as a discharge against criteria.',
                        style: TextStyle(fontSize: 12, height: 1.3),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: ElevatedButton.styleFrom(
              backgroundColor: meetsCriteria ? pacuAccent : const Color(0xFFEF4444),
              foregroundColor: Colors.white,
            ),
            child: const Text('Record Discharge'),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    await _surgeryCtrl.savePacuRecord(
      pacu.copyWith(
        dischargeTime: DateTime.now(),
        dischargeAldreteScore: score.totalScore,
        dischargeCriteriaMet: meetsCriteria,
        updatedAt: DateTime.now(),
      ),
    );
  }

  /// Withdraws a PACU discharge recorded in error.
  ///
  /// Discharge is a single explicit act, so a mis-click used to be permanent:
  /// copyWith cannot write null, and once the case completed the whole dossier
  /// locked. The discharge fields are cleared together — a discharge time
  /// without its score, or the reverse, is not a coherent record.
  Future<void> _undoPacuDischarge(
    BuildContext context,
    PacuRecoveryRecord pacu,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Undo PACU Discharge'),
        content: const Text(
          'This withdraws the recorded discharge and returns the patient to '
          'PACU. The Aldrete assessment itself is kept.',
          style: TextStyle(fontSize: 13, height: 1.4),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: ElevatedButton.styleFrom(
              backgroundColor: pacuAccent,
              foregroundColor: Colors.white,
            ),
            child: const Text('Undo Discharge'),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    await _surgeryCtrl.savePacuRecord(
      pacu.copyWith(
        clearDischargeTime: true,
        dischargeAldreteScore: 0,
        dischargeCriteriaMet: false,
        updatedAt: DateTime.now(),
      ),
    );
  }

  Widget _buildObservationRow(
    BuildContext context,
    PacuRecoveryRecord pacu,
    PacuObservation o,
    bool isDark,
  ) {
    final score = o.aldrete.totalScore;
    final ready = o.aldrete.isDischargeReady;
    final flags = [
      if (o.nauseaVomiting) 'N/V',
      if (o.shivering) 'shivering',
    ].join(', ');
    // Superseded versions of this assessment, oldest first, excluding the one
    // on the chart now.
    final superseded = pacu
        .versionsOf(o.observationId)
        .where((v) => v.version < o.version)
        .toList();

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: (ready ? const Color(0xFF10B981) : pacuAccent)
                  .withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              '$score/10',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: ready ? const Color(0xFF10B981) : pacuAccent,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      DateFormat('dd MMM HH:mm').format(o.recordedAt),
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (superseded.isNotEmpty) ...[
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 1,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF59E0B)
                              .withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          'AMENDED (v${o.version})',
                          style: const TextStyle(
                            fontSize: 9,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFFF59E0B),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                Text(
                  'Pain ${o.painScore}/10 • ${o.oxygenTherapy}'
                  '${flags.isEmpty ? '' : ' • $flags'} • ${o.recordedBy}',
                  style: TextStyle(
                    fontSize: 11,
                    color: isDark ? Colors.grey[400] : Colors.grey[600],
                  ),
                ),
                // The trail: what this entry replaced, and why.
                for (final old in superseded)
                  Padding(
                    padding: const EdgeInsets.only(top: 3, left: 2),
                    child: Text(
                      'v${old.version}: Aldrete ${old.aldrete.totalScore}/10, '
                      'pain ${old.painScore}/10 — superseded'
                      '${old.recordedBy == 'System' ? '' : ' (entered by ${old.recordedBy})'}'
                      '. ${o.amendmentReason ?? ''}',
                      style: TextStyle(
                        fontSize: 10,
                        fontStyle: FontStyle.italic,
                        color: isDark ? Colors.grey[500] : Colors.grey[600],
                      ),
                    ),
                  ),
              ],
            ),
          ),
          IconButton(
            onPressed: !_canWrite(AppPermissions.managePacu)
                ? null
                : () => QuickAldreteModalDialog.show(
                    context,
                    existingRecord: pacu,
                    surgeryId: pacu.surgeryId,
                    patientId: pacu.patientId,
                    encounterId: pacu.encounterId,
                    amending: o,
                  ),
            icon: const Icon(LucideIcons.edit3, size: 14),
            tooltip: 'Amend this assessment',
            visualDensity: VisualDensity.compact,
          ),
        ],
      ),
    );
  }

  Widget _buildAldreteCriteriaTile(String title, int score, List<String> descriptions, bool isDark) {
    final selectedDesc = score >= 0 && score <= 2 ? descriptions[2 - score] : '';
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: (score == 2 ? const Color(0xFF10B981) : score == 1 ? Colors.orange : Colors.red).withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              '$score pts',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: score == 2 ? const Color(0xFF10B981) : score == 1 ? Colors.orange : Colors.red,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                Text(selectedDesc, style: TextStyle(fontSize: 12, color: isDark ? Colors.grey[400] : Colors.grey[600])),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // REUSABLE PRESENTATION & EMPTY STATE WIDGETS
  // ---------------------------------------------------------------------------

  Widget _buildEmptyStateCard({
    required bool isDark,
    required IconData icon,
    required Color accentColor,
    required String title,
    required String description,
    required List<Widget> actions,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 48),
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
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: accentColor.withValues(alpha: 0.12),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, color: accentColor, size: 40),
          ),
          const SizedBox(height: 20),
          Text(
            title,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 8),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 580),
            child: Text(
              description,
              style: TextStyle(
                fontSize: 13,
                color: isDark ? Colors.grey[400] : Colors.grey[600],
                height: 1.5,
              ),
              textAlign: TextAlign.center,
            ),
          ),
          const SizedBox(height: 24),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: actions,
          ),
        ],
      ),
    );
  }

  Widget _buildCardContainer({
    required bool isDark,
    required Widget child,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.04),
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
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Row(
          children: [
            Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Icon(icon, color: color, size: 16),
            ),
            const SizedBox(width: 10),
            Text(
              title,
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
        ?trailing,
      ],
    );
  }

  Widget _buildDataRow(String label, String value, bool isDark) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 140,
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12,
                color: isDark ? Colors.grey[400] : Colors.grey[600],
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMetricBox(String label, String value, bool isDark, {bool isAlert = false, bool isHighlight = false}) {
    Color? bgColor;
    Color? textColor;
    if (isAlert) {
      bgColor = Colors.red.withValues(alpha: 0.12);
      textColor = Colors.red;
    } else if (isHighlight) {
      bgColor = anesthesiaAccent.withValues(alpha: 0.12);
      textColor = anesthesiaAccent;
    } else {
      bgColor = isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC);
      textColor = isDark ? Colors.white : const Color(0xFF0F172A);
    }

    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: bgColor,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: isAlert
                ? Colors.red.withValues(alpha: 0.3)
                : isHighlight
                    ? anesthesiaAccent.withValues(alpha: 0.3)
                    : (isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: TextStyle(fontSize: 11, color: isDark ? Colors.grey[400] : Colors.grey[600]),
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 2),
            Text(
              value,
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: textColor),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildInfoChip({
    required IconData icon,
    required String label,
    required Color color,
  }) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 13, color: color),
        const SizedBox(width: 4),
        Text(
          label,
          style: TextStyle(
            fontSize: 12,
            color: color,
            fontWeight: FontWeight.w500,
          ),
        ),
      ],
    );
  }

  Widget _buildStatusBadge(String status) {
    Color color;
    switch (status.toLowerCase()) {
      case 'in_progress':
      case 'inprogress':
        color = const Color(0xFF10B981);
      case 'completed':
        color = const Color(0xFF059669);
      case 'cancelled':
        color = const Color(0xFFEF4444);
      case 'scheduled':
        color = const Color(0xFF3B82F6);
      default:
        color = const Color(0xFFF59E0B);
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Text(
        status.replaceAll('_', ' ').toUpperCase(),
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.bold,
          color: color,
        ),
      ),
    );
  }
}

/// A row in a WHO phase summary card.
///
/// Steps and risks are different things and must not look alike: a ticked step
/// is work done, a ticked risk is a hazard present. Rendering both as a green
/// check made "no known allergy" read as an unperformed check, and "equipment
/// failed" read as an achievement.
class _ChecklistItem {
  final String label;
  final bool isChecked;
  final bool isRisk;

  /// Shown in place of [label] when a risk is answered "no".
  final String? clearedLabel;

  /// The plan or explanation captured alongside a flagged risk.
  final String? detail;

  const _ChecklistItem(this.label, this.isChecked)
      : isRisk = false,
        clearedLabel = null,
        detail = null;

  /// A yes/no hazard question. [flagged] true means the hazard is present.
  const _ChecklistItem.risk({
    required String present,
    required String absent,
    required bool flagged,
    this.detail,
  })  : label = present,
        clearedLabel = absent,
        isChecked = flagged,
        isRisk = true;
}
