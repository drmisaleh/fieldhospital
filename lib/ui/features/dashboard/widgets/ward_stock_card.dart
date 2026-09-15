import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/models/app_permissions.dart';
import '../../../../data/models/drug_product.dart';
import '../../../../data/models/pharmacy_stock.dart';
import '../../../../data/models/stock_requisition.dart';
import '../../../../data/models/ward.dart';
import '../../../../data/services/database_service.dart';
import '../../auth/controllers/auth_controller.dart';
import '../../patient/controllers/patient_controller.dart';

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
      Get.isRegistered<AuthController>() &&
      Get.find<AuthController>().can(AppPermissions.requestWardStock);

  final RxList<StockItem> _items = <StockItem>[].obs;
  StreamSubscription<List<StockItem>>? _sub;
  String _query = '';
  final _searchCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _sub = _db.getStockItemsStream().listen(_items.assignAll, onError: (Object _) {});
  }

  @override
  void dispose() {
    _sub?.cancel();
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
      result.add(_WardProductStock(
        product: p,
        onHand: inDate.fold(0.0, (sum, b) => sum + b.quantityOnHand),
        unit: batches.first.unit,
        expiringSoon: inDate.any((b) => b.expiresWithin(today, ProductStock.expiryWarning)),
      ));
    }
    final q = _query.trim().toLowerCase();
    final shown = q.isEmpty
        ? result
        : result.where((s) => s.product.label.toLowerCase().contains(q)).toList();
    return shown;
  }

  List<StockItem> _batchesOf(String productId) {
    final location = wardLocation(widget.ward.id).toLowerCase();
    return _items
        .where((i) =>
            i.drugProductId == productId &&
            i.quantityOnHand > 0 &&
            i.location.trim().toLowerCase() == location)
        .toList()
      ..sort(StockItem.compare);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final border = isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0);

    return Obx(() {
      final shelf = _shelf;

      return Container(
        key: Key('ward-stock-${widget.ward.id}'),
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF1E293B) : Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(LucideIcons.package, size: 18, color: theme.colorScheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Ward Stock',
                    style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                  ),
                ),
                if (_canRequest)
                  FilledButton.icon(
                    key: const Key('ward-stock-request'),
                    style: FilledButton.styleFrom(
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    ),
                    icon: const Icon(LucideIcons.truck, size: 16),
                    label: const Text('Request resupply'),
                    onPressed: () => _requestResupply(context),
                  ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'Doses given on this ward come off this shelf automatically.',
              style: TextStyle(fontSize: 12, color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B)),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('ward-stock-search'),
              controller: _searchCtrl,
              onChanged: (v) => setState(() => _query = v),
              decoration: InputDecoration(
                hintText: 'Search the shelf...',
                hintStyle: TextStyle(
                  color: isDark ? const Color(0xFF64748B) : const Color(0xFF94A3B8),
                  fontSize: 13.5,
                ),
                prefixIcon: const Icon(LucideIcons.search, size: 16),
                isDense: true,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
              ),
            ),
            const SizedBox(height: 12),
            if (shelf.isEmpty)
              Padding(
                key: const Key('ward-stock-empty'),
                padding: const EdgeInsets.symmetric(vertical: 24),
                child: Center(
                  child: Text(
                    'No stock on this ward\'s shelf yet.',
                    style: TextStyle(color: isDark ? const Color(0xFF64748B) : const Color(0xFF94A3B8)),
                  ),
                ),
              )
            else
              ...shelf.map((s) => _productRow(context, isDark, s)),
          ],
        ),
      );
    });
  }

  Widget _productRow(BuildContext context, bool isDark, _WardProductStock s) {
    final low = s.onHand <= 0;
    final color = low
        ? const Color(0xFFDC2626)
        : s.expiringSoon
            ? const Color(0xFFD97706)
            : const Color(0xFF059669);
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: () => _showBatches(context, s),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            Expanded(
              child: Text(
                s.product.label,
                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
              ),
            ),
            if (s.expiringSoon && !low)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Icon(LucideIcons.clockAlert, size: 14, color: color),
              ),
            Text(
              low ? 'none in date' : '${_fmt(s.onHand)} ${s.unit}',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: color),
            ),
            const SizedBox(width: 6),
            Icon(LucideIcons.chevronRight, size: 14, color: isDark ? const Color(0xFF475569) : const Color(0xFF94A3B8)),
          ],
        ),
      ),
    );
  }

  void _showBatches(BuildContext context, _WardProductStock s) {
    final today = DateTime.now();
    final batches = _batchesOf(s.product.id);
    showDialog<void>(
      context: context,
      builder: (dialog) => SimpleDialog(
        title: Text('${s.product.label} — batches'),
        children: [
          for (final b in batches)
            ListTile(
              dense: true,
              title: Text('Batch ${b.batchNumber} — ${b.quantityLabel}'),
              subtitle: Text(
                'Expires ${stockDate(b.expiryDate)}'
                '${b.isExpiredOn(today) ? ' (expired)' : ''}',
                style: TextStyle(
                  color: b.isExpiredOn(today) ? const Color(0xFFDC2626) : null,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _requestResupply(BuildContext context) async {
    final location = wardLocation(widget.ward.id);
    final result = await showDialog<({List<StockRequisitionLineDraft> lines, RequisitionPriority priority, String? note})>(
      context: context,
      builder: (dialog) => _RequestDialog(wardName: widget.ward.name, shelf: _shelf),
    );
    if (result == null || result.lines.isEmpty) return;
    try {
      await _db.createStockRequisition(
        location: location,
        lines: result.lines,
        priority: result.priority,
        note: result.note,
      );
      if (!mounted) return;
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        const SnackBar(
          content: Text('Requisition sent to the pharmacy.'),
          backgroundColor: Color(0xFF065F46),
        ),
      );
    } on StateError catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(content: Text(e.message), backgroundColor: const Color(0xFFDC2626)),
      );
    }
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

  TextEditingController _qtyFor(String productId) =>
      _quantities.putIfAbsent(productId, () => TextEditingController());

  @override
  Widget build(BuildContext context) {
    final products = _patients.drugProducts.where((p) => p.isActive).toList()..sort(DrugProduct.compare);
    final selected = _lines.map((l) => l.drugProductId).toSet();

    return AlertDialog(
      title: Text('Request resupply — ${widget.wardName}'),
      content: SizedBox(
        width: 460,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              children: [
                for (final p in RequisitionPriority.values)
                  ChoiceChip(
                    label: Text(p.label),
                    selected: _priority == p,
                    onSelected: (_) => setState(() => _priority = p),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _noteCtrl,
              decoration: const InputDecoration(
                labelText: 'Note (optional)',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
            const SizedBox(height: 12),
            const Text('Products:', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final p in products)
                    CheckboxListTile(
                      dense: true,
                      value: selected.contains(p.id),
                      title: Text(p.label, style: const TextStyle(fontSize: 13)),
                      subtitle: selected.contains(p.id)
                          ? TextField(
                              controller: _qtyFor(p.id),
                              keyboardType: const TextInputType.numberWithOptions(decimal: true),
                              inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
                              decoration: InputDecoration(
                                hintText: 'Quantity in ${p.dispensingUnit}',
                                border: const OutlineInputBorder(),
                                isDense: true,
                                contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                              ),
                            )
                          : null,
                      onChanged: (v) => setState(() {
                        if (v == true) {
                          _lines.add(StockRequisitionLineDraft(
                            drugProductId: p.id,
                            quantity: 0,
                            unit: p.dispensingUnit,
                          ));
                        } else {
                          _lines.removeWhere((l) => l.drugProductId == p.id);
                        }
                      }),
                    ),
                ],
              ),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(_error!, style: const TextStyle(color: Color(0xFFDC2626), fontSize: 12)),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(onPressed: _submit, child: const Text('Send')),
      ],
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
      drafts.add(StockRequisitionLineDraft(
        drugProductId: l.drugProductId,
        quantity: qty,
        unit: l.unit,
      ));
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