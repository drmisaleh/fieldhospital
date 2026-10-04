import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/models/drug_product.dart';
import '../../../../data/models/pharmacy_stock.dart';
import '../../../../data/models/stock_requisition.dart';
import '../../patient/controllers/patient_controller.dart';
import '../controllers/pharmacy_controller.dart';
import 'package:icrc_fieldhospital/ui/design_system/design_system.dart';

String _qty(double v) => v == v.roundToDouble() ? v.toInt().toString() : v.toString();
String _day(DateTime d) => DateFormat('d MMM yyyy').format(d);

const _amber = Color(0xFFD97706);
const _red = Color(0xFFDC2626);
const _grey = Color(0xFF64748B);

/// The Stock view's filter chips.
enum StockFilter {
  all('All'),
  low('Low stock'),
  expiring('Expiring or expired'),
  controlled('Controlled');

  final String label;

  const StockFilter(this.label);
}

/// The pharmacy portal's Stock view (docs/pharmacy-portal-design.md §4,
/// phase 4): each product's stock in the pharmacy and elsewhere, by batch,
/// with receipts, counts, write-offs, transfers, reorder levels, and each
/// product's movements (for a controlled drug, its register).
class PharmacyStockView extends StatefulWidget {
  /// Whether this user may change stock (manage_stock).
  final bool canManage;

  /// The staff who can witness a controlled drug.
  final Future<List<StaffRef>> Function() loadWitnesses;

  /// The day to judge expiry by; today when null.
  final DateTime? today;

  const PharmacyStockView({super.key, required this.canManage, required this.loadWitnesses, this.today});

  @override
  State<PharmacyStockView> createState() => _PharmacyStockViewState();
}

class _PharmacyStockViewState extends State<PharmacyStockView> {
  final _search = TextEditingController();
  StockFilter _filter = StockFilter.all;

  PharmacyController get _ctrl => Get.find<PharmacyController>();
  PatientController get _patients => Get.find<PatientController>();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  /// Shows the outcome. A failure is the message the database gave, which
  /// never says "error" or "fail", so the caller says which it is rather
  /// than the text being read for it.
  void _toast(String message, {required bool failed}) {
    if (failed) {
      AppToast.error('Pharmacy Error', message);
    } else {
      AppToast.info('Pharmacy Stock', message);
    }
  }

  Future<void> _report(Future<String?> action, String done) async {
    final error = await action;
    if (mounted) _toast(error ?? done, failed: error != null);
  }

  bool _passes(ProductStock s, StockFilter f) {
    switch (f) {
      case StockFilter.all:
        return true;
      case StockFilter.low:
        return s.belowReorder;
      case StockFilter.expiring:
        return s.expiringSoon || s.hasExpired;
      case StockFilter.controlled:
        return s.product.isControlled;
    }
  }

  Future<List<StaffRef>> _witnessesFor(DrugProduct product) async =>
      product.isControlled ? widget.loadWitnesses() : const <StaffRef>[];

  Future<void> _receive(DrugProduct? product) async {
    final products = DrugFormulary.offered(_patients.drugProducts);
    final witnesses = await widget.loadWitnesses();
    if (!mounted) return;
    final request = await showDialog<ReceiveStockRequest>(
      context: context,
      builder: (_) => ReceiveStockDialog(
        products: products,
        initialProduct: product,
        witnesses: witnesses,
        locations: _ctrl.locations,
      ),
    );
    if (request == null || !mounted) return;
    await _report(
      _ctrl.receive(request),
      'Received ${_qty(request.quantity)} ${request.unit}, batch ${request.batchNumber}.',
    );
  }

  Future<void> _adjust(ProductStock s, StockItem item, StockMovementKind kind) async {
    final witnesses = await _witnessesFor(s.product);
    if (!mounted) return;
    final request = await showDialog<AdjustStockRequest>(
      context: context,
      builder: (_) => AdjustStockDialog(
        item: item,
        product: s.product,
        initialKind: kind,
        witnesses: witnesses,
        locations: _ctrl.locations,
      ),
    );
    if (request == null || !mounted) return;
    await _report(
      _ctrl.adjust(item, request),
      request.kind == StockMovementKind.adjustment ? 'Count recorded.' : 'Written off.',
    );
  }

  Future<void> _transfer(ProductStock s, StockItem item) async {
    final witnesses = await _witnessesFor(s.product);
    if (!mounted) return;
    final request = await showDialog<TransferStockRequest>(
      context: context,
      builder: (_) => TransferStockDialog(
        item: item,
        product: s.product,
        witnesses: witnesses,
        locations: _ctrl.locations,
      ),
    );
    if (request == null || !mounted) return;
    await _report(
      _ctrl.transfer(item, request),
      'Moved ${_qty(request.quantity)} ${item.unit} to ${_ctrl.locationName(request.toLocation)}.',
    );
  }

  Future<void> _reorder(DrugProduct product) async {
    final choice = await showDialog<ReorderLevelChoice>(
      context: context,
      builder: (_) => ReorderLevelDialog(product: product),
    );
    if (choice == null || !mounted) return;
    await _report(
      _ctrl.setReorderLevel(product.id, choice.level),
      choice.level == null ? 'Reorder level cleared.' : 'Reorder level set.',
    );
  }

  void _history(DrugProduct product) {
    final items = _ctrl.stockItems.where((i) => i.drugProductId == product.id).toList();
    showDialog<void>(
      context: context,
      builder: (_) => StockHistoryDialog(
        product: product,
        items: items,
        movements: _ctrl.movementsFor([for (final i in items) i.id]),
        locations: _ctrl.locations,
      ),
    );
  }

  Widget _badge(String text, Color color) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
        decoration: BoxDecoration(
          color: color.withAlpha(28),
          borderRadius: BorderRadius.circular(5),
          border: Border.all(color: color.withAlpha(70), width: 0.8),
        ),
        child: Text(text, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold, letterSpacing: 0.3, color: color)),
      );

  Widget _mini(String label, Key key, VoidCallback onPressed) => TextButton(
        key: key,
        style: TextButton.styleFrom(
          visualDensity: VisualDensity.compact,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        ),
        onPressed: onPressed,
        child: Text(label, style: const TextStyle(fontSize: 12)),
      );

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final border = isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0);

    return Obx(() {
      final failed = _ctrl.stockError;
      if (failed != null) return AppErrorState(title: 'Stock could not be loaded', message: failed);
      final today = widget.today ?? DateTime.now();
      final products = _patients.drugProducts.toList();
      final all = ProductStock.build(products: products, items: _ctrl.stockItems, today: today);
      final q = _search.text.trim().toLowerCase();
      final shown = all
          .where((s) =>
              _passes(s, _filter) &&
              (q.isEmpty ||
                  s.product.label.toLowerCase().contains(q) ||
                  (s.product.code?.toLowerCase().contains(q) ?? false) ||
                  s.batches.any((b) => b.batchNumber.toLowerCase().contains(q))))
          .toList();

      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final f in StockFilter.values)
                      ChoiceChip(
                        key: Key('stock-filter-${f.name}'),
                        label: Text(
                          '${f.label} (${all.where((s) => _passes(s, f)).length})',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: _filter == f ? FontWeight.w700 : FontWeight.w500,
                            color: _filter == f
                                ? (isDark ? const Color(0xFF60A5FA) : const Color(0xFF1D4ED8))
                                : (isDark ? const Color(0xFFCBD5E1) : const Color(0xFF475569)),
                          ),
                        ),
                        selected: _filter == f,
                        color: AppChip.fill(context, selected: isDark ? const Color(0xFF1E3A5F) : const Color(0xFFEFF6FF), unselected: isDark ? const Color(0xFF1E293B) : const Color(0xFFF8FAFC)),
                        side: BorderSide(
                          color: _filter == f
                              ? (isDark ? AppTheme.actionBright : AppTheme.action)
                              : border,
                        ),
                        onSelected: (_) => setState(() => _filter = f),
                      ),
                  ],
                ),
              ),
              if (widget.canManage)
                FilledButton.icon(
                  key: const Key('stock-receive'),
                  style: FilledButton.styleFrom(
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  ),
                  icon: const Icon(LucideIcons.plus, size: 16),
                  label: const Text('Receive stock'),
                  onPressed: () => _receive(null),
                ),
            ],
          ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('stock-search'),
            controller: _search,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              hintText: 'Search by product, code or batch...',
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
          if (products.isEmpty)
            const Text('The drug formulary has not loaded.', style: TextStyle(color: Colors.grey))
          else if (shown.isEmpty)
            const Text('Nothing matches.', style: TextStyle(color: Colors.grey))
          else
            for (final s in shown) _row(s, today, isDark, border),
        ],
      );
    });
  }

  Widget _row(ProductStock s, DateTime today, bool isDark, Color border) {
    final p = s.product;
    final next = s.nextToExpire;
    final summary = [
      'In the pharmacy: ${s.usableLabel}',
      if (p.reorderLevel != null) 'reorder at ${_qty(p.reorderLevel!)}',
      if (next != null) 'next to expire ${_day(next.expiryDate)}',
    ].join('  ·  ');
    return Container(
      key: ValueKey('stock-product-${p.id}'),
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: s.belowReorder ? _amber : (s.hasExpired ? _red : border),
          width: s.belowReorder || s.hasExpired ? 1.5 : 1,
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
                    Text(p.label, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                    if (s.belowReorder) _badge('LOW STOCK', _amber),
                    if (s.hasExpired) _badge('EXPIRED ${_qty(s.expiredQuantity)} ${s.unit}'.toUpperCase(), _red),
                    if (s.expiringSoon) _badge('EXPIRING', _amber),
                    if (p.isControlled) _badge('CONTROLLED', _red),
                    if (!p.isActive) _badge('ARCHIVED', _grey),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  summary,
                  key: ValueKey('stock-onhand-${p.id}'),
                  style: TextStyle(fontSize: 12, color: isDark ? Colors.white60 : Colors.grey.shade700),
                ),
                for (final b in s.batches) _batchLine(s, b, today),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              if (widget.canManage && p.isActive)
                _mini('Receive', ValueKey('stock-receive-${p.id}'), () => _receive(p)),
              if (widget.canManage) _mini('Reorder level', ValueKey('stock-reorder-${p.id}'), () => _reorder(p)),
              _mini(p.isControlled ? 'Register' : 'History', ValueKey('stock-history-${p.id}'), () => _history(p)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _batchLine(ProductStock s, StockItem b, DateTime today) {
    final expired = b.isExpiredOn(today);
    final soon = b.expiresWithin(today, ProductStock.expiryWarning);
    final text = [
      'Batch ${b.batchNumber}',
      'exp ${_day(b.expiryDate)}${expired ? ' (expired)' : ''}',
      b.quantityLabel,
      if (!b.isPharmacy) _ctrl.locationName(b.location),
    ].join('  ·  ');
    return Padding(
      key: ValueKey('stock-batch-${b.id}'),
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              text,
              style: TextStyle(fontSize: 12, color: expired ? _red : (soon ? _amber : null)),
            ),
          ),
          if (widget.canManage) ...[
            _mini('Count', ValueKey('stock-count-${b.id}'), () => _adjust(s, b, StockMovementKind.adjustment)),
            _mini('Write off', ValueKey('stock-writeoff-${b.id}'),
                () => _adjust(s, b, expired ? StockMovementKind.expired : StockMovementKind.damaged)),
            _mini('Transfer', ValueKey('stock-transfer-${b.id}'), () => _transfer(s, b)),
          ],
        ],
      ),
    );
  }
}

// --- Shared pieces ----------------------------------------------------------

/// Who witnessed a controlled drug's movement: another member of staff.
class WitnessField extends StatelessWidget {
  final List<StaffRef> witnesses;
  final String? value;
  final ValueChanged<String?> onChanged;

  const WitnessField({super.key, required this.witnesses, required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return InputDecorator(
      decoration: InputDecoration(
        labelText: 'Witness *',
        helperText: witnesses.isEmpty
            ? 'No other member of staff could be found to witness.'
            : 'Controlled drug: another member of staff watches, and is recorded.',
        helperMaxLines: 2,
        border: const OutlineInputBorder(),
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          isExpanded: true,
          isDense: true,
          value: value,
          hint: const Text('Choose who witnessed it'),
          items: [for (final w in witnesses) DropdownMenuItem(value: w.id, child: Text(w.label))],
          onChanged: onChanged,
        ),
      ),
    );
  }
}

Widget _field(
  TextEditingController c,
  String label, {
  Key? key,
  String? helper,
  bool number = false,
}) =>
    TextField(
      key: key,
      controller: c,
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

Widget _errorText(String? error) => error == null
    ? const SizedBox.shrink()
    : Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Text(error, style: const TextStyle(color: _red, fontSize: 12)),
      );

String? _text(TextEditingController c) {
  final s = c.text.trim();
  return s.isEmpty ? null : s;
}

/// Picks one of the registered stock locations. Stock may only be received
/// into, or moved to, a place the registry knows (20260916100000): a ward's
/// shelf is `ward:<ward id>`, which nobody could be expected to type, and
/// anything else is stock nothing can find again.
class LocationField extends StatelessWidget {
  final List<StockLocation> locations;
  final String? value;
  final String label;
  final ValueChanged<String?> onChanged;

  const LocationField({
    super.key,
    required this.locations,
    required this.value,
    required this.onChanged,
    this.label = 'Location *',
  });

  @override
  Widget build(BuildContext context) => InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          border: const OutlineInputBorder(),
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          helperText: locations.isEmpty ? 'No stock locations are set up.' : null,
        ),
        child: DropdownButtonHideUnderline(
          child: DropdownButton<String>(
            isExpanded: true,
            value: locations.any((l) => l.code == value) ? value : null,
            hint: const Text('Choose a location'),
            items: [for (final l in locations) DropdownMenuItem(value: l.code, child: Text(l.name))],
            onChanged: onChanged,
          ),
        ),
      );
}

// --- Dialogs ----------------------------------------------------------------

/// Receives a delivery of one batch. Returns what to receive, or null.
class ReceiveStockDialog extends StatefulWidget {
  final List<DrugProduct> products;
  final DrugProduct? initialProduct;
  final List<StaffRef> witnesses;

  /// Every registered location. Only the ones still in use are offered.
  final List<StockLocation> locations;

  const ReceiveStockDialog({
    super.key,
    required this.products,
    this.initialProduct,
    this.witnesses = const [],
    this.locations = const [],
  });

  @override
  State<ReceiveStockDialog> createState() => _ReceiveStockDialogState();
}

class _ReceiveStockDialogState extends State<ReceiveStockDialog> {
  final _batch = TextEditingController();
  final _expiry = TextEditingController();
  final _quantity = TextEditingController();
  late final TextEditingController _unit;
  final _reference = TextEditingController();
  String? _productId;
  String? _location;
  String? _witnessId;
  String? _error;

  DrugProduct? get _product => widget.products.firstWhereOrNull((p) => p.id == _productId);

  @override
  void initState() {
    super.initState();
    _productId = widget.initialProduct?.id;
    _unit = TextEditingController(text: widget.initialProduct?.dispensingUnit ?? '');
    // A delivery arrives at the pharmacy unless it is said to go elsewhere.
    final open = widget.locations.where((l) => l.isActive).toList();
    _location = open.any((l) => l.code == pharmacyLocation)
        ? pharmacyLocation
        : (open.isEmpty ? null : open.first.code);
  }

  @override
  void dispose() {
    for (final c in [_batch, _expiry, _quantity, _unit, _reference]) {
      c.dispose();
    }
    super.dispose();
  }

  void _submit() {
    final product = _product;
    final expiryText = _expiry.text.trim();
    final expiry = RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(expiryText) ? DateTime.tryParse(expiryText) : null;
    final quantity = double.tryParse(_quantity.text.trim());
    final now = DateTime.now();
    String? error;
    if (product == null) {
      error = 'Choose the product.';
    } else if (_batch.text.trim().isEmpty) {
      error = 'Enter the batch number.';
    } else if (expiry == null) {
      error = 'Enter the expiry as YYYY-MM-DD.';
    } else if (expiry.isBefore(DateTime(now.year, now.month, now.day))) {
      error = 'That batch has already expired.';
    } else if (quantity == null || quantity <= 0) {
      error = 'Enter a quantity above zero.';
    } else if (_unit.text.trim().isEmpty) {
      error = 'Enter the unit, e.g. tablet or vial.';
    } else if (_location == null) {
      error = 'Choose where the stock is going.';
    } else if (product.isControlled && _witnessId == null) {
      error = 'A controlled drug needs a witness.';
    }
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    Navigator.of(context).pop(ReceiveStockRequest(
      drugProductId: product!.id,
      batchNumber: _batch.text.trim(),
      expiryDate: expiry!,
      quantity: quantity!,
      unit: _unit.text.trim(),
      location: _location!,
      reason: _text(_reference),
      witnessId: _witnessId,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final product = _product;
    Widget pair(Widget a, Widget b) => Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [Expanded(child: a), const SizedBox(width: 12), Expanded(child: b)],
        );
    return AlertDialog(
      title: const Text('Receive stock'),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              InputDecorator(
                decoration: const InputDecoration(
                  labelText: 'Product *',
                  border: OutlineInputBorder(),
                  isDense: true,
                  contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                ),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    key: const Key('stock-product'),
                    isExpanded: true,
                    value: _productId,
                    hint: const Text('Choose a product'),
                    items: [for (final p in widget.products) DropdownMenuItem(value: p.id, child: Text(p.label))],
                    onChanged: (v) => setState(() {
                      _productId = v;
                      _unit.text = _product?.dispensingUnit ?? _unit.text;
                      _witnessId = null;
                    }),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              pair(
                _field(_batch, 'Batch *', key: const Key('stock-batch')),
                _field(_expiry, 'Expiry *', key: const Key('stock-expiry'), helper: 'YYYY-MM-DD'),
              ),
              const SizedBox(height: 12),
              pair(
                _field(_quantity, 'Quantity *', key: const Key('stock-quantity'), number: true),
                _field(_unit, 'Unit *', key: const Key('stock-unit')),
              ),
              const SizedBox(height: 12),
              LocationField(
                key: const Key('stock-location'),
                locations: widget.locations.where((l) => l.isActive).toList(),
                value: _location,
                onChanged: (v) => setState(() => _location = v),
              ),
              const SizedBox(height: 12),
              _field(_reference, 'Supplier or delivery note', key: const Key('stock-reference')),
              if (product?.isControlled ?? false) ...[
                const SizedBox(height: 12),
                WitnessField(
                  key: const Key('stock-witness'),
                  witnesses: widget.witnesses,
                  value: _witnessId,
                  onChanged: (v) => setState(() => _witnessId = v),
                ),
              ],
              _errorText(_error),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(key: const Key('stock-submit'), onPressed: _submit, child: const Text('Receive')),
      ],
    );
  }
}

/// Counts a batch, or writes some of it off. Returns what to record, or null.
class AdjustStockDialog extends StatefulWidget {
  final StockItem item;
  final DrugProduct product;
  final StockMovementKind initialKind;
  final List<StaffRef> witnesses;

  /// Every registered location, to name where the batch is.
  final List<StockLocation> locations;

  const AdjustStockDialog({
    super.key,
    required this.item,
    required this.product,
    this.initialKind = StockMovementKind.adjustment,
    this.witnesses = const [],
    this.locations = const [],
  });

  @override
  State<AdjustStockDialog> createState() => _AdjustStockDialogState();
}

class _AdjustStockDialogState extends State<AdjustStockDialog> {
  final _quantity = TextEditingController();
  final _reason = TextEditingController();
  late StockMovementKind _kind;
  String? _witnessId;
  String? _error;

  bool get _isCount => _kind == StockMovementKind.adjustment;

  @override
  void initState() {
    super.initState();
    _kind = widget.initialKind;
  }

  @override
  void dispose() {
    _quantity.dispose();
    _reason.dispose();
    super.dispose();
  }

  void _submit() {
    final quantity = double.tryParse(_quantity.text.trim());
    final onHand = widget.item.quantityOnHand;
    String? error;
    if (quantity == null) {
      error = 'Enter the quantity as a number.';
    } else if (_isCount && quantity < 0) {
      error = 'A count cannot be negative.';
    } else if (_isCount && quantity == onHand) {
      error = 'The count matches the stock; there is nothing to adjust.';
    } else if (!_isCount && quantity <= 0) {
      error = 'Enter a quantity above zero.';
    } else if (!_isCount && quantity > onHand) {
      error = 'Only ${widget.item.quantityLabel} is in this batch.';
    } else if (_reason.text.trim().isEmpty) {
      error = 'Give a reason.';
    } else if (widget.product.isControlled && _witnessId == null) {
      error = 'A controlled drug needs a witness.';
    }
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    Navigator.of(context).pop(AdjustStockRequest(
      kind: _kind,
      quantity: quantity!,
      reason: _reason.text.trim(),
      witnessId: _witnessId,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    return AlertDialog(
      title: Text('${widget.product.label}: batch ${item.batchNumber}'),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AppTabBar<StockMovementKind>(
                selectedValue: _kind,
                items: const [
                  AppTabItem(value: StockMovementKind.adjustment, label: 'Count'),
                  AppTabItem(value: StockMovementKind.expired, label: 'Expired'),
                  AppTabItem(value: StockMovementKind.damaged, label: 'Damaged'),
                ],
                onSelected: (s) => setState(() => _kind = s),
              ),
              const SizedBox(height: 12),
              Text(
                'On record: ${item.quantityLabel} · exp ${_day(item.expiryDate)}'
                '${item.isPharmacy ? '' : ' · ${StockLocation.nameOf(widget.locations, item.location)}'}',
                style: const TextStyle(fontSize: 13, color: Colors.grey),
              ),
              const SizedBox(height: 12),
              _field(
                _quantity,
                _isCount ? 'Quantity counted *' : 'Quantity removed *',
                key: const Key('stock-quantity'),
                number: true,
              ),
              const SizedBox(height: 12),
              _field(
                _reason,
                'Reason *',
                key: const Key('stock-reason'),
                helper: _isCount ? 'e.g. monthly count' : 'e.g. broken ampoule, past expiry',
              ),
              if (widget.product.isControlled) ...[
                const SizedBox(height: 12),
                WitnessField(
                  key: const Key('stock-witness'),
                  witnesses: widget.witnesses,
                  value: _witnessId,
                  onChanged: (v) => setState(() => _witnessId = v),
                ),
              ],
              _errorText(_error),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(
          key: const Key('stock-submit'),
          onPressed: _submit,
          child: Text(_isCount ? 'Record count' : 'Write off'),
        ),
      ],
    );
  }
}

/// Moves part of a batch to another location. Returns the move, or null.
class TransferStockDialog extends StatefulWidget {
  final StockItem item;
  final DrugProduct product;
  final List<StaffRef> witnesses;

  /// Every registered location. Where the batch already is, and anywhere
  /// retired, is not offered as a destination.
  final List<StockLocation> locations;

  const TransferStockDialog({
    super.key,
    required this.item,
    required this.product,
    this.witnesses = const [],
    this.locations = const [],
  });

  @override
  State<TransferStockDialog> createState() => _TransferStockDialogState();
}

class _TransferStockDialogState extends State<TransferStockDialog> {
  final _quantity = TextEditingController();
  final _reason = TextEditingController();
  String? _to;
  String? _witnessId;
  String? _error;

  /// Everywhere but where the batch already is.
  List<StockLocation> get _destinations {
    final here = widget.item.location.trim().toLowerCase();
    return widget.locations.where((l) => l.isActive && l.code.trim().toLowerCase() != here).toList();
  }

  @override
  void dispose() {
    _quantity.dispose();
    _reason.dispose();
    super.dispose();
  }

  void _submit() {
    final to = _to;
    final quantity = double.tryParse(_quantity.text.trim());
    String? error;
    if (to == null) {
      error = 'Choose where the stock is going.';
    } else if (quantity == null || quantity <= 0) {
      error = 'Enter a quantity above zero.';
    } else if (quantity > widget.item.quantityOnHand) {
      error = 'Only ${widget.item.quantityLabel} is in this batch.';
    } else if (widget.product.isControlled && _witnessId == null) {
      error = 'A controlled drug needs a witness.';
    }
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    Navigator.of(context).pop(TransferStockRequest(
      toLocation: to!,
      quantity: quantity!,
      reason: _text(_reason),
      witnessId: _witnessId,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    return AlertDialog(
      title: Text('Transfer ${widget.product.label}'),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Batch ${item.batchNumber} · ${item.quantityLabel} in '
                '${StockLocation.nameOf(widget.locations, item.location)}',
                style: const TextStyle(fontSize: 13, color: Colors.grey),
              ),
              const SizedBox(height: 12),
              LocationField(
                key: const Key('stock-location'),
                locations: _destinations,
                value: _to,
                label: 'To *',
                onChanged: (v) => setState(() => _to = v),
              ),
              const SizedBox(height: 12),
              _field(_quantity, 'Quantity *', key: const Key('stock-quantity'), number: true),
              const SizedBox(height: 12),
              _field(_reason, 'Reason', key: const Key('stock-reason')),
              if (widget.product.isControlled) ...[
                const SizedBox(height: 12),
                WitnessField(
                  key: const Key('stock-witness'),
                  witnesses: widget.witnesses,
                  value: _witnessId,
                  onChanged: (v) => setState(() => _witnessId = v),
                ),
              ],
              _errorText(_error),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(key: const Key('stock-submit'), onPressed: _submit, child: const Text('Transfer')),
      ],
    );
  }
}

/// A reorder level chosen in [ReorderLevelDialog]; null [level] clears it.
class ReorderLevelChoice {
  final double? level;

  const ReorderLevelChoice(this.level);
}

/// Sets or clears a product's reorder level.
class ReorderLevelDialog extends StatefulWidget {
  final DrugProduct product;

  const ReorderLevelDialog({super.key, required this.product});

  @override
  State<ReorderLevelDialog> createState() => _ReorderLevelDialogState();
}

class _ReorderLevelDialogState extends State<ReorderLevelDialog> {
  late final TextEditingController _level;
  String? _error;

  @override
  void initState() {
    super.initState();
    final current = widget.product.reorderLevel;
    _level = TextEditingController(text: current == null ? '' : _qty(current));
  }

  @override
  void dispose() {
    _level.dispose();
    super.dispose();
  }

  void _submit() {
    final text = _level.text.trim();
    if (text.isEmpty) {
      Navigator.of(context).pop(const ReorderLevelChoice(null));
      return;
    }
    final level = double.tryParse(text);
    if (level == null || level <= 0) {
      setState(() => _error = 'A reorder level must be above zero, or empty for none.');
      return;
    }
    Navigator.of(context).pop(ReorderLevelChoice(level));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Reorder level: ${widget.product.label}'),
      content: SizedBox(
        width: 400,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _field(
              _level,
              'Reorder at (${widget.product.dispensingUnit})',
              key: const Key('stock-reorder-level'),
              number: true,
              helper: 'The pharmacy is told when in-date stock falls to this. Empty for none.',
            ),
            _errorText(_error),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(key: const Key('stock-submit'), onPressed: _submit, child: const Text('Save')),
      ],
    );
  }
}

/// Every movement of a product's batches, oldest first, with the balance
/// each left: for a controlled drug, its register.
class StockHistoryDialog extends StatelessWidget {
  final DrugProduct product;
  final List<StockItem> items;
  final Stream<List<StockMovement>> movements;

  /// Every registered location, to name where each batch was.
  final List<StockLocation> locations;

  const StockHistoryDialog({
    super.key,
    required this.product,
    required this.items,
    required this.movements,
    this.locations = const [],
  });

  String _line(StockMovement m, StockItem? batch) => [
        DateFormat('d MMM yyyy HH:mm').format(m.performedAt),
        'batch ${batch?.batchNumber ?? '?'}'
            '${batch != null && !batch.isPharmacy ? ' (${StockLocation.nameOf(locations, batch.location)})' : ''}',
        m.kind.label,
        m.signedQuantity,
        'balance ${m.balanceLabel}',
        'by ${m.performedBy}',
        if (m.witnessName != null) 'witness ${m.witnessName}',
        if (m.reason != null) m.reason!,
      ].join('  ·  ');

  @override
  Widget build(BuildContext context) {
    final title = '${product.isControlled ? 'Controlled drug register' : 'Stock history'}: ${product.label}';
    final byId = {for (final i in items) i.id: i};
    return AlertDialog(
      title: Text(title),
      content: SizedBox(
        width: 780,
        height: 480,
        child: StreamBuilder<List<StockMovement>>(
          stream: movements,
          builder: (context, snapshot) {
            final list = snapshot.data;
            if (list == null) return const Center(child: CircularProgressIndicator());
            if (list.isEmpty) {
              return const Center(child: Text('Nothing has been received yet.', style: TextStyle(color: Colors.grey)));
            }
            final lines = [for (final m in list) _line(m, byId[m.stockItemId])];
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(
                    key: const Key('stock-history-copy'),
                    icon: const Icon(LucideIcons.copy, size: 16),
                    label: const Text('Copy text'),
                    onPressed: () => Clipboard.setData(ClipboardData(text: [title, ...lines].join('\n'))),
                  ),
                ),
                Expanded(
                  child: ListView(
                    children: [
                      for (var i = 0; i < list.length; i++)
                        Padding(
                          key: ValueKey('stock-movement-${list[i].id}'),
                          padding: const EdgeInsets.symmetric(vertical: 3),
                          child: Text(lines[i], style: const TextStyle(fontSize: 12)),
                        ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Close'))],
    );
  }
}
