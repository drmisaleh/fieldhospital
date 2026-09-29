import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../../app/routes/app_links.dart';
import '../../../../data/models/app_permissions.dart';
import '../../../../data/models/clinical_plan_model.dart';
import '../../../../data/models/clinical_action_models.dart';
import '../../../../data/models/clinical_action_step.dart';
import '../../../../data/models/patient.dart';
import '../../../../data/models/clinical_service.dart';
import '../../auth/controllers/auth_controller.dart';
import '../views/clinical_plan_form_view.dart';
import 'clinical_plan_card.dart';
import '../../common/widgets/app_tab_bar.dart';

class ClinicalActionCenterWidget extends StatefulWidget {
  final String encounterId;
  final Patient? patient;
  final ClinicalService? encounter;

  /// The encounter's plans and orders, from the chart's own live queries.
  /// Null while they are still loading. This widget used to open the same
  /// two queries again for itself.
  final List<ClinicalPlan>? plans;
  final List<ClinicalAction>? actions;

  const ClinicalActionCenterWidget({
    super.key,
    required this.encounterId,
    required this.plans,
    required this.actions,
    this.patient,
    this.encounter,
  });

  @override
  State<ClinicalActionCenterWidget> createState() => _ClinicalActionCenterWidgetState();
}

class _ClinicalActionCenterWidgetState extends State<ClinicalActionCenterWidget> {
  String _selectedViewMode = 'plans'; // 'plans' or 'actions'
  ActionCategory? _selectedCategoryFilter;
  ActionFilter _statusFilter = ActionFilter.all;

  /// Every create button here opens the plan form, which is gated on this
  /// permission - so the buttons are hidden without it.
  bool get _canCreatePlan =>
      Get.isRegistered<AuthController>() &&
      Get.find<AuthController>().can(AppPermissions.createClinicalPlan);

  void _openCreatePlanDialog(BuildContext context, {ActionCategory initialCategory = ActionCategory.laboratory}) {
    ClinicalPlanFormView.open(
      context,
      encounterId: widget.encounterId,
      encounter: widget.encounter,
      patient: widget.patient,
      section: initialCategory,
    );
  }

  /// A surgery is scheduled and managed in its dossier, whose id is the
  /// request's. This used to open a blank new-plan form instead.
  void _openDossier(BuildContext context, ClinicalAction surgery) {
    context.push(
      AppLinks.surgicalDossier(surgery.id),
      extra: surgery is SurgeryActionOrder ? surgery : null,
    );
  }

  bool get _canOpenDossier =>
      Get.isRegistered<AuthController>() &&
      Get.find<AuthController>().can(AppPermissions.accessOtPortal);

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Action Center Top Header & Controls
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF1E293B) : Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
          ),
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: const Color(0xFF2563EB).withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Icon(LucideIcons.clipboardCheck, color: Color(0xFF2563EB), size: 22),
                      ),
                      const SizedBox(width: 12),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Clinical Plan & Action Center',
                            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
                          ),
                          Text(
                            'Executable management workflows & clinical decisions',
                            style: TextStyle(fontSize: 12, color: isDark ? Colors.grey[400] : Colors.grey[600]),
                          ),
                        ],
                      ),
                    ],
                  ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      if (_canCreatePlan)
                      ElevatedButton.icon(
                        onPressed: () => _openCreatePlanDialog(context, initialCategory: ActionCategory.surgery),
                        icon: const Icon(LucideIcons.scissors, size: 16),
                        label: const Text('Schedule Surgery'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF7C3AED),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                      ),
                      if (_canCreatePlan)
                      ElevatedButton.icon(
                        onPressed: () => _openCreatePlanDialog(context),
                        icon: const Icon(LucideIcons.plus, size: 18),
                        label: const Text('Create New Plan'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF2563EB),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                      ),
                    ],
                  ),
                ],
              ),

              const SizedBox(height: 16),

              // View Mode Tabs & Quick Filters
              Row(
                children: [
                  AppTabBar<String>(
                    selectedValue: _selectedViewMode,
                    items: const [
                      AppTabItem(
                        value: 'plans',
                        label: 'Plan Milestones',
                        icon: LucideIcons.gitCommit,
                      ),
                      AppTabItem(
                        value: 'actions',
                        label: 'All Actions',
                        icon: LucideIcons.listCheck,
                      ),
                    ],
                    onSelected: (val) {
                      setState(() => _selectedViewMode = val);
                    },
                  ),
                  const Spacer(),
                  // Status Filter Chips
                  Wrap(
                    spacing: 6,
                    children: [
                      for (final f in ActionFilter.values)
                        ChoiceChip(
                          label: Text(f.label, style: const TextStyle(fontSize: 11)),
                          selected: _statusFilter == f,
                          onSelected: (_) => setState(() => _statusFilter = f),
                        ),
                    ],
                  ),
                ],
              ),

              // Category Filter Bar (Visible in 'actions' mode)
              if (_selectedViewMode == 'actions') ...[
                const SizedBox(height: 12),
                SizedBox(
                  height: 36,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ChoiceChip(
                          label: const Text('All Categories', style: TextStyle(fontSize: 11)),
                          selected: _selectedCategoryFilter == null,
                          onSelected: (_) => setState(() => _selectedCategoryFilter = null),
                        ),
                      ),
                      // External referral is a disposition order now, so it
                      // is found under Disposition / Referral, not its own chip.
                      ...ActionCategory.values
                          .where((cat) => cat != ActionCategory.referral)
                          .map((cat) {
                        final isSelected = _selectedCategoryFilter == cat;
                        return Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: ChoiceChip(
                            avatar: Icon(cat.icon, size: 14, color: isSelected ? Colors.white : cat.color),
                            label: Text(cat.displayName, style: const TextStyle(fontSize: 11)),
                            selected: isSelected,
                            selectedColor: cat.color,
                            onSelected: (_) => setState(() => _selectedCategoryFilter = cat),
                          ),
                        );
                      }),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),

        const SizedBox(height: 16),

        // Plan cards list their orders from the encounter's, so the plan view
        // waits for both lists.
        if (_selectedViewMode == 'plans')
          widget.plans == null || widget.actions == null
              ? _loading()
              : _buildPlanList(context, isDark, widget.plans!, widget.actions!)
        else
          widget.actions == null
              ? _loading()
              : _buildActionList(context, isDark, widget.actions!),
      ],
    );
  }

  Widget _loading() => const Center(
        child: Padding(
          padding: EdgeInsets.all(32),
          child: CircularProgressIndicator(),
        ),
      );

  Widget _nothingMatches(bool isDark, String message) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(40),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF1E293B) : Colors.white,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Center(
          child: Text(
            message,
            style: TextStyle(color: isDark ? Colors.grey[400] : Colors.grey[600]),
          ),
        ),
      );

  Widget _buildPlanList(
    BuildContext context,
    bool isDark,
    List<ClinicalPlan> allPlans,
    List<ClinicalAction> actions,
  ) {
    if (allPlans.isEmpty) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(40),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF1E293B) : Colors.white,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          children: [
            Icon(LucideIcons.clipboardList, size: 48, color: isDark ? Colors.grey[600] : Colors.grey[400]),
            const SizedBox(height: 12),
            const Text(
              'No Clinical Management Plans Yet',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
            ),
            const SizedBox(height: 6),
            Text(
              'Create a structured Plan to group laboratory, radiology, medications, and clinical interventions.',
              textAlign: TextAlign.center,
              style: TextStyle(color: isDark ? Colors.grey[400] : Colors.grey[600], fontSize: 13),
            ),
            if (_canCreatePlan) const SizedBox(height: 16),
            if (_canCreatePlan)
            ElevatedButton.icon(
              onPressed: () => _openCreatePlanDialog(context),
              icon: const Icon(LucideIcons.plus, size: 16),
              label: const Text('Create Initial Plan'),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF2563EB),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
            ),
          ],
        ),
      );
    }

    // A filter chooses orders, not plans: a plan shows when some order in it
    // matches, and its card then lists only those. Choosing plans by their
    // own status left Pending listing orders long done.
    final plans = _statusFilter == ActionFilter.all
        ? allPlans
        : allPlans
            .where((p) => actions.any((a) => a.planId == p.id && _statusFilter.admits(a)))
            .toList();
    if (plans.isEmpty) {
      return _nothingMatches(isDark, 'No ${_statusFilter.label.toLowerCase()} orders in any plan.');
    }

    return Column(
      children: [
        for (final plan in plans)
          // Keyed by plan, so each card keeps its own open or closed state.
          // By position, a plan arriving above passed the top card's state to
          // whichever plan came to sit there. The filter is in the key too:
          // choosing one is a new view, and under it every card opens, since
          // each lists only the orders asked for.
          ClinicalPlanCard(
            key: ValueKey((plan.id, _statusFilter)),
            plan: plan,
            initiallyExpanded:
                _statusFilter != ActionFilter.all || plan.id == plans.first.id,
            filter: _statusFilter,
            encounterActions: actions,
            plans: allPlans,
          ),
      ],
    );
  }

  Widget _buildActionList(BuildContext context, bool isDark, List<ClinicalAction> actions) {
    if (_selectedCategoryFilter != null) {
      // Older referral orders keep their own category; they belong
      // under Disposition / Referral with the rest.
      actions = actions
          .where((a) =>
              a.actionCategory == _selectedCategoryFilter ||
              (_selectedCategoryFilter == ActionCategory.disposition &&
                  a.actionCategory == ActionCategory.referral))
          .toList();
    }
    actions = actions.where(_statusFilter.admits).toList();

    if (actions.isEmpty) {
      return _nothingMatches(isDark, 'No matching clinical actions found.');
    }

    return Container(
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
      ),
      child: ListView.separated(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        itemCount: actions.length,
        separatorBuilder: (_, _) => const Divider(height: 1),
        itemBuilder: (context, idx) {
        final act = actions[idx];
        return Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: act.actionCategory.color.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(act.actionCategory.icon, color: act.actionCategory.color, size: 20),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          act.actionCategory.displayName,
                          style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: act.actionCategory.color),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                          decoration: BoxDecoration(
                            color: act.priority.color.withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(act.priority.displayName, style: TextStyle(fontSize: 9, fontWeight: FontWeight.bold, color: act.priority.color)),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      act.title,
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                        decoration: actionStanding(act).isClosed ? TextDecoration.lineThrough : null,
                      ),
                    ),
                    if (act.description != null)
                      Text(act.description!, style: TextStyle(fontSize: 11, color: isDark ? Colors.grey[400] : Colors.grey[600])),
                  ],
                ),
              ),
              ActionStatusBadge(action: act),
              if (act.actionCategory == ActionCategory.surgery && _canOpenDossier) ...[
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  key: Key('open-dossier-${act.id}'),
                  onPressed: () => _openDossier(context, act),
                  icon: const Icon(LucideIcons.pencil, size: 12),
                  label: const Text('Open dossier', style: TextStyle(fontSize: 11)),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFF7C3AED),
                    side: const BorderSide(color: Color(0xFF7C3AED)),
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                ),
              ],
            ],
          ),
        );
        },
      ),
    );
  }
}
