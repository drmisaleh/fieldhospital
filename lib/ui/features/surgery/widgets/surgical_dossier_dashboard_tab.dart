import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/models/app_permissions.dart';
import '../../../../data/models/clinical_action_models.dart';
import '../../../../data/models/consent.dart';
import '../../../../data/models/patient.dart';
import '../../../../data/models/surgical_dossier_models.dart';
import 'surgical_dossier_module_editors.dart';

class SurgicalDossierDashboardTab extends StatelessWidget {
  final SurgeryActionOrder surgery;
  final Patient? patient;
  final WhoSurgicalChecklist? whoChecklist;
  final SurgicalAnesthesiaRecord? anesthesiaRecord;
  final List<SurgicalProcedure> procedures;
  final PerioperativeNurseRecord? nurseRecord;
  final PacuRecoveryRecord? pacuRecord;

  /// Where the case stands for consent, read from its record.
  final ConsentStanding? consent;
  final ValueChanged<int> onNavigateToTab;
  final VoidCallback onRefresh;

  const SurgicalDossierDashboardTab({
    super.key,
    required this.surgery,
    this.patient,
    this.whoChecklist,
    this.anesthesiaRecord,
    this.procedures = const [],
    this.nurseRecord,
    this.pacuRecord,
    this.consent,
    required this.onNavigateToTab,
    required this.onRefresh,
    required this.canWrite,
  });

  /// The case's consent in a word or two, for the sign-in summary.
  static String consentLabel(ConsentStanding? standing) {
    if (standing == null) return 'Not known';
    return switch (standing.coverage) {
      ConsentCoverage.given => 'Given (${standing.record?.reference})',
      ConsentCoverage.emergency =>
        standing.record?.awaitsCosign ?? false
            ? 'Emergency override, unconfirmed'
            : 'Emergency override, confirmed',
      ConsentCoverage.refused => 'Refused',
      ConsentCoverage.withdrawn => 'Withdrawn',
      ConsentCoverage.none => 'None recorded',
    };
  }

  /// Whether the current user may write to the module owning [permission] on
  /// this case. Supplied by the dossier, which owns both the closed-case lock
  /// and the per-module permission check.
  final bool Function(String permission) canWrite;

  // Discipline Brand Colors
  static const Color otAccent = Color(0xFF06B6D4); // Cyan / OT Teal
  static const Color anesthesiaAccent = Color(0xFF8B5CF6); // Purple
  static const Color surgeonAccent = Color(0xFF3B82F6); // Blue
  static const Color nursingAccent = Color(0xFF10B981); // Emerald
  static const Color pacuAccent = Color(0xFFF59E0B); // Amber / Warm Orange

  // Module completion counters
  int get completedModulesCount {
    int count = 0;
    if (whoChecklist?.isFullyComplete == true) count++;
    if (anesthesiaRecord != null) count++;
    if (procedures.isNotEmpty || surgery.operativeReport != null) count++;
    if (nurseRecord?.countsReconciled == true) count++;
    if (pacuRecord?.dischargeCriteriaMet == true) count++;
    return count;
  }

  double get dossierCompletionPercent => completedModulesCount / 5.0;

  /// "Sign In: Dr Adeyemi · Time Out: N. Haddad", listing only phases that
  /// have actually been attested.
  static String _phaseSignatures(WhoSurgicalChecklist who) {
    final parts = <String>[
      if (who.signInBy != null) 'Sign In: ${who.signInBy}',
      if (who.timeOutBy != null) 'Time Out: ${who.timeOutBy}',
      if (who.signOutBy != null) 'Sign Out: ${who.signOutBy}',
    ];
    return parts.isEmpty ? 'No phase attested yet' : parts.join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1400),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // 1. EXECUTIVE DOSSIER COMPLETION & STATUS BANNER
              _buildExecutiveSummaryBanner(context, isDark),
              const SizedBox(height: 16),

              // 2. TOP METRIC KPI CARDS (5 Perio-Operative Pillars)
              _buildMetricCardsRow(context, isDark),
              const SizedBox(height: 20),

              // 3. MODULAR DISCIPLINE CARDS (Responsive Grid)
              LayoutBuilder(
                builder: (context, constraints) {
                  final isWide = constraints.maxWidth > 960;
                  if (isWide) {
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Left Column: WHO Safety & Anesthesia Records
                        Expanded(
                          flex: 5,
                          child: Column(
                            children: [
                              _buildWhoChecklistModuleCard(context, isDark),
                              const SizedBox(height: 16),
                              _buildAnesthesiaModuleCard(context, isDark),
                            ],
                          ),
                        ),
                        const SizedBox(width: 16),
                        // Right Column: Operative Report, Nursing & Counts, PACU Recovery
                        Expanded(
                          flex: 6,
                          child: Column(
                            children: [
                              _buildOperativeReportModuleCard(context, isDark),
                              const SizedBox(height: 16),
                              _buildNursingCountsModuleCard(context, isDark),
                              const SizedBox(height: 16),
                              _buildPacuRecoveryModuleCard(context, isDark),
                            ],
                          ),
                        ),
                      ],
                    );
                  }

                  // Single Column on smaller screens
                  return Column(
                    children: [
                      _buildWhoChecklistModuleCard(context, isDark),
                      const SizedBox(height: 16),
                      _buildAnesthesiaModuleCard(context, isDark),
                      const SizedBox(height: 16),
                      _buildOperativeReportModuleCard(context, isDark),
                      const SizedBox(height: 16),
                      _buildNursingCountsModuleCard(context, isDark),
                      const SizedBox(height: 16),
                      _buildPacuRecoveryModuleCard(context, isDark),
                    ],
                  );
                },
              ),
              const SizedBox(height: 32),
            ],
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // 1. EXECUTIVE SUMMARY BANNER
  // ---------------------------------------------------------------------------

  Widget _buildExecutiveSummaryBanner(BuildContext context, bool isDark) {
    final pct = (dossierCompletionPercent * 100).toInt();

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.25 : 0.04),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: otAccent.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(LucideIcons.layoutDashboard, color: otAccent, size: 22),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Text(
                          'Perioperative Case Dossier Dashboard',
                          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(width: 10),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: pct == 100
                                ? const Color(0xFF10B981).withValues(alpha: 0.15)
                                : otAccent.withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            '$pct% DOCUMENTED',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              color: pct == 100 ? const Color(0xFF10B981) : otAccent,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      'Modular perioperative documentation: WHO Checklist, Anesthesia, Surgeon Report, Nursing Counts, and PACU Recovery. All records save independently.',
                      style: TextStyle(
                        fontSize: 12,
                        color: isDark ? Colors.grey[400] : Colors.grey[600],
                      ),
                    ),
                  ],
                ),
              ),
              // Dossier completion pill
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF1F5F9),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      pct == 100 ? LucideIcons.checkCheck : LucideIcons.fileClock,
                      size: 16,
                      color: pct == 100 ? const Color(0xFF10B981) : otAccent,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '$completedModulesCount of 5 Modules Complete',
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          // Progress bar
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: LinearProgressIndicator(
              value: dossierCompletionPercent,
              minHeight: 8,
              backgroundColor: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
              valueColor: AlwaysStoppedAnimation<Color>(
                pct == 100
                    ? const Color(0xFF10B981)
                    : pct >= 60
                        ? otAccent
                        : const Color(0xFFF59E0B),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // 2. TOP METRIC KPI ROW (5 Perio-Operative Pillars)
  // ---------------------------------------------------------------------------

  Widget _buildMetricCardsRow(BuildContext context, bool isDark) {
    // 1. WHO Safety
    final whoDoneCount = (whoChecklist?.signInCompleted == true ? 1 : 0) +
        (whoChecklist?.timeOutCompleted == true ? 1 : 0) +
        (whoChecklist?.signOutCompleted == true ? 1 : 0);

    // 2. Anesthesia & Fluids
    final netFluid = anesthesiaRecord?.netFluidBalanceMl ?? 0;

    // 3. Operative Procedures
    final procCount = procedures.isNotEmpty ? procedures.length : (surgery.procedureName.isNotEmpty ? 1 : 0);

    // 4. Nursing Counts. An undocumented count sheet is neither correct nor a
    // discrepancy — reporting it as either one misleads the team.
    final itemsCount = nurseRecord?.countsData.length ?? 0;
    final countsDocumented = itemsCount > 0;
    final countsCorrect = nurseRecord?.countsReconciled == true;

    // 5. PACU Aldrete
    // The live assessment; dischargeAldreteScore is only stamped at discharge.
    final aldreteScore = pacuRecord?.aldreteDetails.totalScore ?? 0;
    final isDischargeReady =
        pacuRecord?.aldreteDetails.isDischargeReady == true;

    return LayoutBuilder(
      builder: (context, constraints) {
        final cardWidth = constraints.maxWidth > 1200
            ? (constraints.maxWidth - (12 * 5)) / 6
            : constraints.maxWidth > 800
                ? (constraints.maxWidth - (12 * 2)) / 3
                : constraints.maxWidth > 550
                    ? (constraints.maxWidth - 12) / 2
                    : double.infinity;

        return Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            // KPI 1: WHO Safety
            _buildKpiCard(
              title: 'WHO Checklist',
              value: '$whoDoneCount / 3 Phases',
              subtitle: whoDoneCount == 3 ? 'Fully Completed' : 'Sign In / Time Out / Sign Out',
              icon: LucideIcons.shieldCheck,
              accentColor: otAccent,
              badgeText: whoDoneCount == 3 ? 'VERIFIED' : 'PENDING',
              badgeColor: whoDoneCount == 3 ? const Color(0xFF10B981) : const Color(0xFFF59E0B),
              isDark: isDark,
              width: cardWidth,
              onTap: () => onNavigateToTab(1),
            ),

            // KPI 2: Anesthesia & Fluids
            _buildKpiCard(
              title: 'Anesthesia & Fluids',
              value: anesthesiaRecord != null ? anesthesiaRecord!.effectiveAsaDisplay : 'ASA Not Logged',
              subtitle: anesthesiaRecord != null
                  ? 'Net Fluid: ${netFluid >= 0 ? "+$netFluid" : "$netFluid"} mL'
                  : 'Pre-op assessment pending',
              icon: LucideIcons.syringe,
              accentColor: anesthesiaAccent,
              badgeText: anesthesiaRecord != null ? 'LOGGED' : 'PENDING',
              badgeColor: anesthesiaRecord != null ? anesthesiaAccent : Colors.grey,
              isDark: isDark,
              width: cardWidth,
              onTap: () => onNavigateToTab(2),
            ),

            // KPI 3: Operative Report
            _buildKpiCard(
              title: 'Procedures & Op Note',
              value: '$procCount Procedure${procCount == 1 ? "" : "s"}',
              subtitle: surgery.isDamageControl ? 'DCS Protocol Active' : (procedures.isNotEmpty ? procedures.first.procedureName : 'Op report pending'),
              icon: LucideIcons.fileText,
              accentColor: surgeonAccent,
              badgeText: surgery.isDamageControl ? 'DCS ACTIVE' : (procCount > 0 ? 'LOGGED' : 'PENDING'),
              badgeColor: surgery.isDamageControl ? const Color(0xFFEF4444) : (procCount > 0 ? surgeonAccent : Colors.grey),
              isDark: isDark,
              width: cardWidth,
              onTap: () => onNavigateToTab(3),
            ),

            // KPI 4: Nursing Setup
            _buildKpiCard(
              title: 'Nursing Setup',
              value: nurseRecord != null ? (nurseRecord!.scrubNurseName?.isNotEmpty == true ? nurseRecord!.scrubNurseName! : 'Documented') : 'Not Logged',
              subtitle: nurseRecord != null ? '${nurseRecord!.patientPosition} • ${nurseRecord!.woundClassification}' : 'Setup pending',
              icon: LucideIcons.clipboardCheck,
              accentColor: nursingAccent,
              badgeText: nurseRecord != null ? 'LOGGED' : 'PENDING',
              badgeColor: nurseRecord != null ? nursingAccent : Colors.grey,
              isDark: isDark,
              width: cardWidth,
              onTap: () => onNavigateToTab(4),
            ),

            // KPI 5: Surgical Counts
            _buildKpiCard(
              title: 'Surgical Counts',
              value: !countsDocumented
                  ? 'Not Documented'
                  : (countsCorrect ? 'All Verified' : 'Discrepancy!'),
              subtitle: countsDocumented
                  ? '$itemsCount items reconciled'
                  : 'No count sheet started',
              icon: LucideIcons.table,
              accentColor: const Color(0xFF0D9488),
              badgeText: !countsDocumented
                  ? 'PENDING'
                  : (countsCorrect ? 'CORRECT' : 'ALERT'),
              badgeColor: !countsDocumented
                  ? const Color(0xFF64748B)
                  : (countsCorrect
                        ? const Color(0xFF10B981)
                        : const Color(0xFFEF4444)),
              isDark: isDark,
              width: cardWidth,
              onTap: () => onNavigateToTab(5),
            ),

            // KPI 6: PACU Recovery
            _buildKpiCard(
              title: 'PACU Recovery',
              value: 'Aldrete $aldreteScore / 10',
              subtitle: pacuRecord != null ? 'Dest: ${pacuRecord!.dischargeDestination}' : 'Handover pending',
              icon: LucideIcons.heartPulse,
              accentColor: pacuAccent,
              badgeText: isDischargeReady ? 'READY' : 'IN PACU',
              badgeColor: isDischargeReady ? const Color(0xFF10B981) : pacuAccent,
              isDark: isDark,
              width: cardWidth,
              onTap: () => onNavigateToTab(6),
            ),
          ],
        );
      },
    );
  }

  Widget _buildKpiCard({
    required String title,
    required String value,
    required String subtitle,
    required IconData icon,
    required Color accentColor,
    required String badgeText,
    required Color badgeColor,
    required bool isDark,
    required double width,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        width: width,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF1E293B) : Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.03),
              blurRadius: 6,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: accentColor.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(icon, color: accentColor, size: 16),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    title,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: isDark ? Colors.grey[400] : Colors.grey[700],
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: badgeColor.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    badgeText,
                    style: TextStyle(
                      fontSize: 9,
                      fontWeight: FontWeight.bold,
                      color: badgeColor,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              value,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 2),
            Text(
              subtitle,
              style: TextStyle(
                fontSize: 11,
                color: isDark ? Colors.grey[400] : Colors.grey[600],
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // 3. MODULAR CARD BUILDERS
  // ---------------------------------------------------------------------------

  // CARD 1: WHO Safe Surgery Checklist
  Widget _buildWhoChecklistModuleCard(BuildContext context, bool isDark) {
    final who = whoChecklist;
    final signIn = who?.signIn;
    final timeOut = who?.timeOut;
    final signOut = who?.signOut;

    final isSignInComplete = signIn?.isComplete == true;
    final isTimeOutComplete = timeOut?.isComplete == true;
    final isSignOutComplete = signOut?.isComplete == true;

    return _buildCardContainer(
      isDark: isDark,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildModuleHeader(
            title: 'WHO Surgical Safety Checklist',
            subtitle: 'Phase compliance verified across induction, incision, and exit',
            icon: LucideIcons.shieldCheck,
            color: otAccent,
            badge: _buildModuleStatusBadge(
              who?.isFullyComplete == true ? 'COMPLETED (3/3)' : 'IN PROGRESS',
              who?.isFullyComplete == true ? const Color(0xFF10B981) : const Color(0xFFF59E0B),
            ),
            onAction: () => onNavigateToTab(1),
            actionLabel: 'Open WHO Tab',
          ),
          const Divider(height: 20),
          // 3 Phase timeline cards
          Row(
            children: [
              Expanded(
                child: _buildPhaseSummaryBox(
                  phaseName: '1. SIGN IN',
                  subtitle: 'Before Induction',
                  isComplete: isSignInComplete,
                  isDark: isDark,
                  icon: LucideIcons.logIn,
                  color: const Color(0xFF06B6D4),
                  keyDetails: [
                    'Patient ID & Site: ${signIn?.patientConfirmed == true ? "✓" : "Pending"}',
                    'Consent: ${consentLabel(consent)}',
                    'Site Marked: ${signIn?.siteMarked == true ? "✓" : "Pending"}',
                    // An absent checklist means undocumented, not "no risk".
                    'Allergies: ${signIn == null ? "Not documented" : signIn.knownAllergy ? "Alert (${signIn.allergyDetails ?? 'no plan recorded'})" : "None"}',
                    'Airway Risk: ${signIn == null ? "Not documented" : signIn.difficultAirwayRisk ? "Alert (${signIn.difficultAirwayPlan ?? 'no plan recorded'})" : "None"}',
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _buildPhaseSummaryBox(
                  phaseName: '2. TIME OUT',
                  subtitle: 'Before Incision',
                  isComplete: isTimeOutComplete,
                  isDark: isDark,
                  icon: LucideIcons.clock,
                  color: const Color(0xFF6366F1),
                  keyDetails: [
                    'Team Introduced: ${timeOut?.teamIntroduced == true ? "✓" : "Pending"}',
                    'Procedure Check: ${timeOut?.patientProcedureConfirmed == true ? "✓" : "Pending"}',
                    'Antibiotic ≤60m: ${timeOut?.antibioticWithin60Min == true ? "✓ Given${timeOut?.antibioticDetails != null ? " (${timeOut!.antibioticDetails})" : ""}" : "Pending"}',
                    'Sterility & Implants: ${timeOut?.nurseSterilityReviewed == true ? "✓" : "Pending"}',
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _buildPhaseSummaryBox(
                  phaseName: '3. SIGN OUT',
                  subtitle: 'Before Room Exit',
                  isComplete: isSignOutComplete,
                  isDark: isDark,
                  icon: LucideIcons.logOut,
                  color: const Color(0xFF10B981),
                  keyDetails: [
                    'Procedure Logged: ${signOut?.procedureConfirmed == true ? "✓" : "Pending"}',
                    // Read from the count sheet, not the checklist's copy of it.
                    'Counts Correct: ${nurseRecord?.countsReconciled == true ? "✓ Correct" : nurseRecord?.countsData.isNotEmpty == true ? "✕ Discrepancy" : "Not documented"}',
                    'Specimen Labeled: ${signOut?.specimenLabeled == true ? "✓" : "Pending"}',
                    'PACU Plan: ${signOut?.recoveryKeyConcernsReviewed == true ? "✓" : "Pending"}',
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          // Audit
          Row(
            children: [
              Icon(LucideIcons.userCheck, size: 13, color: isDark ? Colors.grey[400] : Colors.grey[600]),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  // Each phase is attested separately, so name each signatory
                  // rather than collapsing three attestations into one name.
                  who == null
                      ? 'Not saved yet'
                      : '${_phaseSignatures(who)} • Last updated '
                          '${DateFormat('HH:mm').format(who.updatedAt)}',
                  style: TextStyle(fontSize: 11, color: isDark ? Colors.grey[400] : Colors.grey[600]),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const Spacer(),
              TextButton.icon(
                onPressed: () => onNavigateToTab(1),
                icon: const Icon(LucideIcons.edit3, size: 14),
                label: const Text('Edit Checklist', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                style: TextButton.styleFrom(foregroundColor: otAccent),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildPhaseSummaryBox({
    required String phaseName,
    required String subtitle,
    required bool isComplete,
    required bool isDark,
    required IconData icon,
    required Color color,
    required List<String> keyDetails,
  }) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: isComplete
              ? const Color(0xFF10B981).withValues(alpha: 0.5)
              : (isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 14, color: color),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  phaseName,
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Icon(
                isComplete ? LucideIcons.checkCircle2 : LucideIcons.circle,
                size: 14,
                color: isComplete ? const Color(0xFF10B981) : Colors.grey,
              ),
            ],
          ),
          Text(subtitle, style: const TextStyle(fontSize: 10, color: Colors.grey)),
          const SizedBox(height: 8),
          for (final detail in keyDetails)
            Padding(
              padding: const EdgeInsets.only(bottom: 2),
              child: Text(
                detail,
                style: TextStyle(
                  fontSize: 10.5,
                  color: isDark ? Colors.grey[300] : const Color(0xFF334155),
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
        ],
      ),
    );
  }

  // CARD 2: Anesthesia & Airway Record
  Widget _buildAnesthesiaModuleCard(BuildContext context, bool isDark) {
    final anes = anesthesiaRecord;
    final crystalloids = anes?.crystalloidsMl ?? 0;
    final colloids = anes?.colloidsMl ?? 0;
    final bloodProducts = anes?.bloodProductsMl ?? 0;
    final ebl = anes?.estimatedBloodLossMl ?? 0;
    final urine = anes?.urineOutputMl ?? 0;
    final netFluid = anes?.netFluidBalanceMl ?? 0;

    return _buildCardContainer(
      isDark: isDark,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildModuleHeader(
            title: 'Intraoperative Anesthesia Record',
            subtitle: 'ASA grade, technique, airway management, and fluid balance tracker',
            icon: LucideIcons.syringe,
            color: anesthesiaAccent,
            badge: _buildModuleStatusBadge(
              anes != null ? 'DOCUMENTED' : 'PENDING ASSESSMENT',
              anes != null ? anesthesiaAccent : Colors.grey,
            ),
            onAction: () => onNavigateToTab(2),
            actionLabel: 'Open Anesthesia Tab',
          ),
          const Divider(height: 20),

          // Key Parameters Grid
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Left: Assessment & Technique
              Expanded(
                flex: 5,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _buildParamRow('ASA Grade', anes?.effectiveAsaDisplay ?? 'ASA I', isDark),
                    _buildParamRow('Mallampati Class', anes?.mallampatiClass ?? 'Class I', isDark),
                    _buildParamRow('Primary Technique', anes?.primaryTechnique ?? 'General Anesthesia (ETT)', isDark),
                    _buildParamRow('Airway Device', anes?.airwayDevice ?? 'Endotracheal Tube', isDark),
                    _buildParamRow('Anesthetist', anes?.anesthetistName?.isNotEmpty == true ? anes!.anesthetistName! : 'Not assigned', isDark),
                  ],
                ),
              ),
              const SizedBox(width: 14),
              // Right: Fluid Balance Breakdown Box
              Expanded(
                flex: 6,
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(LucideIcons.droplets, color: anesthesiaAccent, size: 14),
                          const SizedBox(width: 6),
                          const Text('Fluid & Blood Balance', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                          const Spacer(),
                          Text(
                            'Net: ${netFluid >= 0 ? "+$netFluid" : "$netFluid"} mL',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 12,
                              color: netFluid < 0 ? const Color(0xFFEF4444) : const Color(0xFF10B981),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text('Crystalloids:', style: TextStyle(fontSize: 11, color: isDark ? Colors.grey[400] : Colors.grey[600])),
                          Text('$crystalloids mL', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                        ],
                      ),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text('Colloids:', style: TextStyle(fontSize: 11, color: isDark ? Colors.grey[400] : Colors.grey[600])),
                          Text('$colloids mL', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                        ],
                      ),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text('Blood Products:', style: TextStyle(fontSize: 11, color: isDark ? Colors.grey[400] : Colors.grey[600])),
                          Text('$bloodProducts mL', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                        ],
                      ),
                      const Divider(height: 10),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text('Est. Blood Loss (EBL):', style: TextStyle(fontSize: 11, color: isDark ? Colors.grey[400] : Colors.grey[600])),
                          Text('$ebl mL', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFFEF4444))),
                        ],
                      ),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text('Urine Output:', style: TextStyle(fontSize: 11, color: isDark ? Colors.grey[400] : Colors.grey[600])),
                          Text('$urine mL', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          // Bottom action
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton.icon(
                onPressed: () => onNavigateToTab(2),
                icon: const Icon(LucideIcons.edit3, size: 14),
                label: const Text('Edit Anesthesia Record', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                style: TextButton.styleFrom(foregroundColor: anesthesiaAccent),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // CARD 3: Surgeon Operative Report & Procedures
  Widget _buildOperativeReportModuleCard(BuildContext context, bool isDark) {
    return _buildCardContainer(
      isDark: isDark,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildModuleHeader(
            title: surgery.isDamageControl ? 'Surgeon Op Report & DCS Protocol' : 'Surgeon Operative Report',
            subtitle: 'Multi-procedural documentation, diagnoses, findings, and damage control packs',
            icon: LucideIcons.fileText,
            color: surgeonAccent,
            badge: _buildModuleStatusBadge(
              surgery.isDamageControl
                  ? 'DCS PACKING ACTIVE'
                  : (procedures.isNotEmpty ? '${procedures.length} PROCEDURES LOGGED' : 'PENDING REPORT'),
              surgery.isDamageControl
                  ? const Color(0xFFF59E0B)
                  : (procedures.isNotEmpty ? surgeonAccent : Colors.grey),
            ),
            onAction: () => onNavigateToTab(3),
            actionLabel: 'Open Op Report Tab',
          ),
          const Divider(height: 20),

          // Multi-Procedure Chips / List
          if (procedures.isNotEmpty) ...[
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: procedures.map((p) {
                return Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: p.isPrimary
                        ? surgeonAccent.withValues(alpha: 0.12)
                        : (isDark ? const Color(0xFF334155) : const Color(0xFFF1F5F9)),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: p.isPrimary ? surgeonAccent.withValues(alpha: 0.4) : Colors.transparent,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        p.isPrimary ? LucideIcons.star : LucideIcons.check,
                        size: 13,
                        color: p.isPrimary ? surgeonAccent : Colors.grey,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        p.procedureName,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: p.isPrimary ? FontWeight.bold : FontWeight.normal,
                          color: p.isPrimary ? surgeonAccent : (isDark ? Colors.white : const Color(0xFF0F172A)),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          p.anatomicalRegion.label,
                          style: const TextStyle(fontSize: 10, color: Colors.grey),
                        ),
                      ),
                    ],
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: 12),
          ] else if (surgery.procedureName.isNotEmpty) ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: surgeonAccent.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                'Primary: ${surgery.procedureName}',
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: surgeonAccent),
              ),
            ),
            const SizedBox(height: 12),
          ],

          // Diagnoses Preview
          Row(
            children: [
              Expanded(
                child: _buildParamRow(
                  'Pre-Op Diagnosis',
                  surgery.preOpDiagnosis?.isNotEmpty == true ? surgery.preOpDiagnosis! : 'Not documented',
                  isDark,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _buildParamRow(
                  'Post-Op Diagnosis',
                  surgery.postOpDiagnosis?.isNotEmpty == true ? surgery.postOpDiagnosis! : 'Not documented',
                  isDark,
                ),
              ),
            ],
          ),

          // Findings snippet
          if (surgery.findings?.isNotEmpty == true) ...[
            const SizedBox(height: 6),
            Text(
              'Findings: ${surgery.findings}',
              style: TextStyle(fontSize: 11, color: isDark ? Colors.grey[300] : Colors.grey[800]),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ],

          // Modular Quick Action: Add Procedure Button
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              ElevatedButton.icon(
                onPressed: !canWrite(AppPermissions.editOperativeNote)
                    ? null
                    : () {
                  AddProcedureModalDialog.show(
                    context,
                    surgeryId: surgery.id,
                    patientId: surgery.patientId,
                    encounterId: surgery.encounterId,
                    defaultSurgeon: surgery.surgeonName,
                    defaultAssistant: surgery.assistantSurgeon ?? '',
                  ).then((added) {
                    if (added == true) onRefresh();
                  });
                },
                icon: const Icon(LucideIcons.plus, size: 14),
                label: const Text('+ Add Procedure', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                style: ElevatedButton.styleFrom(
                  backgroundColor: surgeonAccent,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                ),
              ),
              TextButton.icon(
                onPressed: () => onNavigateToTab(3),
                icon: const Icon(LucideIcons.edit3, size: 14),
                label: const Text('Edit Full Op Report', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                style: TextButton.styleFrom(foregroundColor: surgeonAccent),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // CARD 4: Perioperative Nursing & Surgical Counts
  Widget _buildNursingCountsModuleCard(BuildContext context, bool isDark) {
    final nurse = nurseRecord;
    final countsDocumented = nurse?.countsData.isNotEmpty == true;
    final counts = countsDocumented
        ? nurse!.countsData
        : PerioperativeNurseRecord.standardInitialCounts;
    final allCorrect = nurse?.countsReconciled == true;

    return _buildCardContainer(
      isDark: isDark,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildModuleHeader(
            title: 'Perioperative Nursing & Surgical Counts',
            subtitle: 'Safety positioning, skin prep, instrument/sponge reconciliation, and drains',
            icon: LucideIcons.clipboardCheck,
            color: nursingAccent,
            badge: _buildModuleStatusBadge(
              !countsDocumented
                  ? 'COUNTS NOT DOCUMENTED'
                  : (allCorrect ? 'COUNTS CORRECT' : 'DISCREPANCY ALERT'),
              !countsDocumented
                  ? const Color(0xFF64748B)
                  : (allCorrect
                        ? const Color(0xFF10B981)
                        : const Color(0xFFEF4444)),
            ),
            onAction: () => onNavigateToTab(4),
            actionLabel: 'Open Nursing Tab',
          ),
          const Divider(height: 20),

          // Team & Prep
          Row(
            children: [
              Expanded(
                child: _buildParamRow('Scrub Nurse', nurse?.scrubNurseName ?? 'Not documented', isDark),
              ),
              Expanded(
                child: _buildParamRow('Circulating Nurse', nurse?.circulatingNurseName ?? 'Not documented', isDark),
              ),
              Expanded(
                child: _buildParamRow('Position', nurse?.patientPosition ?? 'Supine', isDark),
              ),
              Expanded(
                child: _buildParamRow('Wound Class', nurse?.woundClassification ?? 'Class I (Clean)', isDark),
              ),
            ],
          ),
          const SizedBox(height: 10),

          // Mini Counts Summary Table
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Expanded(flex: 4, child: Text('Count Item', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.grey))),
                    Expanded(flex: 2, child: Text('Initial', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.grey))),
                    Expanded(flex: 2, child: Text('Added', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.grey))),
                    Expanded(flex: 2, child: Text('Final', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.grey))),
                    Expanded(flex: 2, child: Text('Status', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.grey))),
                  ],
                ),
                const Divider(height: 12),
                for (final item in counts.take(4))
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Row(
                      children: [
                        Expanded(flex: 4, child: Text(item.itemName, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w500), overflow: TextOverflow.ellipsis)),
                        Expanded(flex: 2, child: Text('${item.initialCount}', style: const TextStyle(fontSize: 11))),
                        Expanded(flex: 2, child: Text('${item.addedCount}', style: const TextStyle(fontSize: 11))),
                        Expanded(flex: 2, child: Text('${item.finalCount}', style: const TextStyle(fontSize: 11))),
                        Expanded(
                          flex: 2,
                          child: Text(
                            item.reconciles ? '✓ OK' : '✕ Discrepancy',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              color: item.reconciles ? const Color(0xFF10B981) : const Color(0xFFEF4444),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          // Bottom action
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton.icon(
                onPressed: () => onNavigateToTab(4),
                icon: const Icon(LucideIcons.edit3, size: 14),
                label: const Text('Edit Nursing Record & Counts', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                style: TextButton.styleFrom(foregroundColor: nursingAccent),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // CARD 5: PACU Recovery & Aldrete Discharge
  Widget _buildPacuRecoveryModuleCard(BuildContext context, bool isDark) {
    final pacu = pacuRecord;
    final aldrete = pacu?.aldreteDetails ?? const AldreteScore();
    final totalAldrete = aldrete.totalScore;
    final isDischargeReady = aldrete.isDischargeReady;

    return _buildCardContainer(
      isDark: isDark,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildModuleHeader(
            title: 'PACU Post-Anesthesia Recovery',
            subtitle: 'Aldrete recovery score, pain rating, handover details, and discharge readiness',
            icon: LucideIcons.heartPulse,
            color: pacuAccent,
            badge: _buildModuleStatusBadge(
              isDischargeReady ? 'READY FOR DISCHARGE (≥9)' : 'IN PACU MONITORING',
              isDischargeReady ? const Color(0xFF10B981) : pacuAccent,
            ),
            onAction: () => onNavigateToTab(6),
            actionLabel: 'Open PACU Tab',
          ),
          const Divider(height: 20),

          // Aldrete Breakdown Gauge
          Row(
            children: [
              // Score display gauge
              Container(
                width: 90,
                height: 90,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: (isDischargeReady ? const Color(0xFF10B981) : pacuAccent).withValues(alpha: 0.12),
                  border: Border.all(
                    color: isDischargeReady ? const Color(0xFF10B981) : pacuAccent,
                    width: 3,
                  ),
                ),
                child: Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        '$totalAldrete',
                        style: TextStyle(
                          fontSize: 28,
                          fontWeight: FontWeight.bold,
                          color: isDischargeReady ? const Color(0xFF10B981) : pacuAccent,
                        ),
                      ),
                      const Text(
                        '/ 10',
                        style: TextStyle(fontSize: 11, color: Colors.grey, fontWeight: FontWeight.bold),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 20),

              // Aldrete details breakdown
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          isDischargeReady ? '✓ Criteria Met for Ward Transfer' : '⏳ Recovery Monitoring in Progress',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                            color: isDischargeReady ? const Color(0xFF10B981) : pacuAccent,
                          ),
                        ),
                        const Spacer(),
                        if (pacu?.painScore != null)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                            decoration: BoxDecoration(
                              color: Colors.grey.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              'NRS Pain: ${pacu!.painScore} / 10',
                              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        _buildAldreteCriteriaChip('Activity', aldrete.activity, 2, isDark),
                        _buildAldreteCriteriaChip('Respiration', aldrete.respiration, 2, isDark),
                        _buildAldreteCriteriaChip('Circulation', aldrete.circulation, 2, isDark),
                        _buildAldreteCriteriaChip('Consciousness', aldrete.consciousness, 2, isDark),
                        _buildAldreteCriteriaChip('SpO₂', aldrete.o2Saturation, 2, isDark),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // Bottom action
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              ElevatedButton.icon(
                onPressed: !canWrite(AppPermissions.managePacu)
                    ? null
                    : () {
                  QuickAldreteModalDialog.show(
                    context,
                    existingRecord: pacuRecord,
                    surgeryId: surgery.id,
                    patientId: surgery.patientId,
                    encounterId: surgery.encounterId,
                  );
                },
                icon: const Icon(LucideIcons.checkCheck, size: 14),
                label: const Text('Update Aldrete Score', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                style: ElevatedButton.styleFrom(
                  backgroundColor: pacuAccent,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                ),
              ),
              TextButton.icon(
                onPressed: () => onNavigateToTab(6),
                icon: const Icon(LucideIcons.edit3, size: 14),
                label: const Text('Edit Full PACU Record', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                style: TextButton.styleFrom(foregroundColor: pacuAccent),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildAldreteCriteriaChip(String name, int score, int maxScore, bool isDark) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: score == maxScore
            ? const Color(0xFF10B981).withValues(alpha: 0.12)
            : const Color(0xFFF59E0B).withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
          color: score == maxScore ? const Color(0xFF10B981) : const Color(0xFFF59E0B),
          width: 0.8,
        ),
      ),
      child: Text(
        '$name: $score/$maxScore',
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.bold,
          color: score == maxScore ? const Color(0xFF10B981) : const Color(0xFFF59E0B),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // HELPER REUSABLE WIDGETS
  // ---------------------------------------------------------------------------

  Widget _buildCardContainer({
    required Widget child,
    required bool isDark,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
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

  Widget _buildModuleHeader({
    required String title,
    required String subtitle,
    required IconData icon,
    required Color color,
    required Widget badge,
    required VoidCallback onAction,
    required String actionLabel,
  }) {
    return Row(
      children: [
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Icon(icon, color: color, size: 18),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Flexible(
                    child: Text(
                      title,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                        color: color,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 8),
                  badge,
                ],
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: const TextStyle(fontSize: 11, color: Colors.grey),
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
        TextButton(
          onPressed: onAction,
          style: TextButton.styleFrom(
            foregroundColor: color,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(actionLabel, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
              const SizedBox(width: 4),
              const Icon(LucideIcons.arrowRight, size: 14),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildModuleStatusBadge(String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 9.5,
          fontWeight: FontWeight.bold,
          color: color,
        ),
      ),
    );
  }

  Widget _buildParamRow(String label, String value, bool isDark) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '$label: ',
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: isDark ? Colors.grey[400] : Colors.grey[600],
            ),
          ),
          Flexible(
            child: Text(
              value,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.bold,
                color: isDark ? Colors.white : const Color(0xFF0F172A),
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}
