import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/models/app_permissions.dart';
import '../../../../data/models/drug_product.dart';
import '../../../../data/models/pharmacy_stock.dart';
import '../../../../data/models/stock_requisition.dart';
import '../../../../data/models/ward.dart';
import '../../../../data/services/database_service.dart';
import '../../auth/controllers/auth_controller.dart';
import '../../patient/controllers/patient_controller.dart';
import 'package:icrc_fieldhospital/ui/design_system/design_system.dart';

/// One product on the ward's shelf: its in-date quantity and whether any
/// of it expires soon.
class _WardProductStock {
  final DrugProduct product;
  final double onHand;
  final String unit;
  final bool expiringSoon;

  const _WardProductStock({
    required this.product,
    required this.onHand,
    required this.unit,
    required this.expiringSoon,
  });
}

/// The ward's own stock (20260915100000): what the shelf holds, batch
/// detail on tap, and the requisition that asks the pharmacy for more.
/// A dose given on this ward is taken off this shelf automatically, so
/// what is shown here is what is left to give.
class WardStockCard extends StatefulWidget {
  final Ward ward;

  const WardStockCard({super.key, required this.ward});

  @override
  State<WardStockCard> createState() => _WardStockCardState();
}

class _WardStockCardState extends State<WardStockCard> {
  final DatabaseService _db = Get.find<DatabaseService>();
  PatientController get _patients => Get.find<PatientController>();
  bool get _canRequest =>
      Get.isRegistered<AuthController>() && Get.find<AuthController>().can(AppPermissions.requestWardStock);

  final RxList<StockItem> _items = <StockItem>[].obs;
  StreamSubscription<List<StockItem>>? _sub;

  /// This ward's asks still open, or delivered and not yet confirmed
  /// (20261220200005).
  final RxList<StockRequisition> _requisitions = <StockRequisition>[].obs;
  StreamSubscription<List<StockRequisition>>? _reqSub;
  String _query = '';
  final _searchCtrl = TextEditingController();

  /// Whether the shelf has been read yet, and why it could not be: a
  /// failed read used to look like an empty shelf.
  final RxBool _loaded = false.obs;
  final Rxn<String> _stockError = Rxn<String>();
  final Rxn<String> _requisitionError = Rxn<String>();

  @override
  void initState() {
    super.initState();
    _listen();
  }

  void _listen() {
    _sub?.cancel();
    _reqSub?.cancel();
    _stockError.value = null;
    _requisitionError.value = null;
    _sub = _db.getStockItemsStream().listen((items) {
      _items.assignAll(items);
      _loaded.value = true;
      _stockError.value = null;
    }, onError: (Object e) => _stockError.value = '$e'.replaceFirst('Bad state: ', ''));
    final here = wardLocation(widget.ward.id).toLowerCase();
    _reqSub = _db.getStockRequisitionsStream().listen((all) {
      _requisitions.assignAll(
        all.where((r) => r.location.trim().toLowerCase() == here && (r.status.isOpen || r.awaitsReceipt)),
      );
      _requisitionError.value = null;
    }, onError: (Object e) => _requisitionError.value = '$e'.replaceFirst('Bad state: ', ''));
  }

  @override
  void dispose() {
    _sub?.cancel();
    _reqSub?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  List<_WardProductStock> get _shelf {
    final today = DateTime.now();
    final location = wardLocation(widget.ward.id).toLowerCase();
    final byProduct = <String, List<StockItem>>{};
    for (final i in _items) {
      if (i.quantityOnHand > 0 && i.location.trim().toLowerCase() == location) {
        byProduct.putIfAbsent(i.drugProductId, () => []).add(i);
      }
    }
    final result = <_WardProductStock>[];
    for (final p in _patients.drugProducts) {
      final batches = [...?byProduct[p.id]]..sort(StockItem.compare);
      if (batches.isEmpty) continue;
      final inDate = batches.where((b) => !b.isExpiredOn(today)).toList();
      result.add(
        _WardProductStock(
          product: p,
          onHand: inDate.fold(0.0, (sum, b) => sum + b.quantityOnHand),
          unit: batches.first.unit,
          expiringSoon: inDate.any((b) => b.expiresWithin(today, ProductStock.expiryWarning)),
        ),
      );
    }
    final q = _query.trim().toLowerCase();
    final shown = q.isEmpty ? result : result.where((s) => s.product.label.toLowerCase().contains(q)).toList();
    return shown;
  }

  List<StockItem> _batchesOf(String productId) {
    final location = wardLocation(widget.ward.id).toLowerCase();
    return _items
        .where(
          (i) => i.drugProductId == productId && i.quantityOnHand > 0 && i.location.trim().toLowerCase() == location,
        )
        .toList()
      ..sort(StockItem.compare);
  }

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final shelf = _shelf;
      final error = _stockError.value;
      final loaded = _loaded.value;

      return AppCard(
        key: Key('ward-stock-${widget.ward.id}'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AppSectionHeader(
              title: 'Ward stock: ${widget.ward.name}',
              icon: LucideIcons.package,
              tintTitle: false,
              subtitle: "What this ward's shelf holds, each product's batches on tap, and what the ward has "
                  'asked the pharmacy for. Doses given on this ward come off this shelf automatically.',
            ),
            if (_canRequest) ...[
              const SizedBox(height: AppSpacing.md),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: FilledButton.icon(
                  key: const Key('ward-stock-request'),
                  icon: const Icon(LucideIcons.truck, size: AppDimensions.iconSm),
                  label: const Text('Request resupply'),
                  onPressed: () => _requestResupply(context),
                ),
              ),
            ],
            const SizedBox(height: AppSpacing.md),
            AppSearchField(
              key: const Key('ward-stock-search'),
              controller: _searchCtrl,
              hintText: 'Search the shelf...',
              onChanged: (v) => setState(() => _query = v),
            ),
            const SizedBox(height: AppSpacing.md),
            if (error != null)
              AppErrorState(
                key: const Key('ward-stock-error'),
                title: "Could not read the ward's shelf",
                message: error,
                onRetry: _listen,
              )
            else if (!loaded)
              const AppLoadingState(key: Key('ward-stock-loading'))
            else if (shelf.isEmpty)
              AppEmptyState(
                key: const Key('ward-stock-empty'),
                icon: LucideIcons.packageOpen,
                title: _query.trim().isEmpty ? "No stock on this ward's shelf yet." : 'Nothing on the shelf matches.',
              )
            else
              ...shelf.map((s) => _productRow(context, s)),
            ..._requisitionSection(context),
          ],
        ),
      );
    });
  }

  static final _at = DateFormat('d MMM HH:mm');

  String get _me => Get.isRegistered<AuthController>() ? (Get.find<AuthController>().user.value?.uid ?? '') : '';

  /// The ward's asks on their way: what is waiting on the pharmacy, and
  /// what arrived and is to be confirmed.
  List<Widget> _requisitionSection(BuildContext context) {
    final list = _requisitions.toList()..sort((a, b) => b.requestedAt.compareTo(a.requestedAt));
    final failed = _requisitionError.value;
    if (failed != null) {
      return [
        const SizedBox(height: AppSpacing.lg),
        Text(
          "Could not read the ward's requisitions: $failed",
          key: const Key('ward-requisitions-error'),
          style: context.text.bodySmall.copyWith(color: context.colors.dangerStrong),
        ),
      ];
    }
    if (list.isEmpty) return const [];
    final colors = context.colors;
    String product(String id) => _patients.drugProducts.firstWhereOrNull((p) => p.id == id)?.label ?? 'Unknown product';
    return [
      const SizedBox(height: AppSpacing.lg),
      Text('Requisitions', style: context.text.sectionTitle),
      const SizedBox(height: AppSpacing.sm),
      for (final r in list)
        Padding(
          key: ValueKey('ward-requisition-${r.id}'),
          padding: const EdgeInsets.only(bottom: AppSpacing.sm),
          child: AppInset(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.xs,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    AppBadge(
                      label: r.awaitsReceipt ? 'Delivered: confirm receipt' : r.status.label,
                      color: r.awaitsReceipt ? colors.successStrong : colors.infoStrong,
                      outlined: true,
                    ),
                    if (r.isUrgent) AppBadge(label: 'Urgent', color: colors.dangerStrong, uppercase: true),
                    Text('asked ${_at.format(r.requestedAt)}', style: context.text.caption),
                  ],
                ),
                const SizedBox(height: AppSpacing.xs),
                for (final l in r.lines) Text('${product(l.drugProductId)}: ${l.label}', style: context.text.bodySmall),
                if (_canRequest && (r.awaitsReceipt || (r.canBeWithdrawn && r.requestedById == _me))) ...[
                  const SizedBox(height: AppSpacing.sm),
                  Wrap(
                    spacing: AppSpacing.sm,
                    runSpacing: AppSpacing.sm,
                    children: [
                      if (r.awaitsReceipt)
                        FilledButton.icon(
                          key: ValueKey('ward-requisition-received-${r.id}'),
                          icon: const Icon(LucideIcons.packageCheck, size: AppDimensions.iconSm),
                          label: const Text('Confirm received'),
                          onPressed: () => _confirmReceived(r),
                        ),
                      if (r.canBeWithdrawn && r.requestedById == _me)
                        OutlinedButton.icon(
                          key: ValueKey('ward-requisition-withdraw-${r.id}'),
                          icon: const Icon(LucideIcons.x, size: AppDimensions.iconSm),
                          label: const Text('Withdraw'),
                          onPressed: () => _withdraw(r),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
    ];
  }

  Future<void> _confirmReceived(StockRequisition r) async {
    final note = await showAppDialog<String>(
      context: context,
      builder: (_) => const _NoteDialog(
        title: 'Confirm received',
        label: 'Anything missing or damaged',
        action: 'Confirm received',
        required: false,
      ),
    );
    if (note == null) return;
    await _attempt(
      () => _db.confirmRequisitionReceipt(id: r.id, note: note.isEmpty ? null : note),
      'Receipt confirmed.',
    );
  }

  Future<void> _withdraw(StockRequisition r) async {
    final reason = await showAppDialog<String>(
      context: context,
      builder: (_) => const _NoteDialog(title: 'Withdraw requisition', label: 'Why *', action: 'Withdraw'),
    );
    if (reason == null) return;
    await _attempt(() => _db.cancelStockRequisition(id: r.id, reason: reason), 'Requisition withdrawn.');
  }

  Future<void> _attempt(Future<void> Function() action, String done) async {
    try {
      await action();
      if (mounted) AppToast.info('Ward stock', done);
    } on StateError catch (e) {
      if (mounted) AppToast.error('Ward stock', e.message);
    }
  }

  Widget _productRow(BuildContext context, _WardProductStock s) {
    final colors = context.colors;
    final low = s.onHand <= 0;
    final color = low
        ? colors.dangerStrong
        : s.expiringSoon
        ? colors.warningStrong
        : colors.successStrong;
    return InkWell(
      key: ValueKey('ward-stock-product-${s.product.id}'),
      borderRadius: AppRadius.buttonAll,
      onTap: () => _showBatches(context, s),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
        // The quantity wraps under a long name at a large text size; it is
        // never cut short.
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.xxs,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(s.product.label, style: context.text.body.copyWith(fontWeight: FontWeight.w600)),
                  if (s.expiringSoon && !low) AppBadge(label: 'Expires soon', color: color),
                  Text(
                    low ? 'none in date' : '${_fmt(s.onHand)} ${s.unit}',
                    style: context.text.body.copyWith(fontWeight: FontWeight.w700, color: color),
                  ),
                ],
              ),
            ),
            const SizedBox(width: AppSpacing.xs),
            Icon(LucideIcons.chevronRight, size: AppDimensions.iconSm, color: colors.iconFaint),
          ],
        ),
      ),
    );
  }

  void _showBatches(BuildContext context, _WardProductStock s) {
    final today = DateTime.now();
    final batches = _batchesOf(s.product.id);
    showAppDialog<void>(
      context: context,
      builder: (dialog) => AppDialog(
        title: '${s.product.label}: batches',
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final b in batches)
              Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Batch ${b.batchNumber}: ${b.quantityLabel}', style: dialog.text.body),
                    Text(
                      'Expires ${stockDate(b.expiryDate)}${b.isExpiredOn(today) ? ' (expired)' : ''}',
                      style: dialog.text.bodySmall.copyWith(
                        color: b.isExpiredOn(today) ? dialog.colors.dangerStrong : null,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _requestResupply(BuildContext context) async {
    final location = wardLocation(widget.ward.id);
    final result =
        await showAppDialog<({List<StockRequisitionLineDraft> lines, RequisitionPriority priority, String? note})>(
          context: context,
          builder: (dialog) => _RequestDialog(wardName: widget.ward.name, shelf: _shelf),
        );
    if (result == null || result.lines.isEmpty) return;
    await _attempt(
      () => _db.createStockRequisition(
        location: location,
        lines: result.lines,
        priority: result.priority,
        note: result.note,
      ),
      'Requisition sent to the pharmacy.',
    );
  }
}

String _fmt(double v) => v == v.roundToDouble() ? v.toInt().toString() : v.toString();

/// What the ward is asking the pharmacy for: products and quantities,
/// routine or urgent.
class _RequestDialog extends StatefulWidget {
  final String wardName;
  final List<_WardProductStock> shelf;

  const _RequestDialog({required this.wardName, required this.shelf});

  @override
  State<_RequestDialog> createState() => _RequestDialogState();
}

class _RequestDialogState extends State<_RequestDialog> {
  PatientController get _patients => Get.find<PatientController>();

  final List<StockRequisitionLineDraft> _lines = [];
  final Map<String, TextEditingController> _quantities = {};
  RequisitionPriority _priority = RequisitionPriority.routine;
  final _noteCtrl = TextEditingController();
  String? _error;

  @override
  void dispose() {
    for (final c in _quantities.values) {
      c.dispose();
    }
    _noteCtrl.dispose();
    super.dispose();
  }

  TextEditingController _qtyFor(String productId) => _quantities.putIfAbsent(productId, () => TextEditingController());

  @override
  Widget build(BuildContext context) {
    final products = _patients.drugProducts.where((p) => p.isActive).toList()..sort(DrugProduct.compare);
    final selected = _lines.map((l) => l.drugProductId).toSet();

    return AppDialog(
      title: 'Request resupply: ${widget.wardName}',
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(key: const Key('ward-stock-request-send'), onPressed: _submit, child: const Text('Send')),
      ],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              for (final p in RequisitionPriority.values)
                ChoiceChip(
                  label: Text(p.label),
                  selected: _priority == p,
                  onSelected: (_) => setState(() => _priority = p),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          TextField(
            controller: _noteCtrl,
            decoration: const InputDecoration(labelText: 'Note (optional)', isDense: true),
          ),
          const SizedBox(height: AppSpacing.md),
          Text('Products', style: context.text.label),
          const SizedBox(height: AppSpacing.xs),
          // The dialog's body scrolls; the products are a plain column in it.
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final p in products)
                CheckboxListTile(
                  dense: true,
                  value: selected.contains(p.id),
                  title: Text(p.label, style: context.text.body),
                  subtitle: selected.contains(p.id)
                      ? TextField(
                          controller: _qtyFor(p.id),
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
                          decoration: InputDecoration(hintText: 'Quantity in ${p.dispensingUnit}', isDense: true),
                        )
                      : null,
                  onChanged: (v) => setState(() {
                    if (v == true) {
                      _lines.add(StockRequisitionLineDraft(drugProductId: p.id, quantity: 0, unit: p.dispensingUnit));
                    } else {
                      _lines.removeWhere((l) => l.drugProductId == p.id);
                    }
                  }),
                ),
            ],
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.sm),
              child: Text(_error!, style: context.text.bodySmall.copyWith(color: context.colors.dangerStrong)),
            ),
        ],
      ),
    );
  }

  void _submit() {
    final drafts = <StockRequisitionLineDraft>[];
    for (final l in _lines) {
      final c = _quantities[l.drugProductId];
      final qty = double.tryParse(c?.text.trim() ?? '');
      if (qty == null || qty <= 0) {
        setState(() => _error = 'Enter a quantity above zero for every product.');
        return;
      }
      drafts.add(StockRequisitionLineDraft(drugProductId: l.drugProductId, quantity: qty, unit: l.unit));
    }
    if (drafts.isEmpty) {
      setState(() => _error = 'Pick at least one product.');
      return;
    }
    Navigator.pop(context, (
      lines: drafts,
      priority: _priority,
      note: _noteCtrl.text.trim().isEmpty ? null : _noteCtrl.text.trim(),
    ));
  }
}

/// A note, or null when cancelled; [required] refuses a blank one.
class _NoteDialog extends StatefulWidget {
  final String title;
  final String label;
  final String action;
  final bool required;

  const _NoteDialog({required this.title, required this.label, required this.action, this.required = true});

  @override
  State<_NoteDialog> createState() => _NoteDialogState();
}

class _NoteDialogState extends State<_NoteDialog> {
  final _note = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  void _submit() {
    final text = _note.text.trim();
    if (widget.required && text.isEmpty) {
      setState(() => _error = 'Enter a reason.');
      return;
    }
    Navigator.pop(context, text);
  }

  @override
  Widget build(BuildContext context) => AppDialog(
    title: widget.title,
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
      FilledButton(key: const Key('ward-note-submit'), onPressed: _submit, child: Text(widget.action)),
    ],
    child: TextField(
      key: const Key('ward-note'),
      controller: _note,
      autofocus: true,
      maxLines: null,
      decoration: InputDecoration(labelText: widget.label, errorText: _error),
    ),
  );
}
