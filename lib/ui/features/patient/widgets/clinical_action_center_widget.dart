import 'consents/consent_gate.dart';
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../../data/models/app_permissions.dart';
import '../../../../data/models/clinical_plan_model.dart';
import '../../../../data/models/clinical_action_models.dart';
import '../../../../data/models/clinical_action_step.dart';
import '../../../../data/models/patient.dart';
import '../../../../data/models/clinical_service.dart';
import '../../../../data/services/database_service.dart';
import '../../../../data/services/device_settings.dart';
import '../../../../data/models/lab_models.dart';
import '../../../../data/models/lab_draw_schedule.dart';
import '../../../../data/models/lab_worklist.dart';
import '../../../../data/models/standing_order_schedule.dart';
import '../../auth/controllers/auth_controller.dart';
import '../views/clinical_plan_form_view.dart';
import 'clinical_plan_card.dart';
import 'order_row.dart';
import 'verbal_order_dialog.dart';
import '../../../design_system/design_system.dart';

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

  /// Each time a standing order on the encounter was carried out, and when
  /// its vitals were last taken: together they say when each standing order
  /// is next due.
  final List<StandingOrderCheck> standingChecks;
  final DateTime? lastVitalsAt;

  /// Why the encounter's plans or orders could not be loaded, if they could
  /// not. The tab says so rather than spinning for ever.
  final Object? ordersError;

  /// Why the lab results could not be loaded, if they could not. The orders
  /// still show, under a warning that critical values may not be flagged.
  final Object? labResultsError;

  /// Why the standing-order checks could not be loaded: when obs are next
  /// due may be wrong.
  final Object? standingChecksError;

  /// Around the tab's content, inside its scroll view, and the widest the
  /// content runs: the tab scrolls itself, its rows built as they come
  /// into view, so the chart hands these in rather than wrapping it.
  final EdgeInsetsGeometry padding;
  final double? maxContentWidth;

  const ClinicalActionCenterWidget({
    super.key,
    required this.encounterId,
    required this.plans,
    required this.actions,
    this.labResults = const [],
    this.standingChecks = const [],
    this.lastVitalsAt,
    this.patient,
    this.encounter,
    this.ordersError,
    this.labResultsError,
    this.standingChecksError,
    this.padding = EdgeInsets.zero,
    this.maxContentWidth,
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

  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';

  bool _batchMode = false;
  final Set<String> _selectedActionIds = {};
  bool _isExecutingBatch = false;

  /// Compact rows or full ones, as this device last had them.
  bool _compact = Get.isRegistered<DeviceSettings>() &&
      Get.find<DeviceSettings>().ordersCompact.value;

  /// A Full or Compact tab: its icon, named in a tooltip and to a screen
  /// reader.
  static AppTabItem<bool> _densityTab(bool compact, String label, IconData icon) =>
      AppTabItem(
        value: compact,
        label: label,
        customTab: Tooltip(
          key: Key(compact ? 'order-density-compact' : 'order-density-full'),
          message: label,
          child: Icon(icon, size: AppDimensions.iconSm),
        ),
      );

  void _setCompact(bool compact) {
    setState(() => _compact = compact);
    if (Get.isRegistered<DeviceSettings>()) {
      Get.find<DeviceSettings>().setOrdersCompact(compact);
    }
  }

  /// Obs fall due while nobody touches the screen. Each minute the rows'
  /// "3h ago" and "Overdue by 45m" move on, and only they are built again;
  /// the list is worked out again only when an order has come due, gone
  /// overdue, or a timed draw's time has come.
  late final Timer _clock;
  final ValueNotifier<DateTime> _clockNow = ValueNotifier(DateTime.now());

  /// Every order's step, latest values and standing, and the worklist's
  /// order over them: worked out once per change of the orders, results,
  /// checks or viewer, not on every rebuild.
  OrderFactsIndex _facts = OrderFactsIndex.empty;
  Object? _factsKey;

  /// Set when the minute moved an order on: the facts are worked out again.
  bool _clockMoved = false;

  /// When each standing order is next due, as of the facts.
  StandingSchedule get _schedule => _facts.schedule;

  @override
  void initState() {
    super.initState();
    _clock = Timer.periodic(const Duration(minutes: 1), (_) => _tick());
  }

  @override
  void dispose() {
    _clock.cancel();
    _clockNow.dispose();
    _searchController.dispose();
    super.dispose();
  }

  /// Who is looking, and what their role may do: the steps offered follow it.
  static Object? _viewerKey() {
    if (!Get.isRegistered<AuthController>()) return null;
    final auth = Get.find<AuthController>();
    final user = auth.user.value;
    return (user?.uid, user?.role, auth.rolesLoaded.value, auth.rolesMap[user?.role]);
  }

  static bool _can(String permission) =>
      Get.isRegistered<AuthController>() && Get.find<AuthController>().can(permission);

  /// The facts, worked out again only when what they come from has changed.
  OrderFactsIndex _ensureFacts() {
    final key = (
      widget.actions,
      widget.labResults,
      widget.standingChecks,
      widget.lastVitalsAt,
      _viewerKey(),
    );
    final last = _factsKey;
    final same = last is (Object?, Object?, Object?, Object?, Object?) &&
        identical(last.$1, key.$1) &&
        identical(last.$2, key.$2) &&
        identical(last.$3, key.$3) &&
        last.$4 == key.$4 &&
        last.$5 == key.$5;
    if (same && !_clockMoved) return _facts;
    _factsKey = key;
    _clockMoved = false;
    final actions = widget.actions ?? const <ClinicalAction>[];
    _facts = OrderFactsIndex.of(
      actions: actions,
      labResults: widget.labResults,
      schedule: StandingSchedule.of(
        actions: actions,
        checks: widget.standingChecks,
        lastVitalsAt: widget.lastVitalsAt,
        now: DateTime.now(),
      ),
      can: _can,
    );
    return _facts;
  }

  /// A minute on: the rows' times move on, and the list is worked out again
  /// only if some order now stands elsewhere - come due, gone overdue.
  void _tick() {
    if (!mounted) return;
    final now = DateTime.now();
    final actions = widget.actions ?? const <ClinicalAction>[];
    final schedule = StandingSchedule.of(
      actions: actions,
      checks: widget.standingChecks,
      lastVitalsAt: widget.lastVitalsAt,
      now: now,
    );
    final moved = actions.any((a) {
      final f = _facts.of(a);
      return schedule.stateOf(a) != f.dueState ||
          schedule.standingOf(a) != f.standing ||
          isScheduledDraw(a, now) != f.awaitsDrawTime;
    });
    if (moved) setState(() => _clockMoved = true);
    _clockNow.value = now;
  }

  /// Whoever carries out nursing care acknowledges new orders.
  bool get _canAcknowledge =>
      Get.isRegistered<AuthController>() &&
      Get.find<AuthController>().can(AppPermissions.nursingCarePlans);

  /// Whoever holds the permission enters a verbal or telephone order, as
  /// enter_verbal_order requires.
  bool get _canEnterVerbalOrder =>
      Get.isRegistered<AuthController>() &&
      Get.find<AuthController>().can(AppPermissions.enterVerbalOrder);

  bool _acknowledging = false;

  Future<void> _acknowledgeAll(List<ClinicalAction> orders) async {
    setState(() => _acknowledging = true);
    try {
      final count = await Get.find<DatabaseService>()
          .acknowledgeOrders([for (final o in orders) o.id]);
      AppToast.success(
        'Orders acknowledged',
        count == 1 ? '1 new order acknowledged.' : '$count new orders acknowledged.',
        duration: const Duration(seconds: 2),
      );
    } catch (e) {
      AppToast.error('Orders not acknowledged', '$e'.replaceFirst('Bad state: ', ''));
    } finally {
      if (mounted) setState(() => _acknowledging = false);
    }
  }

  /// Whether the banner lists every new order, or the first few.
  bool _showAllUnseen = false;

  /// What nursing has not seen yet, for whoever acknowledges it: each new
  /// order by name, most pressing first, and one press to acknowledge them.
  /// Each row carries its own "New order" pill, for the doctor too.
  ///
  /// Only what the banner names is acknowledged. It used to name four and
  /// acknowledge them all, unseen: the rest are listed on "Show all", and
  /// until then the button acknowledges the four it shows.
  Widget _newOrdersBanner(List<ClinicalAction> unseen) {
    const firstFew = 4;
    final listed = _showAllUnseen ? unseen : unseen.take(firstFew).toList();
    final names = [for (final o in listed) o.title];
    final more = unseen.length - names.length;
    final label = unseen.length == 1
        ? 'Acknowledge'
        : more == 0
            ? 'Acknowledge all'
            : 'Acknowledge these ${listed.length}';
    return Container(
      key: const Key('new-orders-banner'),
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: newOrderColor.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: newOrderColor.withValues(alpha: 0.35)),
      ),
      child: Wrap(
        spacing: 12,
        runSpacing: 10,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Padding(
                  padding: EdgeInsets.only(top: 2),
                  child: Icon(LucideIcons.bellRing, size: 18, color: newOrderColor),
                ),
                const SizedBox(width: 10),
                Flexible(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        unseen.length == 1
                            ? '1 new order to acknowledge'
                            : '${unseen.length} new orders to acknowledge',
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        names.join(' · '),
                        key: const Key('new-orders-names'),
                        style: context.text.body,
                      ),
                      if (more > 0 || _showAllUnseen && unseen.length > firstFew)
                        TextButton(
                          key: const Key('new-orders-show-all'),
                          onPressed: () => setState(() => _showAllUnseen = !_showAllUnseen),
                          child: Text(more > 0 ? 'Show all ${unseen.length} (+$more more)' : 'Show fewer'),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          FilledButton.icon(
            key: const Key('acknowledge-all-button'),
            onPressed: _acknowledging ? null : () => _acknowledgeAll(listed),
            style: FilledButton.styleFrom(
              backgroundColor: newOrderColor,
              minimumSize: const Size(0, 44),
            ),
            icon: _acknowledging
                ? const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                  )
                : const Icon(LucideIcons.checkCheck, size: 16),
            label: Text(label),
          ),
        ],
      ),
    );
  }

  /// The ward releases held orders when the patient arrives; whoever placed
  /// them may too (release_orders).
  bool get _canRelease =>
      Get.isRegistered<AuthController>() &&
      (Get.find<AuthController>().can(AppPermissions.nursingCarePlans) ||
          Get.find<AuthController>().can(AppPermissions.createClinicalPlan));

  bool _releasing = false;

  Future<void> _releaseAll(List<ClinicalAction> held) async {
    setState(() => _releasing = true);
    try {
      final count =
          await Get.find<DatabaseService>().releaseOrders([for (final o in held) o.id]);
      AppToast.success(
        'Orders released',
        count == 1 ? '1 held order is now in force.' : '$count held orders are now in force.',
        duration: const Duration(seconds: 2),
      );
    } catch (e) {
      AppToast.error('Orders not released', '$e'.replaceFirst('Bad state: ', ''));
    } finally {
      if (mounted) setState(() => _releasing = false);
    }
  }

  /// Orders written to start later - post-op orders waiting for the patient
  /// to arrive - named, with what they wait for and one press to release
  /// them. They are in no status list until then, only under All.
  Widget _heldBanner(List<ClinicalAction> held) {
    final waitingFor = {
      for (final o in held)
        if (o.holdUntil?.trim().isNotEmpty ?? false) o.holdUntil!.trim(),
    };
    final names = [for (final o in held.take(4)) o.title];
    final more = held.length - names.length;
    final color = ActionStanding.held.color;
    return Container(
      key: const Key('held-orders-banner'),
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Wrap(
        spacing: 12,
        runSpacing: 10,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Icon(LucideIcons.pauseCircle, size: 18, color: color),
                ),
                const SizedBox(width: 10),
                Flexible(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        [
                          held.length == 1
                              ? '1 order held until released'
                              : '${held.length} orders held until released',
                          if (waitingFor.isNotEmpty) waitingFor.join(', '),
                        ].join(' · '),
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        [...names, if (more > 0) '+$more more'].join(' · '),
                        style: const TextStyle(fontSize: 13),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (_canRelease)
            FilledButton.icon(
              key: const Key('release-all-button'),
              onPressed: _releasing ? null : () => _releaseAll(held),
              style: FilledButton.styleFrom(
                backgroundColor: color,
                minimumSize: const Size(0, 44),
              ),
              icon: const Icon(LucideIcons.playCircle, size: 16),
              label: Text(held.length == 1 ? 'Release' : 'Release all'),
            ),
        ],
      ),
    );
  }

  /// Every create button here opens the plan or order form, which is gated
  /// on this permission - so the buttons are hidden without it.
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

  Color _statusColor(ActionFilter f) => switch (f) {
        ActionFilter.pending => const Color(0xFFD97706),
        ActionFilter.ongoing => const Color(0xFF2563EB),
        ActionFilter.done => const Color(0xFF059669),
        ActionFilter.all => const Color(0xFF475569),
      };

  IconData _statusIcon(ActionFilter f) => switch (f) {
        ActionFilter.pending => LucideIcons.clock,
        ActionFilter.ongoing => LucideIcons.activity,
        ActionFilter.done => LucideIcons.checkCircle2,
        ActionFilter.all => LucideIcons.layers,
      };

  /// Where the order sets are: the plan form, whose order-set row opens the
  /// picker. The orders-only form offers none yet, and neither form opens on
  /// the picker by itself, so this is one tap short of the picker.
  void _openOrderSets(BuildContext context) => ClinicalPlanFormView.open(
        context,
        encounterId: widget.encounterId,
        encounter: widget.encounter,
        patient: widget.patient,
      );

  /// The order form for orders placed outside any plan, on [section].
  void _openOrderForm(BuildContext context, {ActionCategory section = ActionCategory.laboratory}) {
    ClinicalPlanFormView.openOrders(
      context,
      encounterId: widget.encounterId,
      encounter: widget.encounter,
      patient: widget.patient,
      section: section,
    );
  }

  /// A button with a menu of order sections beside it: the press opens its
  /// form on the laboratory section, the menu on another. Two of the theme's
  /// filled buttons, joined, so it stands as high as the buttons beside it -
  /// it was drawn by hand, and stood apart from them.
  Widget _splitButton(
    BuildContext context, {
    required String keyPrefix,
    required String mainKey,
    required String label,
    required String tooltip,
    required void Function(ActionCategory section) onOpen,
    List<Widget> leadingMenuChildren = const [],
  }) {
    const corner = Radius.circular(AppRadius.button);
    return Row(
      key: Key('$keyPrefix-split-button'),
      mainAxisSize: MainAxisSize.min,
      children: [
        FilledButton.icon(
          key: Key(mainKey),
          onPressed: () => onOpen(ActionCategory.laboratory),
          style: FilledButton.styleFrom(
            shape: const RoundedRectangleBorder(
              borderRadius: BorderRadius.horizontal(left: corner),
            ),
          ),
          icon: const Icon(LucideIcons.plus, size: AppDimensions.iconSm),
          label: Text(label),
        ),
        const SizedBox(width: 1),
        MenuAnchor(
          menuChildren: [
            ...leadingMenuChildren,
            for (final section in ActionCategory.values.where((c) => c != ActionCategory.referral))
              MenuItemButton(
                key: Key('$keyPrefix-${section.name}'),
                leadingIcon: Icon(section.icon, size: AppDimensions.iconSm, color: section.color),
                onPressed: () => onOpen(section),
                child: Text(section.displayName),
              ),
          ],
          builder: (context, menu, _) => Tooltip(
            message: tooltip,
            child: FilledButton(
              key: Key('$keyPrefix-menu'),
              onPressed: () => menu.isOpen ? menu.close() : menu.open(),
              style: FilledButton.styleFrom(
                minimumSize: const Size(0, AppDimensions.buttonMinHeight),
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.smPlus),
                shape: const RoundedRectangleBorder(
                  borderRadius: BorderRadius.horizontal(right: corner),
                ),
              ),
              child: const Icon(LucideIcons.chevronDown, size: AppDimensions.iconMd),
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final surfaces = AppSurfaces.of(context);
    final facts = _ensureFacts();
    final actions = widget.actions;
    // Until there is an order or a plan, the tab offers only the ways to
    // place one.
    final hasOrders = widget.ordersError == null &&
        actions != null &&
        (actions.isNotEmpty || (widget.plans?.isNotEmpty ?? false));
    final counts = facts.categoryCounts(actions ?? const [], _statusFilter);

    final slivers = <Widget>[
      SliverToBoxAdapter(child: _header(context, surfaces, counts, hasOrders: hasOrders)),
      const SliverToBoxAdapter(child: SizedBox(height: AppSpacing.lg)),

      // Operated on without consent: a second doctor confirms it.
      SliverToBoxAdapter(child: PendingOverridesBanner(encounterId: widget.encounterId)),

      // Orders shown without their results' flags would read as normal.
      if (widget.ordersError == null &&
          (widget.labResultsError != null || widget.standingChecksError != null))
        SliverToBoxAdapter(
          child: Padding(
            key: const Key('orders-partial-error'),
            padding: const EdgeInsets.only(bottom: AppSpacing.lg),
            child: AppCard(
              child: AppErrorState(
                title: widget.labResultsError != null
                    ? 'Lab results could not be loaded'
                    : 'Standing-order checks could not be loaded',
                message: [
                  if (widget.labResultsError != null)
                    'Critical and abnormal values are not flagged below, and results '
                        'may be missing. Check the lab portal before acting on a lab.',
                  if (widget.standingChecksError != null)
                    'When standing orders were last done, and when they are next due, '
                        'may be wrong.',
                  'Reopen the chart when the connection is back.',
                ].join(' '),
              ),
            ),
          ),
        ),

      if (actions != null)
        if (actions.where((a) => a.isHeld).toList() case final held when held.isNotEmpty)
          SliverToBoxAdapter(child: _heldBanner(held)),

      if (_canAcknowledge && actions != null)
        if ((actions.where(awaitsAcknowledgement).toList()..sort(facts.worklist))
            case final unseen when unseen.isNotEmpty)
          SliverToBoxAdapter(child: _newOrdersBanner(unseen)),

      // Plan cards list their orders from the encounter's, so the plan view
      // waits for both lists - unless one could not be loaded, which is
      // said, not waited on.
      if (widget.ordersError != null)
        SliverToBoxAdapter(
          child: AppCard(
            key: const Key('orders-load-error'),
            child: AppErrorState(
              title: 'Orders could not be loaded',
              message: 'This encounter\'s plans and orders did not load, so nothing is '
                  'shown rather than a list that may be missing orders. Reopen the '
                  'chart when the connection is back. '
                  '(${'${widget.ordersError}'.replaceFirst('Bad state: ', '')})',
            ),
          ),
        )
      else if (_selectedViewMode == 'plans')
        ...(widget.plans == null || actions == null
            ? [SliverToBoxAdapter(child: _loading())]
            : _planSlivers(context, surfaces, widget.plans!, actions))
      else
        ...(actions == null
            ? [SliverToBoxAdapter(child: _loading())]
            : _actionSlivers(context, surfaces, actions)),
    ];

    // The tab scrolls itself, and builds its rows only as they come into
    // view: it used to be one long column inside the chart's scroll view,
    // every row of every section built at once.
    return CustomScrollView(
      key: const Key('orders-scroll'),
      slivers: [
        SliverLayoutBuilder(
          builder: (context, constraints) {
            final padding = widget.padding.resolve(Directionality.of(context));
            final max = widget.maxContentWidth;
            final side = max == null
                ? 0.0
                : math.max(0.0, (constraints.crossAxisExtent - padding.horizontal - max) / 2);
            return SliverPadding(
              padding: padding.add(EdgeInsets.symmetric(horizontal: side)),
              sliver: SliverMainAxisGroup(slivers: slivers),
            );
          },
        ),
      ],
    );
  }

  /// The title, the ways to place an order, and - once there are orders -
  /// the toolbar that chooses which are shown.
  Widget _header(
    BuildContext context,
    AppSurfaces surfaces,
    Map<ActionCategory, int> counts, {
    required bool hasOrders,
  }) {
    return // Modern Command Header & KPI Ribbon Card.
    Container(
      decoration: BoxDecoration(
        color: surfaces.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: surfaces.border),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 10,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // The title, and what may be started from here.
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            child: SizedBox(
              width: double.infinity,
              child: Wrap(
                spacing: 12,
                runSpacing: 8,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(LucideIcons.clipboardCheck, color: AppTheme.action, size: 20),
                      SizedBox(width: 8),
                      // Wraps on a phone at a large text size.
                      Flexible(
                        child: Text(
                          'Orders & Plan',
                          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17),
                        ),
                      ),
                    ],
                  ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      // One order, or a few, outside any plan: what is
                      // placed most. A plan is for a round's worth.
                      if (_canCreatePlan)
                        _splitButton(
                          context,
                          keyPrefix: 'quick-order',
                          mainKey: 'quick-order-main-button',
                          label: 'Order',
                          tooltip: 'Order from a specific category',
                          onOpen: (section) => _openOrderForm(context, section: section),
                          // A round's worth at once, from an order set.
                          leadingMenuChildren: [
                            MenuItemButton(
                              key: const Key('quick-order-order-set'),
                              leadingIcon: const Icon(
                                LucideIcons.libraryBig,
                                size: AppDimensions.iconSm,
                              ),
                              onPressed: () => _openOrderSets(context),
                              child: const Text('Order set'),
                            ),
                            const Divider(height: 1),
                          ],
                        ),
                      // A plan is chosen as a whole, in its form, which has
                      // its own section tabs: no menu of sections here.
                      if (_canCreatePlan)
                        OutlinedButton.icon(
                          key: const Key('new-plan-button'),
                          onPressed: () => _openCreatePlanDialog(context),
                          icon: const Icon(LucideIcons.clipboardList, size: AppDimensions.iconSm),
                          label: const Text('New plan'),
                        ),
                      // The ward writes down what a doctor orders by voice
                      // or telephone, for that doctor to cosign. The
                      // theme's outlined button, as New plan beside it.
                      if (_canEnterVerbalOrder)
                        OutlinedButton.icon(
                          key: const Key('verbal-order-button'),
                          // Refused, with a word why, when the chart has
                          // no patient to enter it on.
                          onPressed: () => enterVerbalOrderDialog(
                            context,
                            encounterId: widget.encounterId,
                            patientId:
                                widget.patient?.id ?? widget.encounter?.patientId ?? '',
                            patient: widget.patient,
                            encounter: widget.encounter,
                          ),
                          icon: const Icon(LucideIcons.phoneCall, size: AppDimensions.iconSm),
                          label: const Text('Verbal order'),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),

          // One toolbar: which orders, grouped how, of what kind, and a
          // search. It wraps on a phone; it used to take three rows
          // before the first order. Nothing to filter on an empty tab:
          // it shows only the ways to place the first order.
          if (hasOrders) ...[
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: SizedBox(
              width: double.infinity,
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  for (final f in ActionFilter.values)
                    ChoiceChip(
                      avatar: Icon(
                        _statusIcon(f),
                        size: 14,
                        color: _statusFilter == f ? Colors.white : _statusColor(f),
                      ),
                      label: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Flexible(
                            child: Text(
                              f.label,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: _statusFilter == f ? Colors.white : null,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                            decoration: BoxDecoration(
                              color: (_statusFilter == f ? Colors.white : _statusColor(f))
                                  .withValues(alpha: 0.18),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              '${(widget.actions ?? const []).where((a) => _facts.admits(f, a)).length}',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                color: _statusFilter == f ? Colors.white : _statusColor(f),
                              ),
                            ),
                          ),
                        ],
                      ),
                      selected: _statusFilter == f,
                      // The chosen filter keeps its hue under the pointer
                      // (Material dropped it on hover, leaving white text
                      // on white) and its own icon, not a checkmark; one
                      // not chosen tints in its hue as it is hovered.
                      showCheckmark: false,
                      color: WidgetStateProperty.resolveWith(
                        (states) => states.contains(WidgetState.selected)
                            ? _statusColor(f)
                            : states.contains(WidgetState.hovered)
                                ? AppColors.tint(_statusColor(f))
                                : null,
                      ),
                      side: BorderSide(
                        color: _statusFilter == f ? _statusColor(f) : surfaces.border,
                      ),
                      onSelected: (_) => setState(() {
                        _statusFilter = f;
                        _clearSelection();
                        // Cards the clinician has not opened or closed open
                        // as this filter opens them.
                        _planOpenByDefault.clear();
                      }),
                    ),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 240),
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
                        setState(() {
                          _selectedViewMode = val;
                          _batchMode = false;
                          _selectedActionIds.clear();
                        });
                      },
                    ),
                  ),
                  // How much of each order to show: every detail, or one
                  // dense row each, for scanning a long list. Icons, each
                  // named in its tooltip.
                  SizedBox(
                    width: 104,
                    child: AppTabBar<bool>(
                      tabKey: const Key('order-density-toggle'),
                      selectedValue: _compact,
                      items: [
                        _densityTab(false, 'Full list', LucideIcons.rows2),
                        _densityTab(true, 'Compact list', LucideIcons.rows4),
                      ],
                      onSelected: _setCompact,
                    ),
                  ),
                  if (_selectedViewMode == 'actions') _categoryFilter(surfaces, counts),
                  ConstrainedBox(
                    constraints: const BoxConstraints(minWidth: 140, maxWidth: 220),
                    child: Container(
                      // 38px at 100%; taller, not clipped, as the text grows.
                      constraints: const BoxConstraints(minHeight: 38),
                      decoration: BoxDecoration(
                        color: surfaces.inset,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: surfaces.border),
                      ),
                      child: TextField(
                        key: const Key('orders-search-field'),
                        controller: _searchController,
                        onChanged: (val) => setState(() {
                          _searchQuery = val;
                          _clearSelection();
                        }),
                        style: const TextStyle(fontSize: 13),
                        decoration: InputDecoration(
                          isDense: true,
                          prefixIconConstraints: _fieldIconBox(context, 36),
                          suffixIconConstraints: _fieldIconBox(context, 36),
                          hintText: 'Search orders, plans...',
                          hintStyle: TextStyle(fontSize: 13, color: surfaces.mutedText),
                          prefixIcon:
                              Icon(LucideIcons.search, size: 16, color: surfaces.mutedText),
                          suffixIcon: _searchQuery.isNotEmpty
                              ? IconButton(
                                  icon: const Icon(LucideIcons.x, size: 14),
                                  onPressed: () {
                                    _searchController.clear();
                                    setState(() {
                                      _searchQuery = '';
                                      _clearSelection();
                                    });
                                  },
                                )
                              : null,
                          border: InputBorder.none,
                          contentPadding:
                              const EdgeInsets.symmetric(vertical: 9, horizontal: 8),
                        ),
                      ),
                    ),
                  ),
                  if (_selectedViewMode == 'actions')
                    OutlinedButton.icon(
                      key: const Key('batch-mode-toggle'),
                      onPressed: () {
                        setState(() {
                          _batchMode = !_batchMode;
                          if (!_batchMode) {
                            _selectedActionIds.clear();
                          }
                        });
                      },
                      icon: Icon(
                        _batchMode ? LucideIcons.x : LucideIcons.checkCheck,
                        size: 16,
                        color: _batchMode ? AppTheme.action : surfaces.mutedText,
                      ),
                      label: Text(
                        _batchMode ? 'Done' : 'Batch actions',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: _batchMode ? AppTheme.action : null,
                        ),
                      ),
                      style: OutlinedButton.styleFrom(
                        backgroundColor:
                            _batchMode ? AppTheme.action.withValues(alpha: 0.08) : null,
                        side: BorderSide(
                          color: _batchMode ? AppTheme.action : surfaces.border,
                        ),
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        minimumSize: const Size(0, 38),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                    ),
                ],
              ),
            ),
          ),
          ],
        ],
      ),
    );
  }

  /// Which kind of order the list shows, each kind with how many the status
  /// filter holds - a menu in the toolbar, where it used to be a row of its
  /// own. A kind with none is left out unless it is the one chosen.
  Widget _categoryFilter(AppSurfaces surfaces, Map<ActionCategory, int> counts) {
    final total = counts.values.fold(0, (a, b) => a + b);
    final chosen = _selectedCategoryFilter;
    return PopupMenuButton<String>(
      key: const Key('category-filter'),
      tooltip: 'Order type',
      onSelected: (v) => setState(() {
        _selectedCategoryFilter =
            v == 'all' ? null : ActionCategory.values.firstWhere((c) => c.name == v);
        _clearSelection();
      }),
      itemBuilder: (_) => [
        PopupMenuItem<String>(
          key: const Key('category-chip-all'),
          value: 'all',
          child: Text('All types · $total'),
        ),
        for (final cat in ActionCategory.values
            .where((c) => c != ActionCategory.referral)
            .where((c) => counts.containsKey(c) || chosen == c))
          PopupMenuItem<String>(
            key: Key('category-chip-${cat.name}'),
            value: cat.name,
            child: Row(
              children: [
                Icon(cat.icon, size: 16, color: cat.color),
                const SizedBox(width: 10),
                Flexible(child: Text('${cat.displayName} · ${counts[cat] ?? 0}')),
              ],
            ),
          ),
      ],
      child: Container(
        constraints: const BoxConstraints(minHeight: 38),
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: chosen?.color.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: chosen?.color ?? surfaces.border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(chosen?.icon ?? LucideIcons.layers, size: 16, color: chosen?.color ?? surfaces.mutedText),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                chosen == null
                    ? 'All types · $total'
                    : '${chosen.displayName} · ${counts[chosen] ?? 0}',
                key: const Key('category-filter-label'),
                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
              ),
            ),
            const SizedBox(width: 4),
            Icon(LucideIcons.chevronDown, size: 14, color: surfaces.mutedText),
          ],
        ),
      ),
    );
  }

  Widget _loading() => const Center(
        child: Padding(
          padding: EdgeInsets.all(32),
          child: CircularProgressIndicator(),
        ),
      );

  Widget _nothingMatches(AppSurfaces surfaces, String message) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(40),
        decoration: BoxDecoration(
          color: surfaces.card,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: surfaces.border),
        ),
        child: Center(
          child: _searchQuery.isNotEmpty
              ? Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(LucideIcons.searchX, size: 36, color: surfaces.faintIcon),
                    const SizedBox(height: 12),
                    Text(
                      'No orders matching "$_searchQuery"',
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Try changing your search keywords or clearing the category and status filters.',
                      style: TextStyle(fontSize: 12, color: surfaces.mutedText),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 12),
                    TextButton.icon(
                      onPressed: () {
                        _searchController.clear();
                        setState(() {
                          _searchQuery = '';
                          _clearSelection();
                        });
                      },
                      icon: const Icon(LucideIcons.x, size: 14),
                      label: const Text('Clear search'),
                    ),
                  ],
                )
              : Text(
                  message,
                  style: TextStyle(color: surfaces.mutedText),
                ),
        ),
      );

  /// Takes each step in turn and says what did not happen, and why. Every
  /// failure used to be swallowed under "Batch complete", even none of five.
  /// Orders not updated stay ticked, so they can be tried again or opened.
  Future<void> _runBatch(List<(ClinicalAction, ActionStep)> steps) async {
    setState(() => _isExecutingBatch = true);
    final failed = <(ClinicalAction, String)>[];
    for (final (act, step) in steps) {
      try {
        if (!await OrderRow.executeStep(act, step)) {
          failed.add((act, 'nothing to do from here'));
        }
      } catch (e) {
        // The server's words: it knows whose step this was.
        failed.add((act, '$e'.replaceFirst('Bad state: ', '')));
      }
    }
    if (!mounted) return;
    setState(() {
      _isExecutingBatch = false;
      _selectedActionIds
        ..clear()
        ..addAll(failed.map((f) => f.$1.id));
      if (failed.isEmpty) _batchMode = false;
    });

    final done = steps.length - failed.length;
    if (failed.isEmpty) {
      AppToast.success(
        'Batch complete',
        'Advanced $done of ${steps.length} orders.',
        duration: const Duration(seconds: 2),
      );
      return;
    }
    final why = failed.map((f) => '${f.$1.title}: ${f.$2}').join('\n');
    if (done == 0) {
      AppToast.error('No orders updated', why);
    } else {
      AppToast.warning('Advanced $done of ${steps.length} orders', 'Not updated:\n$why');
    }
  }

  /// Whether [step] on [a] may be swept up in a batch. Discontinuing,
  /// cancelling, releasing a held order and cosigning are each asked order
  /// by order: a cosign attests to one doctor's order, a release puts an
  /// order in force. A timed draw not yet due is never marked drawn in a
  /// batch: drawn early, it is asked about on its own row.
  bool _batchable(ClinicalAction a, ActionStep step) {
    switch (step.kind) {
      case ActionStepKind.status:
      case ActionStepKind.review:
      case ActionStepKind.check:
      case ActionStepKind.acknowledge:
        return step.toStatus != ActionStep.discontinue.toStatus;
      case ActionStepKind.specimen:
        return !(step.toStage == LabSpecimenStage.collected && isScheduledDraw(a, DateTime.now()));
      case ActionStepKind.release:
      case ActionStepKind.cosign:
      case ActionStepKind.discontinue:
      case ActionStepKind.cancelOrder:
      case ActionStepKind.discharge:
      case ActionStepKind.dossier:
      case ActionStepKind.completeFollowUp:
      case ActionStepKind.cancelFollowUp:
      case ActionStepKind.stopSeries:
        return false;
    }
  }

  /// Asks before a batch runs: each order by name, and the step it will
  /// take. True when the clinician goes ahead.
  Future<bool> _confirmBatch(List<(ClinicalAction, ActionStep)> steps) async {
    final sure = await showAppDialog<bool>(
      context: context,
      builder: (ctx) => AppDialog(
        key: const Key('batch-confirm-dialog'),
        title: steps.length == 1 ? 'Update 1 order?' : 'Update ${steps.length} orders?',
        subtitle: 'Each order below takes the step beside it.',
        icon: LucideIcons.listChecks,
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Go back'),
          ),
          FilledButton(
            key: const Key('batch-confirm'),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(steps.length == 1 ? 'Update 1 order' : 'Update ${steps.length} orders'),
          ),
        ],
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (a, step) in steps)
              Padding(
                key: Key('batch-confirm-item-${a.id}'),
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(a.actionCategory.icon,
                        size: AppDimensions.iconSm, color: a.actionCategory.color),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(child: Text(a.title, style: ctx.text.body)),
                    const SizedBox(width: AppSpacing.sm),
                    AppBadge(label: step.label, color: ctx.colors.accent),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
    return sure == true;
  }

  /// A change of filter or search starts the selection afresh, so nothing
  /// ticked out of sight is carried along.
  void _clearSelection() => _selectedActionIds.clear();

  Widget _buildBatchActionBar(
    BuildContext context,
    AppSurfaces surfaces,
    List<ClinicalAction> visibleActions,
  ) {
    // Only what is on screen counts: an order that has left the list since it
    // was ticked - its status moved on - is neither counted nor advanced.
    final selectedActions = visibleActions
        .where((a) => _selectedActionIds.contains(a.id))
        .toList();
    final allSelected = selectedActions.length == visibleActions.length;
    final actionable = <(ClinicalAction, ActionStep)>[];
    var criticalHeldBack = 0;
    for (final a in selectedActions) {
      final step = _facts.of(a).step;
      if (step == null || !_batchable(a, step)) continue;
      // A critical value is read and acted on one at a time, never signed
      // off unseen among a dozen normal ones.
      if (step.kind == ActionStepKind.review && _awaitsCriticalReview(a)) {
        criticalHeldBack++;
        continue;
      }
      actionable.add((a, step));
    }

    String advanceLabel = 'Advance (${actionable.length})';
    if (actionable.isNotEmpty) {
      final firstLabel = actionable.first.$2.label;
      if (actionable.every((item) => item.$2.label == firstLabel)) {
        advanceLabel = '$firstLabel (${actionable.length})';
      }
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: AppTheme.action.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppTheme.action.withValues(alpha: 0.3)),
      ),
      child: Row(
        children: [
          Icon(LucideIcons.checkSquare, size: 18, color: AppTheme.action),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${selectedActions.length} of ${visibleActions.length} selected',
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                  ),
                ),
                if (criticalHeldBack > 0)
                  Text(
                    criticalHeldBack == 1
                        ? '1 critical result is reviewed on its own'
                        : '$criticalHeldBack critical results are reviewed one by one',
                    key: const Key('batch-critical-held-back'),
                    style: TextStyle(
                      fontSize: 12,
                      color: LabResultFlag.criticalHigh.color,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
              ],
            ),
          ),
          TextButton(
            key: const Key('batch-select-all-button'),
            onPressed: () {
              setState(() {
                if (allSelected) {
                  _selectedActionIds.clear();
                } else {
                  _selectedActionIds.addAll(visibleActions.map((a) => a.id));
                }
              });
            },
            child: Text(
              allSelected ? 'Deselect all' : 'Select all',
              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
            ),
          ),
          const SizedBox(width: 8),
          ElevatedButton.icon(
            key: const Key('batch-advance-button'),
            onPressed: actionable.isEmpty || _isExecutingBatch
                ? null
                : () async {
                    if (await _confirmBatch(actionable) && mounted) {
                      await _runBatch(actionable);
                    }
                  },
            icon: _isExecutingBatch
                ? const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Icon(LucideIcons.play, size: 15),
            label: Text(
              _isExecutingBatch ? 'Updating...' : advanceLabel,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold),
            ),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.action,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            ),
          ),
        ],
      ),
    );
  }

  /// Nothing has been ordered on this encounter yet, in either view.
  Widget _noOrdersYet(BuildContext context, AppSurfaces surfaces) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(40),
      decoration: BoxDecoration(
        color: surfaces.card,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        children: [
          Icon(LucideIcons.clipboardList, size: 48, color: surfaces.faintIcon),
          const SizedBox(height: 12),
          Text(
            'No orders yet',
            key: const Key('no-orders-yet'),
            style: context.text.cardTitle,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: AppSpacing.xsPlus),
          // The ways in are the buttons above, and only they: the empty tab
          // used to offer Order and Start a plan twice, under a toolbar of
          // filters with nothing to filter.
          Text(
            _canCreatePlan
                ? 'Place an order on its own, an order set, or start a plan to group '
                    'a round\'s laboratory, imaging, medication and care orders, '
                    'from the buttons above.'
                : 'Orders placed on this encounter will show here.',
            textAlign: TextAlign.center,
            style: context.text.bodySmall,
          ),
        ],
      ),
    );
  }

  /// Whether each plan's card is open, as the clinician left it: kept by
  /// plan, so a filter change or a card scrolled out of view and back opens
  /// it as it was. Cards used to be keyed by the filter too, so every change
  /// of filter closed and reopened each one, and its medication log.
  final Map<String, bool> _planOpen = {};

  /// How each card first opened under the current filter, until the
  /// clinician opens or closes it: under All the first plan only, under any
  /// other filter every plan, which then lists only the orders it shows.
  final Map<String, bool> _planOpenByDefault = {};

  bool _isPlanOpen(String planId, {required bool first}) =>
      _planOpen[planId] ??
      _planOpenByDefault.putIfAbsent(
        planId,
        () => _statusFilter != ActionFilter.all || first,
      );

  /// The plans the view lists, most pressing first, and what they were
  /// worked out from.
  List<ClinicalPlan>? _shownPlans;
  Object? _shownPlansKey;

  List<ClinicalPlan> _plansShown(List<ClinicalPlan> allPlans, List<ClinicalAction> actions) {
    final key = (allPlans, _facts, _statusFilter, _searchQuery);
    final last = _shownPlansKey;
    if (_shownPlans != null &&
        last is (Object?, Object?, Object?, Object?) &&
        identical(last.$1, key.$1) &&
        identical(last.$2, key.$2) &&
        last.$3 == key.$3 &&
        last.$4 == key.$4) {
      return _shownPlans!;
    }
    _shownPlansKey = key;

    // A filter chooses orders, not plans: a plan shows when some order in it
    // matches, and its card then lists only those.
    final withShown = _statusFilter == ActionFilter.all
        ? null
        : {
            for (final a in actions)
              if (_facts.admits(_statusFilter, a)) a.planId,
          };
    var shown = withShown == null
        ? allPlans
        : allPlans.where((p) => withShown.contains(p.id)).toList();

    // Search query filter across plans & their contained orders.
    if (_searchQuery.trim().isNotEmpty) {
      final q = _searchQuery.trim().toLowerCase();
      shown = shown.where((p) {
        final titleMatch = p.title.toLowerCase().contains(q);
        final summaryMatch = p.summary?.toLowerCase().contains(q) ?? false;
        final typeMatch = p.planType.displayName.toLowerCase().contains(q);
        final hasOrderMatch = actions.any((a) =>
            a.planId == p.id &&
            (a.title.toLowerCase().contains(q) ||
             (a.description?.toLowerCase().contains(q) ?? false) ||
             a.actionCategory.displayName.toLowerCase().contains(q)));
        return titleMatch || summaryMatch || typeMatch || hasOrderMatch;
      }).toList();
    }

    // Most pressing first, as the list of every order runs: the plan with a
    // critical result nobody has read, or a STAT order, above a routine one.
    return _shownPlans = _facts.plansByUrgency(shown, actions, _statusFilter);
  }

  List<Widget> _planSlivers(
    BuildContext context,
    AppSurfaces surfaces,
    List<ClinicalPlan> allPlans,
    List<ClinicalAction> actions,
  ) {
    if (allPlans.isEmpty && actions.isEmpty) {
      return [SliverToBoxAdapter(child: _noOrdersYet(context, surfaces))];
    }

    final plans = _plansShown(allPlans, actions);
    if (plans.isEmpty) {
      return [
        SliverToBoxAdapter(
          child: _nothingMatches(
            surfaces,
            _searchQuery.isNotEmpty
                ? 'No plans matching "$_searchQuery".'
                : 'No ${_statusFilter.label.toLowerCase()} orders in any plan.',
          ),
        ),
      ];
    }

    final indexOf = {for (final (i, p) in plans.indexed) p.id: i};
    return [
      SliverList.builder(
        itemCount: plans.length,
        // A card keeps its place as plans arrive above it.
        findChildIndexCallback: (key) => key is ValueKey<String> ? indexOf[key.value] : null,
        itemBuilder: (context, i) {
          final plan = plans[i];
          return ClinicalPlanCard(
            key: ValueKey(plan.id),
            plan: plan,
            expanded: _isPlanOpen(plan.id, first: i == 0),
            onExpandedChanged: (open) => setState(() => _planOpen[plan.id] = open),
            filter: _statusFilter,
            encounterActions: actions,
            plans: allPlans,
            patient: widget.patient,
            encounter: widget.encounter,
            labResults: widget.labResults,
            schedule: _schedule,
            facts: _facts,
            clock: _clockNow,
            compactOrders: _compact,
          );
        },
      ),
    ];
  }

  /// A result nobody has signed off whose latest entry holds a critical value.
  bool _awaitsCriticalReview(ClinicalAction a) => _facts.of(a).criticalUnread;

  /// A timed lab draw not yet due: the 06:00 bloods, at 22:00.
  bool _isScheduled(ClinicalAction a) => _facts.of(a).awaitsDrawTime;

  bool _isNeedsAttention(ClinicalAction a) {
    final f = _facts.of(a);
    if (f.isClosed || a.isHeld || f.awaitsDrawTime) return false;
    if (f.criticalUnread) return true;
    // A refused specimen is a redraw somebody has to do.
    if (a is LabActionOrder && a.isRejected) return true;
    if (f.isOverdue) return true;
    // A standing order in force is carried out round after round: urgent
    // or not, it waits under way until it falls due, rather than sitting
    // here for as long as it stands.
    if (isStandingOrder(a) && f.standing == ActionStanding.ongoing) return false;
    // STAT ranks above urgent, so it cannot wait below it.
    return a.priority.level >= ActionPriority.urgent.level;
  }

  /// The one name and description of the section above the rest, in the
  /// All and Pending lists alike. Pending used to call it "Immediate
  /// Attention" and promise every unread result, where only critical ones
  /// are in it.
  static const _needsAttentionTitle = 'Needs Attention';
  static const _needsAttentionSubtitle =
      'Emergency, STAT or urgent orders, overdue standing orders, and critical results not yet reviewed';

  /// One section of the list as a card: its heading, then its rows, each
  /// built only as it scrolls into view.
  Widget _orderSection({
    required BuildContext context,
    required AppSurfaces surfaces,
    required String title,
    required IconData icon,
    required Color accentColor,
    required List<ClinicalAction> actions,
    String? subtitle,
  }) {
    final indexOf = {for (final (i, a) in actions.indexed) a.id: i};
    return SliverPadding(
      key: Key('order-section-$title'),
      padding: const EdgeInsets.only(bottom: 16),
      sliver: DecoratedSliver(
        decoration: BoxDecoration(
          color: surfaces.card,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: surfaces.border),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.02),
              blurRadius: 8,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        sliver: SliverMainAxisGroup(
          slivers: [
            SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(6),
                          decoration: BoxDecoration(
                            color: accentColor.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Icon(icon, size: 16, color: accentColor),
                        ),
                        const SizedBox(width: 10),
                        // Title, count and what the section holds on one line where
                        // they fit; on a phone or at a large text size they wrap,
                        // the description whole rather than cut off.
                        Expanded(
                          child: Wrap(
                            spacing: 8,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                title,
                                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                decoration: BoxDecoration(
                                  color: accentColor.withValues(alpha: 0.12),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Text(
                                  '${actions.length}',
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 12,
                                    color: accentColor,
                                  ),
                                ),
                              ),
                              if (subtitle != null)
                                Text(
                                  subtitle,
                                  style: TextStyle(fontSize: 12, color: surfaces.mutedText),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Divider(height: 1),
                ],
              ),
            ),
            SliverList.separated(
              itemCount: actions.length,
              findItemIndexCallback: (key) => key is ValueKey<String> ? indexOf[key.value] : null,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (context, idx) {
                final act = actions[idx];
                return OrderRow(
                  key: ValueKey(act.id),
                  action: act,
                  patient: widget.patient,
                  encounter: widget.encounter,
                  labResults: widget.labResults,
                  schedule: _schedule,
                  facts: _facts.of(act),
                  clock: _clockNow,
                  compact: _compact,
                  isSelectable: _batchMode,
                  isSelected: _selectedActionIds.contains(act.id),
                  onSelected: (val) {
                    setState(() {
                      if (val == true) {
                        _selectedActionIds.add(act.id);
                      } else {
                        _selectedActionIds.remove(act.id);
                      }
                    });
                  },
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  /// The orders the list shows, most pressing first, and what they were
  /// worked out from: filtered and sorted once per change, not each build.
  List<ClinicalAction>? _shownActions;
  Object? _shownActionsKey;

  List<ClinicalAction> _actionsShown(List<ClinicalAction> all) {
    final key = (_facts, _selectedCategoryFilter, _statusFilter, _searchQuery);
    final last = _shownActionsKey;
    if (_shownActions != null &&
        last is (Object?, Object?, Object?, Object?) &&
        identical(last.$1, key.$1) &&
        last.$2 == key.$2 &&
        last.$3 == key.$3 &&
        last.$4 == key.$4) {
      return _shownActions!;
    }
    _shownActionsKey = key;

    var actions = all;
    if (_selectedCategoryFilter != null) {
      actions = actions.where((a) => filterCategory(a) == _selectedCategoryFilter).toList();
    }

    // Status filter
    actions = actions.where((a) => _facts.admits(_statusFilter, a)).toList();

    // Search query filter
    if (_searchQuery.trim().isNotEmpty) {
      final q = _searchQuery.trim().toLowerCase();
      actions = actions.where((a) {
        final titleMatch = a.title.toLowerCase().contains(q);
        final descMatch = a.description?.toLowerCase().contains(q) ?? false;
        final catMatch = a.actionCategory.displayName.toLowerCase().contains(q);
        final priMatch = a.priority.displayName.toLowerCase().contains(q);
        final reqMatch = a.requestedBy.toLowerCase().contains(q);
        final statusMatch = statusLabel(a).toLowerCase().contains(q);
        return titleMatch || descMatch || catMatch || priMatch || reqMatch || statusMatch;
      }).toList();
    }

    // Sort: critical unread first, then by urgency & age
    return _shownActions = actions.toList()..sort(_facts.worklist);
  }

  List<Widget> _actionSlivers(
    BuildContext context,
    AppSurfaces surfaces,
    List<ClinicalAction> all,
  ) {
    if (all.isEmpty && (widget.plans?.isEmpty ?? true)) {
      return [SliverToBoxAdapter(child: _noOrdersYet(context, surfaces))];
    }

    final actions = _actionsShown(all);
    if (actions.isEmpty) {
      return [
        SliverToBoxAdapter(
          child: _nothingMatches(
            surfaces,
            _searchQuery.isNotEmpty
                ? 'No orders matching "$_searchQuery".'
                : _statusFilter == ActionFilter.pending && _selectedCategoryFilter == null
                    ? 'Nothing is waiting to be done.'
                    : 'No matching orders.',
          ),
        ),
      ];
    }

    Widget section(
      String title,
      IconData icon,
      Color accent,
      String subtitle,
      List<ClinicalAction> rows,
    ) =>
        _orderSection(
          context: context,
          surfaces: surfaces,
          title: title,
          icon: icon,
          accentColor: accent,
          subtitle: subtitle,
          actions: rows,
        );

    final batchBar = [
      if (_batchMode) SliverToBoxAdapter(child: _buildBatchActionBar(context, surfaces, actions)),
    ];

    if (_statusFilter == ActionFilter.all) {
      final needsAttention = <ClinicalAction>[];
      final completed = <ClinicalAction>[];
      final held = <ClinicalAction>[];
      final scheduled = <ClinicalAction>[];
      final active = <ClinicalAction>[];
      for (final a in actions) {
        final attention = _isNeedsAttention(a);
        final closed = _facts.of(a).isClosed;
        if (attention) needsAttention.add(a);
        if (closed) completed.add(a);
        if (a.isHeld) held.add(a);
        if (_isScheduled(a)) scheduled.add(a);
        if (!attention && !closed && !a.isHeld && !_isScheduled(a)) active.add(a);
      }
      scheduled.sort(
        (a, b) => (a as LabActionOrder).drawAt!.compareTo((b as LabActionOrder).drawAt!),
      );

      return [
        ...batchBar,
        if (needsAttention.isNotEmpty)
          section(_needsAttentionTitle, LucideIcons.alertTriangle, const Color(0xFFDC2626),
              _needsAttentionSubtitle, needsAttention),
        if (active.isNotEmpty)
          section('Active Orders', LucideIcons.clock, const Color(0xFF2563EB),
              'In progress or pending execution', active),
        if (scheduled.isNotEmpty)
          section('Scheduled Draws', LucideIcons.calendarClock, ActionStanding.scheduled.color,
              'Timed for later; each comes due shortly before its time', scheduled),
        if (held.isNotEmpty)
          section('Held Until Released', LucideIcons.pauseCircle, ActionStanding.held.color,
              'Written to start later, not yet in force', held),
        if (completed.isNotEmpty)
          section('Completed & History', LucideIcons.checkCircle2, const Color(0xFF059669),
              'Signed off, performed, or cancelled', completed),
      ];
    }

    if (_statusFilter == ActionFilter.pending) {
      final urgentPending = actions.where(_isNeedsAttention).toList();
      final regularPending = actions.where((a) => !_isNeedsAttention(a)).toList();

      return [
        ...batchBar,
        if (urgentPending.isNotEmpty)
          section(_needsAttentionTitle, LucideIcons.alertTriangle, const Color(0xFFDC2626),
              _needsAttentionSubtitle, urgentPending),
        if (regularPending.isNotEmpty)
          section('Pending Orders', LucideIcons.clock, const Color(0xFFD97706),
              'Waiting to be performed or collected', regularPending),
      ];
    }

    if (_statusFilter == ActionFilter.ongoing) {
      return [
        ...batchBar,
        section('Ongoing Clinical Actions', LucideIcons.activity, const Color(0xFF2563EB),
            'Currently in progress or continuous monitoring', actions),
      ];
    }

    return [
      ...batchBar,
      section('Completed Orders', LucideIcons.checkCircle2, const Color(0xFF059669),
          'Performed, reviewed, or closed', actions),
    ];
  }
}

/// The box a compact field's prefix or suffix icon sits in: the usual
/// density-adjusted width, and exactly [height] tall, so the icon does not
/// force a 40/48px row. The field then keeps its designed height at 100% text
/// and only grows when the text does.
BoxConstraints _fieldIconBox(BuildContext context, double height) =>
    BoxConstraints(
      minWidth: kMinInteractiveDimension +
          Theme.of(context).visualDensity.baseSizeAdjustment.dx,
      minHeight: height,
      maxHeight: height,
    );
