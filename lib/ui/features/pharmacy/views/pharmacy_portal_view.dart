import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../app/routes/app_links.dart';
import '../../../../app/routes/app_routes.dart';
import '../../../../data/models/app_permissions.dart';
import '../../../../data/models/clinical_action_models.dart';
import '../../../../data/models/clinical_service.dart';
import '../../../../data/models/drug_daily_total.dart';
import '../../../../data/models/drug_product.dart';
import '../../../../data/models/patient.dart';
import '../../../../data/models/pharmacy_queue.dart';
import '../../../../data/models/pharmacy_stock.dart';
import '../../../widgets/allergy_banner_chip.dart';
import '../../auth/controllers/auth_controller.dart';
import '../../patient/controllers/patient_controller.dart';
import '../controllers/pharmacy_controller.dart';
import 'pharmacy_discharges_view.dart';
import 'pharmacy_reports_view.dart';
import 'pharmacy_requisitions_view.dart';
import 'pharmacy_stock_view.dart';
import '../../patient/widgets/witness_badge_check.dart';
import '../../dashboard/widgets/drug_formulary_panel.dart';
import '../../dashboard/widgets/fluid_formulary_panel.dart';
import '../../dashboard/widgets/allergen_catalog_panel.dart';
import '../../../../data/models/prescription.dart';
import 'pharmacy_prescriptions_view.dart';
import 'package:icrc_fieldhospital/ui/design_system/design_system.dart';
import '../../workspace/widgets/remembers_portal_view.dart';

String _qty(double v) => v == v.roundToDouble() ? v.toInt().toString() : v.toString();

enum _PortalView {
  queue,
  prescriptions,
  discharges,
  stock,
  requisitions,
  reports,
  log,
  formulary;

  String get slug => switch (this) {
        _PortalView.queue => 'queue',
        _PortalView.prescriptions => 'prescriptions',
        _PortalView.discharges => 'discharges',
        _PortalView.stock => 'stock',
        _PortalView.requisitions => 'requisitions',
        _PortalView.reports => 'reports',
        _PortalView.log => 'log',
        _PortalView.formulary => 'formulary',
      };

  static _PortalView? fromSlug(String? value) => switch (value) {
        'queue' => _PortalView.queue,
        'prescriptions' => _PortalView.prescriptions,
        'discharges' => _PortalView.discharges,
        'stock' => _PortalView.stock,
        'requisitions' => _PortalView.requisitions,
        'reports' => _PortalView.reports,
        'log' => _PortalView.log,
        'formulary' => _PortalView.formulary,
        _ => null,
      };
}

/// The pharmacy portal (docs/pharmacy-portal-design.md §4): every live
/// prescription in the hospital, most urgent first, with the pharmacist's
/// check (phase 2), dispensing and returns (phase 3), and a way into the
/// patient's medication chart; the stock (phase 4); and the day's
/// dispensing log.
class PharmacyPortalTab extends StatefulWidget {
  /// Whether this user may verify and query orders; defaults to their
  /// verify_medication_order permission.
  final bool? canVerify;

  /// Whether this user may dispense and take back stock; defaults to their
  /// dispense_medication permission.
  final bool? canDispense;

  /// Whether this user may change stock; defaults to their manage_stock
  /// permission.
  final bool? canManageStock;

  /// Raw slug from the /pharmacy-portal/:tab route segment; parsed to a
  /// _PortalView at init time so deep links land on the right view.
  final String? initialTabSlug;

  const PharmacyPortalTab({
    super.key,
    this.canVerify,
    this.canDispense,
    this.canManageStock,
    this.initialTabSlug,
  });

  @override
  State<PharmacyPortalTab> createState() => _PharmacyPortalTabState();
}

class _PharmacyPortalTabState extends State<PharmacyPortalTab>
    with TickerProviderStateMixin, RemembersPortalView {
  late final PharmacyController _ctrl;
  late final TabController _tabCtrl;
  late final PatientController _patients;
  final _search = TextEditingController();
  final Set<String> _busy = {};
  PharmacyQueueFilter _filter = PharmacyQueueFilter.all;

  /// The places folded away in the queue, by [PharmacyPlace.key]. Kept by
  /// the tab, so they stay folded across a tab switch.
  Set<String> get _collapsedPlaces => portalMemory.folded;
  bool _restored = false;

  bool _can(String permission) =>
      Get.isRegistered<AuthController>() && Get.find<AuthController>().can(permission);
  bool get _canVerify => widget.canVerify ?? _can(AppPermissions.verifyMedicationOrder);
  bool get _canDispense => widget.canDispense ?? _can(AppPermissions.dispenseMedication);
  bool get _canManageStock => widget.canManageStock ?? _can(AppPermissions.manageStock);

  @override
  void initState() {
    super.initState();
    final initialIndex =
        (_PortalView.fromSlug(widget.initialTabSlug) ?? _PortalView.queue).index;
    _tabCtrl = TabController(length: _PortalView.values.length, vsync: this, initialIndex: initialIndex);
    _tabCtrl.addListener(() {
      if (!_tabCtrl.indexIsChanging) {
        final next = _PortalView.values[_tabCtrl.index];
        setState(() {});
        _navigate(_location(next), replace: false);
      }
    });
    // The portal's own controller goes with it: its live reads stayed open
    // for the rest of the session after the portal closed.
    _ownsController = !Get.isRegistered<PharmacyController>();
    _ctrl = _ownsController ? Get.put(PharmacyController()) : Get.find<PharmacyController>();
    _scheduleMidnight();
    _patients = Get.find<PatientController>();
  }

  /// The queue filter comes from the URL, which [_setFilter] keeps up to
  /// date; the search box from the tab, since it is usually a patient's name.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_restored) return;
    _restored = true;
    _search.text = portalMemory.search;
    try {
      final name = GoRouterState.of(context).uri.queryParameters['filter'];
      _filter = PharmacyQueueFilter.values.firstWhereOrNull(
            (f) => f.name == name,
          ) ??
          _filter;
    } catch (_) {
      // Mounted without a router, as the widget tests do.
    }
  }

  /// Where [view] lives, carrying the queue filter.
  String _location(_PortalView view) => Uri(
    path: '${Routes.PHARMACY_PORTAL}/${view.slug}',
    queryParameters: _filter == PharmacyQueueFilter.all
        ? null
        : {'filter': _filter.name},
  ).toString();

  void _setFilter(PharmacyQueueFilter filter) {
    setState(() => _filter = filter);
    _navigate(_location(_PortalView.values[_tabCtrl.index]), replace: true);
  }

  /// Go to [target], if the router knows it: one built for a test may hold
  /// only the bare portal.
  void _navigate(String target, {required bool replace}) {
    final router = GoRouter.maybeOf(context);
    if (router == null) return;
    try {
      final match = router.configuration.findMatch(Uri.parse(target));
      if (match.isEmpty || match.isError) return;
    } catch (_) {
      return;
    }
    replace ? context.replace(target) : context.go(target);
  }

  bool _ownsController = false;
  Timer? _midnight;

  /// At midnight the day's log, the report period and the recent window
  /// move on: they were fixed when the portal opened.
  void _scheduleMidnight() {
    final now = DateTime.now();
    final next = DateTime(now.year, now.month, now.day + 1);
    _midnight = Timer(next.difference(now) + const Duration(seconds: 1), () {
      _ctrl.rollDay();
      _scheduleMidnight();
    });
  }

  @override
  void dispose() {
    _midnight?.cancel();
    _tabCtrl.dispose();
    _search.dispose();
    if (_ownsController) Get.delete<PharmacyController>();
    super.dispose();
  }

  /// Shows the outcome. A failure is the message the database gave, so the
  /// caller says which it is rather than the text being read for it.
  void _toast(String message, {bool failed = false}) => failed
      ? AppToast.error('Pharmacy Error', message)
      : AppToast.info('Pharmacy Notice', message);

  Future<void> _query(BuildContext context, MedicationOrder order) async {
    final note = await showDialog<String>(
      context: context,
      builder: (_) => PharmacyQueryDialog(medicationName: order.medicationName),
    );
    if (note == null || !mounted) return;
    await _record(order, VerificationStatus.queried, note: note);
  }

  Future<void> _record(MedicationOrder order, VerificationStatus status, {String? note}) async {
    setState(() => _busy.add(order.id));
    final error = await _ctrl.verify(order, status, note: note);
    if (!mounted) return;
    setState(() => _busy.remove(order.id));
    _toast(
      error ??
          (status == VerificationStatus.verified
              ? '${order.medicationName} verified.'
              : 'Query sent to the prescriber.'),
      failed: error != null,
    );
  }

  Future<void> _dispense(BuildContext context, PharmacyQueueItem item, {required bool returning}) =>
      _dispenseOrder(context, item.order, item.product, returning: returning);

  Future<void> _takeHome(BuildContext context, MedicationOrder order, DrugProduct? product) =>
      _dispenseOrder(context, order, product, takeHome: true);

  /// Issues, refills, takes back or sends home a supply of [order], through
  /// the dispense dialog.
  Future<void> _dispenseOrder(
    BuildContext context,
    MedicationOrder order,
    DrugProduct? product, {
    bool returning = false,
    bool takeHome = false,
  }) async {
    final today = DateTime.now();
    // A return goes back into a batch the order was supplied from
    // (20261220200004): the in-date pharmacy batches its issues name.
    final batches = returning
        ? _returnBatches(order, today)
        : ProductStock.dispensable(_ctrl.stockItems, order.drugProductId, today);
    // A prescription's whole course, worked out; the pharmacist can change it.
    final estimate = takeHome && order.isPrescription ? PrescriptionQuantity.estimate(order, product) : null;
    final controlled = product?.isControlled ?? false;
    final request = await showDialog<DispenseRequest>(
      context: context,
      builder: (_) => DispenseDialog(
        order: order,
        product: product,
        returning: returning,
        takeHome: takeHome,
        batches: batches,
        controlled: controlled,
        initialQuantity: estimate?.quantity,
        initialDays: estimate?.days,
      ),
    );
    if (request == null || !mounted) return;
    setState(() => _busy.add(order.id));
    final error = await _ctrl.dispense(order, request);
    if (!mounted) return;
    setState(() => _busy.remove(order.id));
    _toast(
      error ??
          (returning
              ? 'Return recorded for ${order.medicationName}.'
              : takeHome
                  ? '${_qty(request.quantity)} ${request.unit} of ${order.medicationName} given to take home.'
                  : '${_qty(request.quantity)} ${request.unit} of ${order.medicationName} dispensed.'),
      failed: error != null,
    );
  }

  List<StockItem> _returnBatches(MedicationOrder order, DateTime today) {
    if (order.drugProductId == null) return const [];
    final inDate = _ctrl.stockItems
        .where((s) => s.drugProductId == order.drugProductId && s.isPharmacy && !s.isExpiredOn(today))
        .toList()
      ..sort(StockItem.compare);
    final lineage = {order.id, ?order.parentOrderId};
    final issued = {
      for (final e in _ctrl.recentEvents)
        if (lineage.contains(e.medicationOrderId) && e.kind != DispenseKind.returned && e.batchNumber != null)
          e.batchNumber!,
    };
    return inDate.where((s) => issued.contains(s.batchNumber)).toList();
  }

  /// The counters over the queue; each one shows its orders when pressed.
  Widget _counters(BuildContext context, Map<PharmacyQueueFilter, int> counts) {
    final colors = context.colors;
    Widget counter(PharmacyQueueFilter filter, String title, IconData icon, Color hue) {
      final n = counts[filter] ?? 0;
      return AppStatCard(
        key: Key('pharmacy-counter-${filter.name}'),
        title: title,
        value: '$n',
        icon: icon,
        color: n > 0 || filter == PharmacyQueueFilter.all ? hue : colors.textMuted,
        padding: AppInsets.card,
        onTap: () {
          _setFilter(filter);
          _tabCtrl.animateTo(_PortalView.queue.index);
        },
      );
    }

    final tiles = [
      counter(PharmacyQueueFilter.all, 'In the queue', LucideIcons.clipboardList, colors.accent),
      counter(PharmacyQueueFilter.needsVerification, 'Needs verification', LucideIcons.shieldAlert, colors.warningStrong),
      counter(PharmacyQueueFilter.urgent, 'STAT and urgent', LucideIcons.zap, colors.dangerStrong),
      counter(PharmacyQueueFilter.toReturn, 'To return', LucideIcons.undo2, colors.infoStrong),
    ];
    return LayoutBuilder(builder: (context, constraints) {
      final columns = constraints.maxWidth >= AppBreakpoints.compact ? 4 : 2;
      final width = (constraints.maxWidth - (columns - 1) * AppSpacing.md) / columns;
      return Wrap(
        spacing: AppSpacing.md,
        runSpacing: AppSpacing.md,
        children: [for (final t in tiles) SizedBox(width: width, child: t)],
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final border = context.colors.border;

    return Obx(() {
      final patients = {for (final p in _patients.patients) p.id: p};
      final names = {for (final p in patients.values) p.id: p.name};
      final encounters = _patients.allEncounters.toList();
      final places = PharmacyPlaces(wards: _patients.wards, erRooms: _patients.erRooms);
      final allItems = PharmacyQueue.build(
        orders: _ctrl.activeOrders,
        patientNames: names,
        encounters: encounters,
        products: _patients.drugProducts,
        places: places,
      );
      final counts = PharmacyQueue.counts(allItems);

      return Padding(
        padding: AppInsets.page,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const AppPageHeader(
              title: 'Pharmacy Portal',
              subtitle: 'Every active prescription in the hospital, by place and patient, most urgent first: '
                  'check it, supply the ward, and take back what is no longer needed. '
                  'Nothing here stops a dose being given.',
              icon: LucideIcons.pill,
            ),
            const SizedBox(height: AppSpacing.lg),
            _counters(context, counts),
            const SizedBox(height: 16),
            Container(
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF1F5F9),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: border),
              ),
              padding: const EdgeInsets.all(4),
              child: TabBar(
                controller: _tabCtrl,
                isScrollable: true,
                tabAlignment: TabAlignment.start,
                indicatorSize: TabBarIndicatorSize.tab,
                dividerColor: Colors.transparent,
                labelColor: isDark ? Colors.white : const Color(0xFF0F172A),
                unselectedLabelColor: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
                labelStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                unselectedLabelStyle: const TextStyle(fontWeight: FontWeight.w500, fontSize: 13),
                indicator: BoxDecoration(
                  color: isDark ? const Color(0xFF1E293B) : Colors.white,
                  borderRadius: BorderRadius.circular(9),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withAlpha(isDark ? 80 : 15),
                      blurRadius: 4,
                      offset: const Offset(0, 1),
                    ),
                  ],
                ),
                tabs: const [
                  Tab(text: 'Queue'),
                  Tab(text: 'Prescriptions'),
                  Tab(text: 'Discharges'),
                  Tab(text: 'Stock'),
                  Tab(text: 'Requisitions'),
                  Tab(text: 'Reports'),
                  Tab(text: 'Dispensing log'),
                  Tab(text: 'Formulary'),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Expanded(
              child: TabBarView(
                controller: _tabCtrl,
                children: [
                  // Built as it scrolls: the whole hospital's queue was laid
                  // out at once.
                  Builder(builder: (context) {
                    final rows = _queue(context, allItems, counts, patients);
                    return ListView.builder(
                      key: const Key('pharmacy-queue-list'),
                      controller: rememberedScroll('queue'),
                      padding: const EdgeInsets.only(top: AppSpacing.sm, bottom: AppSpacing.xl),
                      itemCount: rows.length,
                      itemBuilder: (context, i) => rows[i](context),
                    );
                  }),
                  SingleChildScrollView(
                    controller: rememberedScroll('prescriptions'),
                    padding: const EdgeInsets.only(top: 8, bottom: 24),
                    child: PharmacyPrescriptionsView(
                      canDispense: _canDispense,
                      onSupply: (order, product) => _takeHome(context, order, product),
                      canVerify: _canVerify,
                      onVerify: (order) => _record(order, VerificationStatus.verified),
                      onQuery: (order) => _query(context, order),
                    ),
                  ),
                  SingleChildScrollView(
                    controller: rememberedScroll('discharges'),
                    padding: const EdgeInsets.only(top: 8, bottom: 24),
                    child: PharmacyDischargesView(
                      canDispense: _canDispense,
                      onTakeHome: (order, product) => _takeHome(context, order, product),
                      canVerify: _canVerify,
                      onVerify: (order) => _record(order, VerificationStatus.verified),
                      onQuery: (order) => _query(context, order),
                    ),
                  ),
                  SingleChildScrollView(
                    controller: rememberedScroll('stock'),
                    padding: const EdgeInsets.only(top: 8, bottom: 24),
                    child: PharmacyStockView(canManage: _canManageStock),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(top: 8, bottom: 24),
                    child: PharmacyRequisitionsView(canManage: _canManageStock),
                  ),
                  const Padding(
                    padding: EdgeInsets.only(top: 8, bottom: 24),
                    child: PharmacyReportsView(),
                  ),
                  SingleChildScrollView(
                    controller: rememberedScroll('log'),
                    padding: const EdgeInsets.only(top: 8, bottom: 24),
                    child: _log(names, encounters, places, isDark, border),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(top: 8, bottom: 24),
                    child: DefaultTabController(
                      length: 3,
                      child: Column(
                        children: [
                          Container(
                            decoration: BoxDecoration(
                              color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF1F5F9),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: border),
                            ),
                            padding: const EdgeInsets.all(3),
                            child: TabBar(
                              indicatorSize: TabBarIndicatorSize.tab,
                              dividerColor: Colors.transparent,
                              labelColor: isDark ? Colors.white : const Color(0xFF0F172A),
                              unselectedLabelColor: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
                              indicator: BoxDecoration(
                                color: isDark ? const Color(0xFF1E293B) : Colors.white,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              tabs: const [Tab(text: 'Drugs'), Tab(text: 'Fluids'), Tab(text: 'Allergens')],
                            ),
                          ),
                          const SizedBox(height: 12),
                          Expanded(
                            child: TabBarView(
                              children: [
                                SingleChildScrollView(child: const DrugFormularyPanel()),
                                SingleChildScrollView(child: const FluidFormularyPanel()),
                                SingleChildScrollView(child: const AllergenCatalogPanel()),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    });
  }

  /// The queue's rows, each built only when it scrolls into view: the
  /// filters and search, then each place's header and, unless it is folded,
  /// one row per patient.
  List<WidgetBuilder> _queue(
    BuildContext context,
    List<PharmacyQueueItem> items,
    Map<PharmacyQueueFilter, int> counts,
    Map<String, Patient> patients,
  ) {
    final shown = PharmacyQueue.apply(items, filter: _filter, query: _search.text);
    final groups = PharmacyQueue.group(
      shown,
      drugs: _patients.drugs,
      products: _patients.drugProducts,
      everything: items,
    );
    return [
      (context) => Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.md),
            child: Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [
                for (final f in PharmacyQueueFilter.values)
                  ChoiceChip(
                    key: Key('pharmacy-filter-${f.name}'),
                    label: Text('${f.label} (${counts[f]})'),
                    selected: _filter == f,
                    onSelected: (_) => _setFilter(f),
                  ),
              ],
            ),
          ),
      (context) => Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.lg),
            child: AppSearchField(
              key: const Key('pharmacy-search'),
              controller: _search,
              hintText: 'Search by drug, patient, ward or ICRC ID',
              onChanged: (value) {
                portalMemory.search = value;
                setState(() {});
              },
            ),
          ),
      if (!_ctrl.loaded.value)
        (context) => const AppLoadingState()
      else if (_ctrl.error.value != null)
        (context) => AppErrorState(title: 'Prescriptions could not be loaded', message: _ctrl.error.value)
      else if (groups.isEmpty)
        (context) => AppEmptyState(
              icon: LucideIcons.pill,
              title: items.isEmpty ? 'No active prescriptions' : 'Nothing matches',
              message: items.isEmpty
                  ? 'Prescriptions appear here as soon as they are written.'
                  : 'Try another filter or search.',
            )
      else
        for (final g in groups) ...[
          (context) => _placeHeader(context, g),
          if (!_collapsedPlaces.contains(g.place.key))
            for (final p in g.patients) (context) => _patientCard(context, p, patients[p.patientId]),
          (context) => const SizedBox(height: AppSpacing.lg),
        ],
    ];
  }

  static IconData _placeIcon(PharmacyPlaceKind kind) => switch (kind) {
        PharmacyPlaceKind.ward => LucideIcons.bedDouble,
        PharmacyPlaceKind.emergency => LucideIcons.siren,
        PharmacyPlaceKind.outpatients => LucideIcons.stethoscope,
        PharmacyPlaceKind.unknown => LucideIcons.mapPinOff,
      };

  static String _count(int n, String one, String many) => '$n ${n == 1 ? one : many}';

  /// What a place or a patient is waiting for, as badges; empty when
  /// nothing is.
  List<Widget> _tallyBadges(BuildContext context, PharmacyQueueTally t) {
    final colors = context.colors;
    return [
      if (t.urgent > 0) AppBadge(label: '${t.urgent} STAT', color: colors.dangerStrong, icon: LucideIcons.zap),
      if (t.toVerify > 0) AppBadge(label: '${t.toVerify} to verify', color: colors.warningStrong),
      if (t.queried > 0) AppBadge(label: '${t.queried} queried', color: colors.dangerStrong),
      if (t.needsSupply > 0) AppBadge(label: '${t.needsSupply} to supply', color: colors.textMuted),
      if (t.toReturn > 0) AppBadge(label: '${t.toReturn} to return', color: colors.infoStrong),
    ];
  }

  /// A place: its name and what it is waiting for; its patients follow it
  /// in the list. It folds away when its header is pressed.
  Widget _placeHeader(BuildContext context, PharmacyPlaceGroup g) {
    final colors = context.colors;
    final key = g.place.key;
    final collapsed = _collapsedPlaces.contains(key);
    final badges = _tallyBadges(context, g.tally);
    return Padding(
      key: ValueKey('pharmacy-place-$key'),
      padding: const EdgeInsets.only(bottom: AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            button: true,
            expanded: !collapsed,
            child: InkWell(
              key: ValueKey('pharmacy-place-toggle-$key'),
              borderRadius: AppRadius.buttonAll,
              onTap: () => setState(() => collapsed ? _collapsedPlaces.remove(key) : _collapsedPlaces.add(key)),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
                child: AppSectionHeader(
                  title: g.place.name,
                  icon: _placeIcon(g.place.kind),
                  tintTitle: false,
                  subtitle: '${_count(g.patients.length, 'patient', 'patients')}  ·  '
                      '${_count(g.orderCount, 'order', 'orders')}',
                  trailing: Icon(
                    collapsed ? LucideIcons.chevronRight : LucideIcons.chevronDown,
                    size: AppDimensions.iconMd,
                    color: colors.textMuted,
                  ),
                ),
              ),
            ),
          ),
          if (badges.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.xs),
              child: Wrap(spacing: AppSpacing.xsPlus, runSpacing: AppSpacing.xsPlus, children: badges),
            ),
        ],
      ),
    );
  }

  /// One patient's visit: who they are, their bed and allergies, and the
  /// way into their chart, over their orders.
  Widget _patientCard(BuildContext context, PharmacyPatientGroup p, Patient? patient) {
    final colors = context.colors;
    final tally = p.tally;
    final about = [
      if (p.bed.isNotEmpty) 'Bed ${p.bed}',
      if (p.encounter?.icrcId != null) p.encounter!.icrcId!,
      if (patient != null) '${patient.ageString} · ${patient.gender.displayName}',
    ].join('  ·  ');
    return Padding(
      key: ValueKey('pharmacy-patient-${p.encounterId}'),
      padding: const EdgeInsets.only(bottom: AppSpacing.md),
      child: AppCard(
        padding: EdgeInsets.zero,
        borderColor: tally.urgent > 0 ? colors.danger : null,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: AppInsets.card,
              // The chart button sits beside the patient, or under them when
              // the card is too narrow for both.
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.xs,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Wrap(
                        spacing: AppSpacing.sm,
                        runSpacing: AppSpacing.xs,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(p.patientName, style: context.text.cardTitle),
                          if (patient != null) AllergyBannerChip(patient: patient),
                        ],
                      ),
                      if (about.isNotEmpty) ...[
                        const SizedBox(height: AppSpacing.xxs),
                        Text(about, style: context.text.caption),
                      ],
                    ],
                  ),
                  TextButton.icon(
                    key: ValueKey('pharmacy-open-${p.encounterId}'),
                    style: AppButtonStyles.dense(),
                    icon: const Icon(LucideIcons.externalLink, size: AppDimensions.iconXs),
                    label: const Text('Open chart'),
                    onPressed: () => context.go(AppLinks.encounter(p.encounterId, tab: EncounterTab.medications)),
                  ),
                ],
              ),
            ),
            for (final t in p.overCeiling)
              Padding(
                key: ValueKey('pharmacy-over-${p.encounterId}-${t.drug.key}'),
                padding: const EdgeInsets.fromLTRB(AppSpacing.lg, 0, AppSpacing.lg, AppSpacing.md),
                child: _iconLine(
                  context,
                  LucideIcons.triangleAlert,
                  '${t.drug.name}: ${DrugDailyTotal.format(t.total, t.unit)} in 24 h across '
                  '${t.orderCount} orders, over the ${DrugDailyTotal.format(t.ceiling, t.unit)} maximum.',
                  color: colors.dangerStrong,
                ),
              ),
            for (final item in p.items) ...[
              Divider(height: 1, thickness: 1, color: colors.divider),
              _orderRow(context, item, overCeiling: p.isOverCeiling(item)),
            ],
          ],
        ),
      ),
    );
  }

  Widget? _verificationBadge(BuildContext context, PharmacyQueueItem item) {
    if (!item.order.isLive) return null;
    final colors = context.colors;
    return switch (item.order.verificationStatus) {
      VerificationStatus.pending => AppBadge(label: 'Needs verification', color: colors.warningStrong, uppercase: true),
      VerificationStatus.queried => AppBadge(label: 'Queried', color: colors.dangerStrong, uppercase: true),
      VerificationStatus.verified => AppBadge(label: 'Verified', color: colors.successStrong, uppercase: true),
      VerificationStatus.notRequired => null,
    };
  }

  Widget? _supplyBadge(BuildContext context, PharmacyQueueItem item) {
    final colors = context.colors;
    if (item.toReturn) {
      return AppBadge(label: 'To return ${item.order.supply!.quantityLabel}', color: colors.infoStrong, uppercase: true);
    }
    if (!item.order.isLive) return null;
    return switch (item.supplyState) {
      SupplyState.none => AppBadge(label: 'No supply', color: colors.textMuted, uppercase: true),
      SupplyState.endingSoon => AppBadge(label: 'Supply ends soon', color: colors.warningStrong, uppercase: true),
      SupplyState.ranOut => AppBadge(label: 'Supply ran out', color: colors.dangerStrong, uppercase: true),
      SupplyState.ok => null,
    };
  }

  /// "Verified by Nadia, 12 Sep 09:40", or for a query the same followed by
  /// the pharmacist's question.
  String? _checkLine(MedicationOrder o) {
    if (o.verificationStatus != VerificationStatus.verified &&
        o.verificationStatus != VerificationStatus.queried) {
      return null;
    }
    final what = o.verificationStatus == VerificationStatus.verified ? 'Verified' : 'Queried';
    final at = o.verifiedAt == null ? '' : ', ${DateFormat('d MMM HH:mm').format(o.verifiedAt!)}';
    final note = o.verificationNote == null ? '' : ': ${o.verificationNote}';
    return '$what by ${o.verifiedBy ?? 'the pharmacy'}$at$note';
  }

  /// "On the ward: 14 tablet · supplied to 19 Sep 08:00 · last issued 12 Sep 08:00".
  String? _supplyLine(MedicationOrder o) {
    final s = o.supply;
    if (s == null || !s.hasStock) return null;
    return [
      'On the ward: ${s.quantityLabel}',
      if (s.suppliedUntil != null) 'supplied to ${DateFormat('d MMM HH:mm').format(s.suppliedUntil!)}',
      if (s.lastDispensedAt != null) 'last issued ${DateFormat('d MMM HH:mm').format(s.lastDispensedAt!)}',
    ].join('  ·  ');
  }

  /// A line with a small icon before it.
  Widget _iconLine(BuildContext context, IconData icon, String text, {Color? color, Key? key}) {
    final hue = color ?? context.colors.textMuted;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: AppSpacing.xxs),
          child: Icon(icon, size: AppDimensions.iconXs, color: hue),
        ),
        const SizedBox(width: AppSpacing.xsPlus),
        Expanded(
          child: Text(text, key: key, style: context.text.bodySmall.copyWith(color: color)),
        ),
      ],
    );
  }

  /// One order inside its patient's card: the drug and its flags, the
  /// regimen, the pharmacy's check and the ward supply, with the actions
  /// beside it, or under it when the card is narrow.
  Widget _orderRow(BuildContext context, PharmacyQueueItem item, {bool overCeiling = false}) {
    final colors = context.colors;
    final o = item.order;
    final priority = item.priorityLabel;
    final checkLine = _checkLine(o);
    final supplyLine = _supplyLine(o);
    final busy = _busy.contains(o.id);
    final when = [
      if (!o.isLive) 'stopped (${o.status.displayName.toLowerCase()})',
      'ordered ${DateFormat('d MMM, HH:mm').format(o.createdAt)}',
    ].join('  ·  ');

    final details = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.xs,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(o.medicationName, style: context.text.cardTitle),
            if (o.formulation != null) Text(o.formulation!, style: context.text.bodySmall),
            if (priority != null)
              AppBadge(label: priority, color: item.priorityRank <= 1 ? colors.dangerStrong : colors.warningStrong),
            if (overCeiling) AppBadge(label: 'Over 24 h max', color: colors.dangerStrong, uppercase: true),
            ?_verificationBadge(context, item),
            ?_supplyBadge(context, item),
            if (item.isOnHold) AppBadge(label: 'On hold', color: colors.textMuted, uppercase: true),
            if (item.isChange) AppBadge(label: 'Changed', color: colors.infoStrong, uppercase: true),
            if (item.isControlled) AppBadge(label: 'Controlled', color: colors.dangerStrong, uppercase: true),
            if (item.isHighAlert) AppBadge(label: 'High alert', color: colors.warningStrong, uppercase: true),
            if (!item.isInFormulary) const AppBadge(label: 'Not in formulary', color: AppPalette.violet600, uppercase: true),
          ],
        ),
        const SizedBox(height: AppSpacing.xsPlus),
        Text(item.regimen, style: context.text.clinicalValue),
        const SizedBox(height: AppSpacing.xxs),
        Text(when, style: context.text.caption),
        if (o.indication != null && o.indication!.trim().isNotEmpty) ...[
          const SizedBox(height: AppSpacing.xxs),
          Text('Indication: ${o.indication}', style: context.text.bodySmall),
        ],
        if (supplyLine != null) ...[
          const SizedBox(height: AppSpacing.xs),
          _iconLine(context, LucideIcons.packageCheck, supplyLine, key: ValueKey('pharmacy-supply-${o.id}')),
        ],
        if (checkLine != null) ...[
          const SizedBox(height: AppSpacing.xs),
          _iconLine(
            context,
            item.isQueried ? LucideIcons.circleHelp : LucideIcons.circleCheck,
            checkLine,
            color: item.isQueried ? colors.dangerStrong : colors.successStrong,
            key: ValueKey('pharmacy-check-${o.id}'),
          ),
        ],
      ],
    );

    final actions = <Widget>[
      if (_canVerify && item.awaitsPharmacy) ...[
        FilledButton.icon(
          key: ValueKey('pharmacy-verify-${o.id}'),
          onPressed: busy ? null : () => _record(o, VerificationStatus.verified),
          icon: const Icon(LucideIcons.check, size: AppDimensions.iconSm),
          label: const Text('Verify'),
        ),
        OutlinedButton.icon(
          key: ValueKey('pharmacy-query-${o.id}'),
          onPressed: busy ? null : () => _query(context, o),
          icon: const Icon(LucideIcons.messageSquare, size: AppDimensions.iconSm),
          label: Text(item.isQueried ? 'Query again' : 'Query'),
        ),
      ],
      // The soft gate: a supply waits for the check (20261220200003).
      if (_canDispense && o.isLive)
        Tooltip(
          message: item.awaitsPharmacy ? (item.isQueried ? 'Queried: supplied once it is answered and verified' : 'Verify first') : '',
          child: OutlinedButton.icon(
            key: ValueKey('pharmacy-dispense-${o.id}'),
            onPressed: busy || item.awaitsPharmacy ? null : () => _dispense(context, item, returning: false),
            icon: const Icon(LucideIcons.package, size: AppDimensions.iconSm),
            label: Text(o.supply?.lastDispensedAt == null ? 'Dispense' : 'Refill'),
          ),
        ),
      if (_canDispense && (o.supply?.hasStock ?? false))
        OutlinedButton.icon(
          key: ValueKey('pharmacy-return-${o.id}'),
          onPressed: busy ? null : () => _dispense(context, item, returning: true),
          icon: const Icon(LucideIcons.undo2, size: AppDimensions.iconSm),
          label: const Text('Return'),
        ),
    ];

    return Padding(
      key: ValueKey('pharmacy-order-${o.id}'),
      padding: AppInsets.card,
      child: LayoutBuilder(builder: (context, constraints) {
        if (actions.isEmpty) return details;
        if (constraints.maxWidth < AppBreakpoints.compact) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              details,
              const SizedBox(height: AppSpacing.md),
              Wrap(spacing: AppSpacing.sm, runSpacing: AppSpacing.sm, children: actions),
            ],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: details),
            const SizedBox(width: AppSpacing.md),
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: constraints.maxWidth / 3),
              child: Wrap(
                alignment: WrapAlignment.end,
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.sm,
                children: actions,
              ),
            ),
          ],
        );
      }),
    );
  }

  // --- Dispensing log -----------------------------------------------------

  String _eventLine(DispenseEvent e, Map<String, String> names, ClinicalService? encounter) {
    final bed = encounter?.bedNumber?.trim() ?? '';
    final batch = e.batchNumber == null
        ? null
        : 'batch ${e.batchNumber}${e.expiryDate == null ? '' : ', exp ${DateFormat('MM/yyyy').format(e.expiryDate!)}'}';
    return [
      DateFormat('HH:mm').format(e.dispensedAt),
      '${names[e.patientId] ?? 'Unknown patient'}${bed.isEmpty ? '' : ' (bed $bed)'}',
      e.medicationName,
      e.description,
      ?batch,
      'by ${e.dispensedBy}${e.receivedBy == null ? '' : ', received by ${e.receivedBy}'}'
          '${e.witnessName == null ? '' : ', witnessed by ${e.witnessName}'}',
    ].join('  ·  ');
  }

  Widget _log(
    Map<String, String> names,
    List<ClinicalService> encounters,
    PharmacyPlaces places,
    bool isDark,
    Color border,
  ) {
    final day = _ctrl.logDay.value;
    final today = DateTime.now();
    final isToday = day.year == today.year && day.month == today.month && day.day == today.day;
    final encounterById = {for (final e in encounters) e.id: e};
    final groups = <String, List<DispenseEvent>>{};
    for (final e in _ctrl.dayEvents) {
      final ward = PharmacyQueue.wardOf(encounterById[e.encounterId], places);
      groups.putIfAbsent(ward.isEmpty ? 'Unknown location' : ward, () => []).add(e);
    }
    final wards = groups.keys.toList()..sort();
    final title = 'Dispensing log: ${DateFormat('EEEE d MMMM yyyy').format(day)}';
    final plainText = [
      title,
      for (final ward in wards) ...[
        '',
        '$ward (${groups[ward]!.length})',
        for (final e in groups[ward]!) '  ${_eventLine(e, names, encounterById[e.encounterId])}',
      ],
    ].join('\n');

    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: border),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withAlpha(isDark ? 80 : 15),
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
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF1F5F9),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: border),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      key: const Key('pharmacy-log-prev'),
                      tooltip: 'Previous day',
                      icon: const Icon(LucideIcons.chevronLeft, size: 18),
                      onPressed: () => _ctrl.showLogFor(day.subtract(const Duration(days: 1))),
                    ),
                    IconButton(
                      key: const Key('pharmacy-log-next'),
                      tooltip: 'Next day',
                      icon: const Icon(LucideIcons.chevronRight, size: 18),
                      onPressed: isToday ? null : () => _ctrl.showLogFor(day.add(const Duration(days: 1))),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Row(
                  children: [
                    const Icon(LucideIcons.calendar, size: 18, color: Color(0xFF0284C7)),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        title,
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
              FilledButton.tonalIcon(
                key: const Key('pharmacy-log-copy'),
                icon: const Icon(LucideIcons.copy, size: 15),
                label: const Text('Copy text'),
                style: FilledButton.styleFrom(
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                ),
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: plainText));
                  _toast('Dispensing log copied.');
                },
              ),
            ],
          ),
          const Divider(height: 32),
          if (_ctrl.logError.value != null)
            AppErrorState(title: 'The day\'s log could not be loaded', message: _ctrl.logError.value)
          else if (!_ctrl.logLoaded.value)
            const AppLoadingState()
          else if (_ctrl.dayEvents.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 40),
              child: Center(
                child: Column(
                  children: [
                    Icon(LucideIcons.fileClock, size: 36, color: Colors.grey.withAlpha(120)),
                    const SizedBox(height: 10),
                    const Text(
                      'Nothing was dispensed or returned on this day.',
                      style: TextStyle(color: Colors.grey, fontSize: 13.5),
                    ),
                  ],
                ),
              ),
            )
          else
            for (final ward in wards) ...[
              Container(
                margin: const EdgeInsets.only(top: 12, bottom: 8),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF334155) : const Color(0xFFF1F5F9),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(LucideIcons.building, size: 13, color: Color(0xFF64748B)),
                    const SizedBox(width: 6),
                    Text(
                      '${ward.toUpperCase()} (${groups[ward]!.length})',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.5,
                        color: isDark ? Colors.white70 : const Color(0xFF475569),
                      ),
                    ),
                  ],
                ),
              ),
              for (final e in groups[ward]!)
                Container(
                  key: ValueKey('dispense-event-${e.id}'),
                  margin: const EdgeInsets.symmetric(vertical: 3),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: (e.kind == DispenseKind.returned ? const Color(0xFF3B82F6) : Colors.transparent)
                        .withAlpha(isDark ? 20 : 10),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(4),
                        decoration: BoxDecoration(
                          color: (e.kind == DispenseKind.returned
                                  ? const Color(0xFF3B82F6)
                                  : const Color(0xFF10B981))
                              .withAlpha(isDark ? 40 : 25),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          e.kind == DispenseKind.returned ? LucideIcons.undo2 : LucideIcons.check,
                          size: 11,
                          color: e.kind == DispenseKind.returned
                              ? const Color(0xFF3B82F6)
                              : const Color(0xFF10B981),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          _eventLine(e, names, encounterById[e.encounterId]),
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                            color: e.kind == DispenseKind.returned
                                ? const Color(0xFF2563EB)
                                : (isDark ? const Color(0xFFE2E8F0) : const Color(0xFF1E293B)),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
        ],
      ),
    );
  }
}

/// Asks for the question a query puts to the prescriber. Returns it, or null
/// when cancelled.
class PharmacyQueryDialog extends StatefulWidget {
  final String medicationName;

  const PharmacyQueryDialog({super.key, required this.medicationName});

  @override
  State<PharmacyQueryDialog> createState() => _PharmacyQueryDialogState();
}

class _PharmacyQueryDialogState extends State<PharmacyQueryDialog> {
  final _note = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  void _send() {
    final note = _note.text.trim();
    if (note.isEmpty) {
      setState(() => _error = 'Write the question for the prescriber.');
      return;
    }
    Navigator.of(context).pop(note);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Query ${widget.medicationName}'),
      content: SizedBox(
        width: 440,
        child: TextField(
          key: const Key('pharmacy-query-note'),
          controller: _note,
          autofocus: true,
          maxLines: 3,
          decoration: InputDecoration(
            labelText: 'Question for the prescriber *',
            helperText: 'They are notified, and the chart shows the query until the order is checked again.',
            helperMaxLines: 2,
            errorText: _error,
            border: const OutlineInputBorder(),
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(
          key: const Key('pharmacy-query-send'),
          onPressed: _send,
          child: const Text('Send query'),
        ),
      ],
    );
  }
}

/// Records an issue, refill or return against [order]. Returns what to
/// record, or null when cancelled. An issue is a refill once the order has
/// been supplied before. With [batches], an issue comes off a pharmacy
/// batch (the first to expire, by default) and a return can go back into
/// one.
class DispenseDialog extends StatefulWidget {
  final MedicationOrder order;
  final DrugProduct? product;
  final bool returning;

  /// A supply for the patient to take home: it leaves with them and does
  /// not count as stock on the ward.
  final bool takeHome;

  /// The pharmacy batches of the product: to take from (in stock and in
  /// date, first to expire first) or, for a return, to put back into.
  final List<StockItem> batches;

  /// A controlled drug: someone else checks it with their badge and PIN.
  final bool controlled;

  /// What to start the quantity and days at: a prescription's course.
  final double? initialQuantity;
  final int? initialDays;

  const DispenseDialog({
    super.key,
    required this.order,
    this.product,
    this.returning = false,
    this.takeHome = false,
    this.batches = const [],
    this.controlled = false,
    this.initialQuantity,
    this.initialDays,
  });

  @override
  State<DispenseDialog> createState() => _DispenseDialogState();
}

class _DispenseDialogState extends State<DispenseDialog> {
  late final TextEditingController _quantity;
  late final TextEditingController _unit;
  late final TextEditingController _days;
  final _batch = TextEditingController();
  final _received = TextEditingController();
  final _notes = TextEditingController();
  DateTime? _expiry;
  bool _settle = false;
  StockItem? _stock;
  bool _reusable = true;

  /// A take-home supply: the patient or carer has been told how to take it.
  bool _counselled = false;
  final _unfitReason = TextEditingController();
  /// The witness's badge-and-PIN check, for a controlled drug.
  String? _witnessId;
  String? _error;

  MedicationOrder get _order => widget.order;
  double get _onWard => _order.supply?.quantityOnWard ?? 0;
  DispenseKind get _kind => widget.returning
      ? DispenseKind.returned
      : widget.takeHome
          ? DispenseKind.takeHome
          : (_order.supply?.lastDispensedAt == null ? DispenseKind.initial : DispenseKind.refill);

  @override
  void initState() {
    super.initState();
    // A product the pharmacy holds comes off, or goes back into, a batch.
    if (widget.batches.isNotEmpty) _stock = widget.batches.first;
    final supplyUnit = _order.supply?.unit;
    _quantity = TextEditingController(text: widget.initialQuantity == null ? '' : _qty(widget.initialQuantity!));
    _days = TextEditingController(text: widget.initialDays?.toString() ?? '');
    _unit = TextEditingController(
      text: _stock?.unit ??
          (widget.returning
              ? (supplyUnit ?? _order.unit)
              : (widget.product?.dispensingUnit ??
                  (supplyUnit != null && supplyUnit.isNotEmpty ? supplyUnit : _order.unit))),
    );
  }

  @override
  void dispose() {
    for (final c in [_quantity, _unit, _days, _batch, _received, _notes, _unfitReason]) {
      c.dispose();
    }
    super.dispose();
  }

  String? _text(TextEditingController c) {
    final s = c.text.trim();
    return s.isEmpty ? null : s;
  }

  Future<void> _pickExpiry() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _expiry ?? now.add(const Duration(days: 365)),
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: DateTime(now.year + 10),
    );
    if (picked != null) setState(() => _expiry = picked);
  }

  void _submit() {
    final qtyText = _quantity.text.trim();
    final quantity = qtyText.isEmpty ? (widget.returning ? 0.0 : null) : double.tryParse(qtyText);
    final unit = _unit.text.trim();
    final daysText = _days.text.trim();
    final days = daysText.isEmpty ? null : int.tryParse(daysText);
    final stock = widget.returning && !_reusable ? null : _stock;
    String? error;
    if (quantity == null || quantity < 0) {
      error = 'Enter the quantity as a number.';
    } else if (unit.isEmpty) {
      error = 'Enter the unit, e.g. tablet or vial.';
    } else if (widget.returning) {
      if (quantity == 0 && !_settle) {
        error = 'Enter how much came back, or tick that nothing more will.';
      } else if (quantity > _onWard) {
        error = 'Only ${_order.supply?.quantityLabel ?? '0 $unit'} was issued to the ward.';
      } else if (!_reusable && _unfitReason.text.trim().isEmpty) {
        error = 'Say why it cannot be used again.';
      }
    } else if (quantity == 0) {
      error = 'Enter the quantity dispensed.';
    } else if (daysText.isNotEmpty && (days == null || days <= 0)) {
      error = 'Days covered must be a whole number above zero.';
    } else if (stock != null && quantity > stock.quantityOnHand) {
      error = 'Only ${stock.quantityLabel} of batch ${stock.batchNumber} is in stock.';
    } else if (stock == null && widget.controlled) {
      error = 'A controlled drug is supplied from a pharmacy batch, and none is in stock.';
    }
    if (error == null && widget.takeHome && !_counselled) {
      error = 'Tell the patient or carer how and when to take it, then tick that you have.';
    }
    if (error == null && widget.controlled && _witnessId == null) {
      error = 'A controlled drug needs a witness: ask them to scan their badge.';
    }
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    final fromStock = stock != null;
    Navigator.of(context).pop(DispenseRequest(
      kind: _kind,
      quantity: quantity!,
      unit: unit,
      daysSupply: widget.returning ? null : days,
      batchNumber: widget.returning || fromStock ? null : _text(_batch),
      expiryDate: widget.returning || fromStock ? null : _expiry,
      receivedBy: _text(_received),
      notes: _text(_notes),
      settle: widget.returning && _settle,
      stockItemId: stock?.id,
      witnessAttestationId: _witnessId,
      reusable: !widget.returning || _reusable,
      unfitReason: widget.returning && !_reusable ? _unfitReason.text.trim() : null,
      counselled: widget.takeHome ? _counselled : null,
    ));
  }

  Widget _field(
    TextEditingController c,
    String label, {
    Key? key,
    String? helper,
    bool number = false,
    bool readOnly = false,
  }) =>
      TextField(
        key: key,
        controller: c,
        readOnly: readOnly,
        keyboardType: number ? const TextInputType.numberWithOptions(decimal: true) : null,
        inputFormatters: number ? [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))] : null,
        decoration: InputDecoration(
          labelText: label,
          helperText: helper,
          helperMaxLines: 2,
          border: const OutlineInputBorder(),
          isDense: true,
        ),
      );

  Widget _batchPicker() => InputDecorator(
        decoration: InputDecoration(
          labelText: widget.returning ? 'Back into pharmacy stock' : 'From pharmacy stock',
          border: const OutlineInputBorder(),
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        ),
        child: DropdownButtonHideUnderline(
          child: DropdownButton<String>(
            key: const Key('dispense-stock-batch'),
            isExpanded: true,
            value: _stock?.id ?? '',
            items: [
              // A product the pharmacy holds is taken from a batch: the
              // choice of none was a supply the ledger never saw.
              if (_stock == null)
                DropdownMenuItem(
                  value: '',
                  child: Text(widget.returning ? 'Not back into stock' : 'Not from pharmacy stock'),
                ),
              for (final b in widget.batches)
                DropdownMenuItem(
                  value: b.id,
                  child: Text('${b.batchNumber} · exp ${DateFormat('MMM yyyy').format(b.expiryDate)} · ${b.quantityLabel}'),
                ),
            ],
            onChanged: (v) => setState(() {
              _stock = widget.batches.firstWhereOrNull((b) => b.id == v) ?? _stock;
              if (_stock != null) _unit.text = _stock!.unit;
            }),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final returning = widget.returning;
    final fromStock = _stock != null && !(returning && !_reusable);
    final unverified = !returning &&
        (_order.verificationStatus == VerificationStatus.pending ||
            _order.verificationStatus == VerificationStatus.queried);
    Widget pair(Widget a, Widget b) => Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [Expanded(child: a), const SizedBox(width: 12), Expanded(child: b)],
        );
    return AlertDialog(
      title: Text('${_kind.label} ${_order.medicationName}'),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '${_order.dose} ${_order.unit} · ${_order.route} · ${_order.frequency}',
                style: const TextStyle(fontSize: 13, color: Colors.grey),
              ),
              if (unverified) ...[
                const SizedBox(height: 8),
                Text(
                  _order.verificationStatus == VerificationStatus.queried
                      ? 'This order is queried: ${_order.verificationNote ?? ''}'
                      : 'This order has not been verified yet.',
                  key: const Key('dispense-unverified'),
                  style: const TextStyle(fontSize: 12, color: Color(0xFFB45309), fontWeight: FontWeight.w600),
                ),
              ],
              if (returning)
                CheckboxListTile(
                  key: const Key('dispense-reusable'),
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  title: const Text('Fit to use again (sealed, in date, kept as it should be)'),
                  value: _reusable,
                  onChanged: (v) => setState(() => _reusable = v ?? true),
                ),
              if (returning && !_reusable) ...[
                const SizedBox(height: 12),
                _field(
                  _unfitReason,
                  'Why it cannot be used again *',
                  key: const Key('dispense-unfit-reason'),
                  helper: 'It goes onto no shelf: opened, damaged, expired, or not kept cold.',
                ),
              ],
              if (widget.batches.isNotEmpty && !(returning && !_reusable)) ...[
                const SizedBox(height: 12),
                _batchPicker(),
              ],
              const SizedBox(height: 12),
              pair(
                _field(
                  _quantity,
                  returning ? 'Quantity returned' : 'Quantity *',
                  key: const Key('dispense-quantity'),
                  number: true,
                  helper: returning
                      ? '${_order.supply?.quantityLabel ?? 'Nothing'} issued to the ward'
                      : (fromStock ? '${_stock!.quantityLabel} in this batch' : null),
                ),
                _field(
                  _unit,
                  'Unit *',
                  key: const Key('dispense-unit'),
                  helper: fromStock ? 'The batch is counted in ${_stock!.unit}' : 'tablet, vial, ampoule',
                  readOnly: fromStock,
                ),
              ),
              if (!returning) ...[
                const SizedBox(height: 12),
                _field(
                  _days,
                  'Days covered',
                  key: const Key('dispense-days'),
                  number: true,
                  helper: widget.takeHome
                      ? "How long the patient's supply lasts."
                      : 'Sets when the ward runs out and is reminded to reorder.',
                ),
                if (!fromStock) ...[
                  const SizedBox(height: 12),
                  pair(
                    _field(_batch, 'Batch', key: const Key('dispense-batch')),
                    OutlinedButton.icon(
                      key: const Key('dispense-expiry'),
                      onPressed: _pickExpiry,
                      icon: const Icon(LucideIcons.calendar, size: 16),
                      label: Text(_expiry == null ? 'Expiry date' : 'Exp ${DateFormat('d MMM yyyy').format(_expiry!)}'),
                    ),
                  ),
                ],
              ],
              if (returning)
                CheckboxListTile(
                  key: const Key('dispense-settle'),
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  title: const Text('Nothing more will come back (the rest was used on the ward)'),
                  value: _settle,
                  onChanged: (v) => setState(() => _settle = v ?? false),
                ),
              if (widget.takeHome)
                CheckboxListTile(
                  key: const Key('dispense-counselled'),
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  title: const Text('Counselled the patient or carer: how and when to take it, and what to watch for'),
                  value: _counselled,
                  onChanged: (v) => setState(() => _counselled = v ?? false),
                ),
              if (widget.controlled) ...[
                const SizedBox(height: 12),
                WitnessBadgeCheck(
                  key: const Key('dispense-witness'),
                  orderId: _order.id,
                  purpose: 'pharmacy',
                  required: true,
                  onChanged: (a) => setState(() => _witnessId = a?.id),
                ),
              ],
              const SizedBox(height: 12),
              _field(
                _received,
                returning
                    ? 'Returned by'
                    : (widget.takeHome ? 'Given to (patient or carer)' : 'Received on the ward by'),
                key: const Key('dispense-received-by'),
              ),
              const SizedBox(height: 12),
              _field(_notes, 'Notes', key: const Key('dispense-notes')),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(_error!, style: const TextStyle(color: Color(0xFFDC2626), fontSize: 12)),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(
          key: const Key('dispense-submit'),
          onPressed: _submit,
          child: Text(returning ? 'Record return' : 'Dispense'),
        ),
      ],
    );
  }
}
