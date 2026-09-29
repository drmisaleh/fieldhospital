import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../../data/models/app_permissions.dart';
import '../../../../data/models/clinical_plan_model.dart';
import '../../../../data/models/clinical_action_models.dart';
import '../../../../data/models/clinical_action_step.dart';
import '../../../../data/models/patient.dart';
import '../../../../data/models/clinical_service.dart';
import '../../../../data/models/lab_models.dart';
import '../../auth/controllers/auth_controller.dart';
import '../views/clinical_plan_form_view.dart';
import 'clinical_plan_card.dart';
import 'order_row.dart';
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

  /// The encounter's structured lab results, which carry each value's flag.
  /// Empty until they arrive; the rows show the order's own values till then.
  final List<LabResult> labResults;

  const ClinicalActionCenterWidget({
    super.key,
    required this.encounterId,
    required this.plans,
    required this.actions,
    this.labResults = const [],
    this.patient,
    this.encounter,
  });

  @override
  State<ClinicalActionCenterWidget> createState() => _ClinicalActionCenterWidgetState();
}

class _ClinicalActionCenterWidgetState extends State<ClinicalActionCenterWidget> {
  // It opens on what is still to do: every order, pending ones only, the
  // most urgent first. It used to open on every plan with everything in it.
  String _selectedViewMode = 'actions'; // 'actions' or 'plans'
  ActionCategory? _selectedCategoryFilter;
  ActionFilter _statusFilter = ActionFilter.pending;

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

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final counts = categoryCounts(widget.actions ?? const [], _statusFilter);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Header and controls. They wrap rather than overflow on a narrow
        // screen: a Row here ran off the edge of a portrait tablet.
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF1E293B) : Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 16,
                runSpacing: 12,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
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
                      // The tab's own name. The header said "Clinical Plan &
                      // Action Center" under a tab called Orders & Plan.
                      Flexible(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Orders & Plan',
                              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
                            ),
                            Text(
                              'What has been ordered for this encounter, and what is still to do',
                              style: TextStyle(fontSize: 13, color: isDark ? Colors.grey[400] : Colors.grey[600]),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  // One way in, which asks what to start with. Two strong
                  // buttons, Schedule Surgery beside Create New Plan, gave
                  // one of eleven kinds of order the header to itself.
                  if (_canCreatePlan)
                    PopupMenuButton<ActionCategory>(
                      key: const Key('new-plan-menu'),
                      tooltip: 'Start a new plan',
                      onSelected: (section) => _openCreatePlanDialog(context, initialCategory: section),
                      itemBuilder: (_) => [
                        const PopupMenuItem<ActionCategory>(
                          enabled: false,
                          height: 32,
                          child: Text('Start with', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                        ),
                        // External referral is a disposition order now; the
                        // form has no section of its own for it.
                        for (final section in ActionCategory.values.where((c) => c != ActionCategory.referral))
                          PopupMenuItem<ActionCategory>(
                            key: Key('new-plan-${section.name}'),
                            value: section,
                            child: Row(
                              children: [
                                Icon(section.icon, size: 16, color: section.color),
                                const SizedBox(width: 10),
                                Flexible(child: Text(section.displayName)),
                              ],
                            ),
                          ),
                      ],
                      child: Container(
                        constraints: const BoxConstraints(minHeight: 48),
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        decoration: BoxDecoration(
                          color: const Color(0xFF2563EB),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(LucideIcons.plus, size: 18, color: Colors.white),
                            SizedBox(width: 8),
                            Text(
                              'New plan',
                              style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 14),
                            ),
                            SizedBox(width: 6),
                            Icon(LucideIcons.chevronDown, size: 16, color: Colors.white),
                          ],
                        ),
                      ),
                    ),
                ],
              ),

              const SizedBox(height: 16),

              // View and filters.
              Wrap(
                spacing: 12,
                runSpacing: 8,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 320),
                    child: AppTabBar<String>(
                      selectedValue: _selectedViewMode,
                      items: const [
                        AppTabItem(
                          value: 'actions',
                          label: 'All orders',
                          icon: LucideIcons.listCheck,
                        ),
                        AppTabItem(
                          value: 'plans',
                          label: 'By plan',
                          icon: LucideIcons.gitCommit,
                        ),
                      ],
                      onSelected: (val) {
                        setState(() => _selectedViewMode = val);
                      },
                    ),
                  ),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final f in ActionFilter.values)
                        ChoiceChip(
                          label: Text(f.label, style: const TextStyle(fontSize: 13)),
                          selected: _statusFilter == f,
                          onSelected: (_) => setState(() => _statusFilter = f),
                        ),
                    ],
                  ),
                ],
              ),

              // Category chips, in the list of every order, each with how
              // many of its orders the status filter shows.
              if (_selectedViewMode == 'actions') ...[
                const SizedBox(height: 12),
                SizedBox(
                  height: 48,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ChoiceChip(
                          key: const Key('category-chip-all'),
                          label: Text(
                            'All Categories · ${counts.values.fold(0, (a, b) => a + b)}',
                            style: const TextStyle(fontSize: 13),
                          ),
                          selected: _selectedCategoryFilter == null,
                          onSelected: (_) => setState(() => _selectedCategoryFilter = null),
                        ),
                      ),
                      // External referral is a disposition order now, so it
                      // is found under Disposition / Referral, not its own chip.
                      // A category with nothing under the status filter is left
                      // out - eleven chips, most of them empty, was a lot to
                      // read past - unless it is the one chosen, so it can be
                      // unchosen.
                      ...ActionCategory.values
                          .where((cat) => cat != ActionCategory.referral)
                          .where((cat) => counts.containsKey(cat) || _selectedCategoryFilter == cat)
                          .map((cat) {
                        final isSelected = _selectedCategoryFilter == cat;
                        return Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: ChoiceChip(
                            key: Key('category-chip-${cat.name}'),
                            avatar: Icon(cat.icon, size: 14, color: isSelected ? Colors.white : cat.color),
                            label: Text(
                              '${cat.displayName} · ${counts[cat] ?? 0}',
                              style: const TextStyle(fontSize: 13),
                            ),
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

  /// Nothing has been ordered on this encounter yet, in either view.
  Widget _noOrdersYet(BuildContext context, bool isDark) {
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
              minimumSize: const Size(0, 48),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPlanList(
    BuildContext context,
    bool isDark,
    List<ClinicalPlan> allPlans,
    List<ClinicalAction> actions,
  ) {
    if (allPlans.isEmpty && actions.isEmpty) return _noOrdersYet(context, isDark);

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
            patient: widget.patient,
            encounter: widget.encounter,
            labResults: widget.labResults,
          ),
      ],
    );
  }

  Widget _buildActionList(BuildContext context, bool isDark, List<ClinicalAction> actions) {
    if (actions.isEmpty && (widget.plans?.isEmpty ?? true)) return _noOrdersYet(context, isDark);

    if (_selectedCategoryFilter != null) {
      // Older referral orders keep their own category; they belong
      // under Disposition / Referral with the rest.
      actions = actions.where((a) => filterCategory(a) == _selectedCategoryFilter).toList();
    }
    // A critical result nobody has read first; then most urgent, then
    // longest waiting: a worklist, not an archive.
    actions = actions.where(_statusFilter.admits).toList()
      ..sort(worklistOrder(widget.labResults));

    if (actions.isEmpty) {
      return _nothingMatches(
        isDark,
        _statusFilter == ActionFilter.pending && _selectedCategoryFilter == null
            ? 'Nothing is waiting to be done.'
            : 'No matching orders.',
      );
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
        itemBuilder: (context, idx) => OrderRow(
          action: actions[idx],
          patient: widget.patient,
          encounter: widget.encounter,
          labResults: widget.labResults,
        ),
      ),
    );
  }
}
