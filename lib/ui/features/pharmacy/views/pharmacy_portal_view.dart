import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:icrc_fieldhospital/ui/features/common/widgets/app_toast.dart';

import '../../../../app/routes/app_links.dart';
import '../../../../app/routes/app_routes.dart';
import '../../../../data/models/app_permissions.dart';
import '../../../../data/models/clinical_action_models.dart';
import '../../../../data/models/clinical_service.dart';
import '../../../../data/models/drug_product.dart';
import '../../../../data/models/pharmacy_queue.dart';
import '../../../../data/models/pharmacy_stock.dart';
import '../../auth/controllers/auth_controller.dart';
import '../../patient/controllers/patient_controller.dart';
import '../controllers/pharmacy_controller.dart';
import 'pharmacy_discharges_view.dart';
import 'pharmacy_reports_view.dart';
import 'pharmacy_requisitions_view.dart';
import 'pharmacy_stock_view.dart';
import '../../dashboard/widgets/drug_formulary_panel.dart';
import '../../dashboard/widgets/fluid_formulary_panel.dart';
import '../../dashboard/widgets/allergen_catalog_panel.dart';
import '../../../../data/models/prescription.dart';
import 'pharmacy_prescriptions_view.dart';
import '../../../../app/theme/app_theme.dart';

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

  /// The staff who can witness a controlled drug; loaded when null.
  final List<StaffRef>? witnesses;

  /// Raw slug from the /pharmacy-portal/:tab route segment; parsed to a
  /// _PortalView at init time so deep links land on the right view.
  final String? initialTabSlug;

  const PharmacyPortalTab({
    super.key,
    this.canVerify,
    this.canDispense,
    this.canManageStock,
    this.witnesses,
    this.initialTabSlug,
  });

  @override
  State<PharmacyPortalTab> createState() => _PharmacyPortalTabState();
}

class _PharmacyPortalTabState extends State<PharmacyPortalTab> with TickerProviderStateMixin {
  late final PharmacyController _ctrl;
  late final TabController _tabCtrl;
  late final PatientController _patients;
  final _search = TextEditingController();
  final Set<String> _busy = {};
  PharmacyQueueFilter _filter = PharmacyQueueFilter.all;
  List<StaffRef>? _witnessCache;

  bool _can(String permission) =>
      Get.isRegistered<AuthController>() && Get.find<AuthController>().can(permission);
  bool get _canVerify => widget.canVerify ?? _can(AppPermissions.verifyMedicationOrder);
  bool get _canDispense => widget.canDispense ?? _can(AppPermissions.dispenseMedication);
  bool get _canManageStock => widget.canManageStock ?? _can(AppPermissions.manageStock);

  Future<List<StaffRef>> _witnesses() async =>
      widget.witnesses ?? (_witnessCache ??= await _ctrl.witnessCandidates());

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
        final router = GoRouter.maybeOf(context);
        if (router != null) {
          final target = '${Routes.PHARMACY_PORTAL}/${next.slug}';
          try {
            final match = router.configuration.findMatch(Uri.parse(target));
            if (match.isNotEmpty && !match.isError) {
              context.go(target);
            }
          } catch (_) {}
        }
      }
    });
    _ctrl = Get.isRegistered<PharmacyController>()
        ? Get.find<PharmacyController>()
        : Get.put(PharmacyController());
    _patients = Get.find<PatientController>();
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    _search.dispose();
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
    final batches = returning
        ? (_ctrl.stockItems
            .where((s) =>
                order.drugProductId != null &&
                s.drugProductId == order.drugProductId &&
                s.isPharmacy &&
                !s.isExpiredOn(today))
            .toList()
          ..sort(StockItem.compare))
        : ProductStock.dispensable(_ctrl.stockItems, order.drugProductId, today);
    // A prescription's whole course, worked out; the pharmacist can change it.
    final estimate = takeHome && order.isPrescription ? PrescriptionQuantity.estimate(order, product) : null;
    final controlled = product?.isControlled ?? false;
    final witnesses = controlled ? await _witnesses() : const <StaffRef>[];
    if (!context.mounted) return;
    final request = await showDialog<DispenseRequest>(
      context: context,
      builder: (_) => DispenseDialog(
        order: order,
        product: product,
        returning: returning,
        takeHome: takeHome,
        batches: batches,
        controlled: controlled,
        witnesses: witnesses,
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

  Widget _metricPill({
    required String label,
    required String value,
    required IconData icon,
    required Color color,
    required bool isDark,
    bool isAlert = false,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: isAlert ? color.withAlpha(isDark ? 160 : 120) : (isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
          width: isAlert ? 1.5 : 1,
        ),
        boxShadow: [
          BoxShadow(
            color: isDark ? Colors.black.withAlpha(50) : const Color(0xFF64748B).withAlpha(15),
            blurRadius: 4,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              color: color.withAlpha(isDark ? 40 : 22),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, size: 14, color: color),
          ),
          const SizedBox(width: 10),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                value,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.bold,
                  color: isAlert ? color : (isDark ? Colors.white : const Color(0xFF0F172A)),
                  height: 1.1,
                ),
              ),
              Text(
                label,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w500,
                  color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final border = isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0);

    return Obx(() {
      final names = {for (final p in _patients.patients) p.id: p.name};
      final encounters = _patients.allEncounters.toList();
      final allItems = PharmacyQueue.build(
        orders: _ctrl.activeOrders,
        patientNames: names,
        encounters: encounters,
        products: _patients.drugProducts,
      );
      final totalActive = allItems.length;
      final pendingVerify = allItems.where((i) => i.order.isLive && i.order.verificationStatus == VerificationStatus.pending).length;
      final urgentCount = allItems.where((i) => i.order.isLive && i.priorityRank <= 1).length;
      final returnCount = allItems.where((i) => i.toReturn).length;

      return Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFF0284C7).withAlpha(isDark ? 45 : 24),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: const Color(0xFF0284C7).withAlpha(isDark ? 80 : 40),
                    ),
                  ),
                  child: const Icon(LucideIcons.pill, color: Color(0xFF0284C7), size: 26),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(
                            'Pharmacy Portal',
                            style: theme.textTheme.headlineMedium?.copyWith(
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.5,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3.5),
                            decoration: BoxDecoration(
                              color: const Color(0xFF10B981).withAlpha(isDark ? 36 : 22),
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(color: const Color(0xFF10B981).withAlpha(isDark ? 80 : 50)),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  width: 7,
                                  height: 7,
                                  decoration: const BoxDecoration(
                                    color: Color(0xFF10B981),
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                const Text(
                                  'DISPENSARY ACTIVE',
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 0.5,
                                    color: Color(0xFF10B981),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Every active prescription in the hospital, most urgent first: check it, supply the ward, '
                        'and take back what is no longer needed. Nothing here stops a dose being given.',
                        style: TextStyle(
                          fontSize: 13,
                          color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 12,
              runSpacing: 10,
              children: [
                _metricPill(
                  label: 'Prescription Queue',
                  value: '$totalActive',
                  icon: LucideIcons.clipboardList,
                  color: const Color(0xFF0284C7),
                  isDark: isDark,
                ),
                _metricPill(
                  label: 'Needs Verification',
                  value: '$pendingVerify',
                  icon: LucideIcons.shieldAlert,
                  color: pendingVerify > 0 ? const Color(0xFFF59E0B) : const Color(0xFF64748B),
                  isDark: isDark,
                  isAlert: pendingVerify > 0,
                ),
                _metricPill(
                  label: 'STAT / Urgent',
                  value: '$urgentCount',
                  icon: LucideIcons.zap,
                  color: urgentCount > 0 ? const Color(0xFFEF4444) : const Color(0xFF64748B),
                  isDark: isDark,
                  isAlert: urgentCount > 0,
                ),
                _metricPill(
                  label: 'Ward Returns',
                  value: '$returnCount',
                  icon: LucideIcons.undo2,
                  color: returnCount > 0 ? const Color(0xFF3B82F6) : const Color(0xFF64748B),
                  isDark: isDark,
                ),
              ],
            ),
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
                  SingleChildScrollView(
                    padding: const EdgeInsets.only(top: 8, bottom: 24),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: _queue(context, names, encounters, isDark, border),
                    ),
                  ),
                  SingleChildScrollView(
                    padding: const EdgeInsets.only(top: 8, bottom: 24),
                    child: PharmacyPrescriptionsView(
                      canDispense: _canDispense,
                      onSupply: (order, product) => _takeHome(context, order, product),
                    ),
                  ),
                  SingleChildScrollView(
                    padding: const EdgeInsets.only(top: 8, bottom: 24),
                    child: PharmacyDischargesView(
                      canDispense: _canDispense,
                      onTakeHome: (order, product) => _takeHome(context, order, product),
                    ),
                  ),
                  SingleChildScrollView(
                    padding: const EdgeInsets.only(top: 8, bottom: 24),
                    child: PharmacyStockView(canManage: _canManageStock, loadWitnesses: _witnesses),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(top: 8, bottom: 24),
                    child: PharmacyRequisitionsView(canManage: _canManageStock, loadWitnesses: _witnesses),
                  ),
                  const Padding(
                    padding: EdgeInsets.only(top: 8, bottom: 24),
                    child: PharmacyReportsView(),
                  ),
                  SingleChildScrollView(
                    padding: const EdgeInsets.only(top: 8, bottom: 24),
                    child: _log(names, encounters, isDark, border),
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

  List<Widget> _queue(
    BuildContext context,
    Map<String, String> names,
    List<ClinicalService> encounters,
    bool isDark,
    Color border,
  ) {
    final items = PharmacyQueue.build(
      orders: _ctrl.activeOrders,
      patientNames: names,
      encounters: encounters,
      products: _patients.drugProducts,
    );
    final counts = PharmacyQueue.counts(items);
    final shown = PharmacyQueue.apply(items, filter: _filter, query: _search.text);
    return [
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final f in PharmacyQueueFilter.values)
            ChoiceChip(
              key: Key('pharmacy-filter-${f.name}'),
              label: Text(
                '${f.label} (${counts[f]})',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: _filter == f ? FontWeight.w700 : FontWeight.w500,
                  color: _filter == f
                      ? (isDark ? const Color(0xFF60A5FA) : const Color(0xFF1D4ED8))
                      : (isDark ? const Color(0xFFCBD5E1) : const Color(0xFF475569)),
                ),
              ),
              selected: _filter == f,
              selectedColor: isDark ? const Color(0xFF1E3A5F) : const Color(0xFFEFF6FF),
              backgroundColor: isDark ? const Color(0xFF1E293B) : const Color(0xFFF8FAFC),
              side: BorderSide(
                color: _filter == f
                    ? (isDark ? const Color(0xFF3B82F6) : AppTheme.action)
                    : border,
              ),
              onSelected: (_) => setState(() => _filter = f),
            ),
        ],
      ),
      const SizedBox(height: 12),
      TextField(
        key: const Key('pharmacy-search'),
        controller: _search,
        onChanged: (_) => setState(() {}),
        decoration: InputDecoration(
          hintText: 'Search by drug, patient, ward or ICRC ID...',
          hintStyle: TextStyle(
            color: isDark ? const Color(0xFF64748B) : const Color(0xFF94A3B8),
            fontSize: 13.5,
          ),
          prefixIcon: Icon(
            LucideIcons.search,
            size: 18,
            color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
          ),
          suffixIcon: _search.text.isEmpty
              ? null
              : IconButton(
                  icon: const Icon(LucideIcons.x, size: 16, color: Colors.grey),
                  onPressed: () => setState(_search.clear),
                ),
          contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          filled: true,
          fillColor: isDark ? const Color(0xFF1E293B) : Colors.white,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: BorderSide(color: border),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: BorderSide(color: border),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: const BorderSide(color: Color(0xFF0284C7), width: 1.5),
          ),
        ),
      ),
      const Divider(height: 32),
      if (!_ctrl.loaded.value)
        const Padding(
          padding: EdgeInsets.all(32),
          child: Center(child: CircularProgressIndicator()),
        )
      else if (_ctrl.error.value != null)
        Text(
          'Prescriptions could not be loaded: ${_ctrl.error.value}',
          style: const TextStyle(color: Color(0xFFDC2626)),
        )
      else if (shown.isEmpty)
        _empty(items.isEmpty)
      else
        for (final item in shown) _card(context, item, isDark, border),
    ];
  }

  Widget _empty(bool queueEmpty) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 48),
        child: Column(
          children: [
            const Icon(LucideIcons.pill, size: 40, color: Colors.grey),
            const SizedBox(height: 12),
            Text(
              queueEmpty ? 'No active prescriptions' : 'Nothing matches',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 4),
            Text(
              queueEmpty
                  ? 'Prescriptions appear here as soon as they are written.'
                  : 'Try another filter or search.',
              style: const TextStyle(color: Colors.grey, fontSize: 13),
            ),
          ],
        ),
      );

  Widget _badge(String text, Color color) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
        decoration: BoxDecoration(
          color: color.withAlpha(28),
          borderRadius: BorderRadius.circular(5),
          border: Border.all(color: color.withAlpha(70), width: 0.8),
        ),
        child: Text(
          text,
          style: TextStyle(
            fontSize: 10.5,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.3,
            color: color,
          ),
        ),
      );

  Widget? _verificationBadge(PharmacyQueueItem item) {
    if (!item.order.isLive) return null;
    switch (item.order.verificationStatus) {
      case VerificationStatus.pending:
        return _badge('NEEDS VERIFICATION', const Color(0xFFD97706));
      case VerificationStatus.queried:
        return _badge('QUERIED', const Color(0xFFDC2626));
      case VerificationStatus.verified:
        return _badge('VERIFIED', const Color(0xFF16A34A));
      case VerificationStatus.notRequired:
        return null;
    }
  }

  Widget? _supplyBadge(PharmacyQueueItem item) {
    if (item.toReturn) {
      return _badge('TO RETURN ${item.order.supply!.quantityLabel.toUpperCase()}', const Color(0xFF2563EB));
    }
    if (!item.order.isLive) return null;
    switch (item.supplyState) {
      case SupplyState.none:
        return _badge('NO SUPPLY', const Color(0xFF64748B));
      case SupplyState.endingSoon:
        return _badge('SUPPLY ENDS SOON', const Color(0xFFD97706));
      case SupplyState.ranOut:
        return _badge('SUPPLY RAN OUT', const Color(0xFFDC2626));
      case SupplyState.ok:
        return null;
    }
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

  Widget _card(BuildContext context, PharmacyQueueItem item, bool isDark, Color border) {
    final o = item.order;
    final priority = item.priorityLabel;
    final verification = _verificationBadge(item);
    final supplyBadge = _supplyBadge(item);
    final checkLine = _checkLine(o);
    final supplyLine = _supplyLine(o);
    final busy = _busy.contains(o.id);
    final muted = TextStyle(fontSize: 12, color: isDark ? Colors.white60 : Colors.grey.shade600);
    final details = [
      item.patientName,
      if (item.location.isNotEmpty) item.location,
      if (!o.isLive) 'stopped (${o.status.displayName.toLowerCase()})',
      'ordered ${DateFormat('d MMM, HH:mm').format(o.createdAt)}',
    ].join('  ·  ');

    final isStat = item.priorityRank <= 1;
    final accentColor = isStat
        ? const Color(0xFFEF4444)
        : (item.toReturn
            ? const Color(0xFF3B82F6)
            : (item.awaitsPharmacy
                ? const Color(0xFFF59E0B)
                : (item.priorityRank == 2 ? const Color(0xFFF59E0B) : border)));

    return Container(
      key: ValueKey('pharmacy-order-${o.id}'),
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: accentColor,
          width: isStat ? 2 : 1,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withAlpha(isDark ? 60 : 10),
            blurRadius: 4,
            offset: const Offset(0, 1),
          ),
        ],
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      o.medicationName,
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15.5),
                    ),
                    if (o.formulation != null)
                      Text(o.formulation!, style: const TextStyle(fontSize: 13, color: Color(0xFF64748B))),
                    if (priority != null)
                      _badge(priority, item.priorityRank <= 1 ? const Color(0xFFDC2626) : const Color(0xFFD97706)),
                    ?verification,
                    ?supplyBadge,
                    if (item.isOnHold) _badge('ON HOLD', const Color(0xFF64748B)),
                    if (item.isChange) _badge('CHANGED', const Color(0xFF2563EB)),
                    if (item.isControlled) _badge('CONTROLLED', const Color(0xFFDC2626)),
                    if (item.isHighAlert) _badge('HIGH ALERT', const Color(0xFFD97706)),
                    if (!item.isInFormulary) _badge('NOT IN FORMULARY', const Color(0xFF7C3AED)),
                  ],
                ),
                Container(
                  margin: const EdgeInsets.only(top: 8, bottom: 6),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: isDark ? const Color(0xFF0F172A).withAlpha(160) : const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(LucideIcons.clock, size: 13, color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B)),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          item.regimen,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: isDark ? const Color(0xFFE2E8F0) : const Color(0xFF1E293B),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Text(details, style: muted),
                ),
                if (o.indication != null && o.indication!.trim().isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text('Indication: ${o.indication}', style: muted),
                  ),
                if (supplyLine != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Row(
                      children: [
                        Icon(LucideIcons.packageCheck, size: 13, color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B)),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(supplyLine, key: ValueKey('pharmacy-supply-${o.id}'), style: muted),
                        ),
                      ],
                    ),
                  ),
                if (checkLine != null)
                  Container(
                    margin: const EdgeInsets.only(top: 8),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: (item.isQueried ? const Color(0xFFEF4444) : const Color(0xFF10B981))
                          .withAlpha(isDark ? 30 : 15),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(
                        color: (item.isQueried ? const Color(0xFFEF4444) : const Color(0xFF10B981))
                            .withAlpha(isDark ? 80 : 40),
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          item.isQueried ? LucideIcons.helpCircle : LucideIcons.checkCircle2,
                          size: 14,
                          color: item.isQueried ? const Color(0xFFEF4444) : const Color(0xFF10B981),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            checkLine,
                            key: ValueKey('pharmacy-check-${o.id}'),
                            style: muted.copyWith(
                              color: item.isQueried
                                  ? (isDark ? const Color(0xFFFCA5A5) : const Color(0xFFB91C1C))
                                  : (isDark ? const Color(0xFF86EFAC) : const Color(0xFF15803D)),
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 14),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              if (_canVerify && item.awaitsPharmacy) ...[
                FilledButton.icon(
                  key: ValueKey('pharmacy-verify-${o.id}'),
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF10B981),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                  onPressed: busy ? null : () => _record(o, VerificationStatus.verified),
                  icon: const Icon(LucideIcons.check, size: 15),
                  label: const Text('Verify', style: TextStyle(fontWeight: FontWeight.bold)),
                ),
                const SizedBox(height: 6),
                OutlinedButton.icon(
                  key: ValueKey('pharmacy-query-${o.id}'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFFEF4444),
                    side: BorderSide(color: const Color(0xFFEF4444).withAlpha(isDark ? 140 : 100)),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                  onPressed: busy ? null : () => _query(context, o),
                  icon: const Icon(LucideIcons.messageSquare, size: 15),
                  label: Text(item.isQueried ? 'Query again' : 'Query'),
                ),
                const SizedBox(height: 6),
              ],
              if (_canDispense && o.isLive) ...[
                OutlinedButton.icon(
                  key: ValueKey('pharmacy-dispense-${o.id}'),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                  onPressed: busy ? null : () => _dispense(context, item, returning: false),
                  icon: const Icon(LucideIcons.package, size: 15),
                  label: Text(
                    o.supply?.lastDispensedAt == null ? 'Dispense' : 'Refill',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
                const SizedBox(height: 6),
              ],
              if (_canDispense && (o.supply?.hasStock ?? false)) ...[
                OutlinedButton.icon(
                  key: ValueKey('pharmacy-return-${o.id}'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFF3B82F6),
                    side: BorderSide(color: const Color(0xFF3B82F6).withAlpha(isDark ? 140 : 100)),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                  onPressed: busy ? null : () => _dispense(context, item, returning: true),
                  icon: const Icon(LucideIcons.undo2, size: 15),
                  label: const Text('Return'),
                ),
                const SizedBox(height: 6),
              ],
              TextButton.icon(
                key: ValueKey('pharmacy-open-${o.id}'),
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                ),
                icon: const Icon(LucideIcons.externalLink, size: 14),
                label: const Text('Open chart', style: TextStyle(fontSize: 12)),
                onPressed: () => context.go(AppLinks.encounter(o.encounterId, tab: EncounterTab.medications)),
              ),
            ],
          ),
        ],
      ),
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

  Widget _log(Map<String, String> names, List<ClinicalService> encounters, bool isDark, Color border) {
    final day = _ctrl.logDay.value;
    final today = DateTime.now();
    final isToday = day.year == today.year && day.month == today.month && day.day == today.day;
    final encounterById = {for (final e in encounters) e.id: e};
    final groups = <String, List<DispenseEvent>>{};
    for (final e in _ctrl.dayEvents) {
      final ward = PharmacyQueue.wardOf(encounterById[e.encounterId]);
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
          if (_ctrl.dayEvents.isEmpty)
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

  /// A controlled drug: someone must witness it.
  final bool controlled;
  final List<StaffRef> witnesses;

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
    this.witnesses = const [],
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
    if (!widget.returning && widget.batches.isNotEmpty) _stock = widget.batches.first;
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
    for (final c in [_quantity, _unit, _days, _batch, _received, _notes]) {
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
    final stock = _stock;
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
      }
    } else if (quantity == 0) {
      error = 'Enter the quantity dispensed.';
    } else if (daysText.isNotEmpty && (days == null || days <= 0)) {
      error = 'Days covered must be a whole number above zero.';
    } else if (stock != null && quantity > stock.quantityOnHand) {
      error = 'Only ${stock.quantityLabel} of batch ${stock.batchNumber} is in stock.';
    }
    if (error == null && widget.controlled && _witnessId == null) {
      error = 'A controlled drug needs a witness.';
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
      witnessId: _witnessId,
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
              _stock = widget.batches.firstWhereOrNull((b) => b.id == v);
              if (_stock != null) _unit.text = _stock!.unit;
            }),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final returning = widget.returning;
    final fromStock = _stock != null;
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
              if (widget.batches.isNotEmpty) ...[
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
              if (widget.controlled) ...[
                const SizedBox(height: 12),
                WitnessField(
                  key: const Key('dispense-witness'),
                  witnesses: widget.witnesses,
                  value: _witnessId,
                  onChanged: (v) => setState(() => _witnessId = v),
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
