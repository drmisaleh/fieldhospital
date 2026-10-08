import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/models/drug_product.dart';
import '../../patient/widgets/witness_badge_check.dart';
import '../../../../data/models/pharmacy_stock.dart';
import '../../../../data/models/stock_requisition.dart';
import '../../patient/controllers/patient_controller.dart';
import '../controllers/pharmacy_controller.dart';
import 'package:icrc_fieldhospital/ui/design_system/design_system.dart';

String _day(DateTime d) => DateFormat('d MMM yyyy').format(d);
final _at = DateFormat('d MMM HH:mm');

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
/// with receipts, counts, write-offs and transfers, and each product's
/// movements (for a controlled drug, its register). A count is blind, and a
/// controlled drug's count that differs waits for a second person
/// (20261220200006).
class PharmacyStockView extends StatefulWidget {
  /// Whether this user may change stock (manage_stock).
  final bool canManage;

  /// The day to judge expiry by; today when null.
  final DateTime? today;

  const PharmacyStockView({super.key, required this.canManage, this.today});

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

  Future<void> _receive(DrugProduct? product) async {
    final products = DrugFormulary.offered(_patients.drugProducts);
    final request = await showAppDialog<ReceiveStockRequest>(
      context: context,
      builder: (_) => ReceiveStockDialog(
        products: products,
        initialProduct: product,
        locations: _ctrl.locations,
      ),
    );
    if (request == null || !mounted) return;
    await _report(
      _ctrl.receive(request),
      'Received ${stockQty(request.quantity)} ${request.unit}, batch ${request.batchNumber}.',
    );
  }

  Future<void> _adjust(ProductStock s, StockItem item, StockMovementKind kind) async {
    final request = await showAppDialog<AdjustStockRequest>(
      context: context,
      builder: (_) => AdjustStockDialog(
        item: item,
        product: s.product,
        initialKind: kind,
        locations: _ctrl.locations,
      ),
    );
    if (request == null || !mounted) return;
    final waits = request.kind == StockMovementKind.adjustment && s.product.isControlled;
    await _report(
      _ctrl.adjust(item, request),
      request.kind != StockMovementKind.adjustment
          ? 'Written off.'
          : waits
              ? 'Count recorded; it waits for a second person to approve.'
              : 'Count recorded.',
    );
  }

  Future<void> _transfer(ProductStock s, StockItem item) async {
    final request = await showAppDialog<TransferStockRequest>(
      context: context,
      builder: (_) => TransferStockDialog(
        item: item,
        product: s.product,
        locations: _ctrl.locations,
      ),
    );
    if (request == null || !mounted) return;
    await _report(
      _ctrl.transfer(item, request),
      'Moved ${stockQty(request.quantity)} ${item.unit} to ${_ctrl.locationName(request.toLocation)}.',
    );
  }

  Future<void> _reorder(DrugProduct product) async {
    final choice = await showAppDialog<ReorderLevelChoice>(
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
    showAppDialog<void>(
      context: context,
      builder: (_) => StockHistoryDialog(
        product: product,
        items: items,
        movements: _ctrl.movementsFor([for (final i in items) i.id]),
        locations: _ctrl.locations,
      ),
    );
  }

  Future<void> _decide(StockCountDiscrepancy d, bool approve) async {
    String? note;
    if (!approve) {
      note = await showAppDialog<String>(
        context: context,
        builder: (_) => const _NoteDialog(title: 'Not approved', label: 'Why, and what happens next *'),
      );
      if (note == null) return;
    }
    await _report(
      _ctrl.resolveDiscrepancy(d, approve: approve, note: note),
      approve ? 'Count approved; the balance is now the count.' : 'Count not approved; it is counted again.',
    );
  }

  Widget _mini(String label, Key key, VoidCallback onPressed) => TextButton(
        key: key,
        style: AppButtonStyles.dense(),
        onPressed: onPressed,
        child: Text(label),
      );

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final failed = _ctrl.stockError;
      if (failed != null) return AppErrorState(title: 'Stock could not be loaded', message: failed);
      if (!_ctrl.stockLoaded.value) return const AppLoadingState();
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
      final waiting = _ctrl.discrepancies.where((d) => d.isPending).toList();

      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (waiting.isNotEmpty) ...[
            _discrepancies(context, waiting, all),
            const SizedBox(height: AppSpacing.lg),
          ],
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            crossAxisAlignment: WrapCrossAlignment.center,
            alignment: WrapAlignment.spaceBetween,
            children: [
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.sm,
                children: [
                  for (final f in StockFilter.values)
                    ChoiceChip(
                      key: Key('stock-filter-${f.name}'),
                      label: Text('${f.label} (${all.where((s) => _passes(s, f)).length})'),
                      selected: _filter == f,
                      onSelected: (_) => setState(() => _filter = f),
                    ),
                ],
              ),
              if (widget.canManage)
                FilledButton.icon(
                  key: const Key('stock-receive'),
                  icon: const Icon(LucideIcons.plus, size: AppDimensions.iconSm),
                  label: const Text('Receive stock'),
                  onPressed: () => _receive(null),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          AppSearchField(
            key: const Key('stock-search'),
            controller: _search,
            hintText: 'Search by product, code or batch',
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: AppSpacing.lg),
          if (products.isEmpty)
            const AppEmptyState(icon: LucideIcons.pill, title: 'The drug formulary has not loaded')
          else if (shown.isEmpty)
            const AppEmptyState(icon: LucideIcons.searchX, title: 'Nothing matches', message: 'Try another filter or search.')
          else
            for (final s in shown) _row(context, s, today),
        ],
      );
    });
  }

  /// Controlled drugs' counts that differ from the record, waiting for
  /// someone other than whoever counted to approve them.
  Widget _discrepancies(BuildContext context, List<StockCountDiscrepancy> waiting, List<ProductStock> all) {
    final colors = context.colors;
    final items = {for (final i in _ctrl.stockItems) i.id: i};
    final products = {for (final s in all) s.product.id: s.product};
    final me = _ctrl.currentUserId;
    return AppCard(
      key: const Key('stock-discrepancies'),
      borderColor: colors.danger,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppSectionHeader(
            title: 'Counts waiting for approval',
            icon: LucideIcons.scale,
            color: colors.dangerStrong,
            subtitle: "A controlled drug's count that differs from the record becomes the balance only when "
                'someone other than whoever counted approves it.',
            trailing: AppBadge(label: '${waiting.length}', color: colors.dangerStrong),
          ),
          const SizedBox(height: AppSpacing.md),
          for (final d in waiting)
            Padding(
              key: ValueKey('stock-discrepancy-${d.id}'),
              padding: const EdgeInsets.only(bottom: AppSpacing.sm),
              child: AppInset(
                child: Wrap(
                  spacing: AppSpacing.md,
                  runSpacing: AppSpacing.sm,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '${products[items[d.stockItemId]?.drugProductId]?.label ?? 'A product'}, '
                          'batch ${items[d.stockItemId]?.batchNumber ?? '?'}',
                          style: context.text.cardTitle,
                        ),
                        Text(
                          'Counted ${stockQty(d.counted)}, the record says ${stockQty(d.onRecord)} '
                          '(${d.difference > 0 ? '+' : ''}${stockQty(d.difference)})',
                          style: context.text.clinicalValue.copyWith(color: colors.dangerStrong),
                        ),
                        Text(
                          '${d.reasonCode?.label ?? 'Reason'}: ${d.reason} · by ${d.countedBy}'
                          '${d.witnessName == null ? '' : ', witness ${d.witnessName}'} · ${_at.format(d.countedAt)}',
                          style: context.text.caption,
                        ),
                      ],
                    ),
                    if (widget.canManage && d.countedById != me)
                      Wrap(
                        spacing: AppSpacing.sm,
                        runSpacing: AppSpacing.sm,
                        children: [
                          FilledButton(
                            key: ValueKey('stock-discrepancy-approve-${d.id}'),
                            onPressed: () => _decide(d, true),
                            child: const Text('Approve'),
                          ),
                          OutlinedButton(
                            key: ValueKey('stock-discrepancy-reject-${d.id}'),
                            onPressed: () => _decide(d, false),
                            child: const Text('Not approved'),
                          ),
                        ],
                      )
                    else
                      Text('Waiting for someone else', style: context.text.caption),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _row(BuildContext context, ProductStock s, DateTime today) {
    final colors = context.colors;
    final p = s.product;
    final next = s.nextToExpire;
    final summary = [
      'In the pharmacy: ${s.usableLabel}',
      if (p.reorderLevel != null) 'reorder at ${stockQty(p.reorderLevel!)}',
      if (next != null) 'next to expire ${_day(next.expiryDate)}',
    ].join('  ·  ');
    return Padding(
      key: ValueKey('stock-product-${p.id}'),
      padding: const EdgeInsets.only(bottom: AppSpacing.smPlus),
      child: AppCard(
        borderColor: s.hasExpired ? colors.danger : (s.belowReorder ? colors.warning : null),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.xs,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(p.label, style: context.text.cardTitle),
                if (s.belowReorder) AppBadge(label: 'Low stock', color: colors.warningStrong, uppercase: true),
                if (s.hasExpired)
                  AppBadge(label: 'Expired ${stockQty(s.expiredQuantity)} ${s.unit}', color: colors.dangerStrong, uppercase: true),
                if (s.expiringSoon) AppBadge(label: 'Expiring', color: colors.warningStrong, uppercase: true),
                if (p.isControlled) AppBadge(label: 'Controlled', color: colors.dangerStrong, uppercase: true),
                if (!p.isActive) AppBadge(label: 'Archived', color: colors.textMuted, uppercase: true),
              ],
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(summary, key: ValueKey('stock-onhand-${p.id}'), style: context.text.bodySmall),
            for (final b in s.batches) _batchLine(context, s, b, today),
            if (widget.canManage && s.emptyBatches.isNotEmpty) _emptyBatches(context, s),
            const SizedBox(height: AppSpacing.xs),
            Wrap(
              spacing: AppSpacing.xs,
              runSpacing: AppSpacing.xs,
              alignment: WrapAlignment.end,
              children: [
                if (widget.canManage && p.isActive)
                  _mini('Receive', ValueKey('stock-receive-${p.id}'), () => _receive(p)),
                if (widget.canManage) _mini('Reorder level', ValueKey('stock-reorder-${p.id}'), () => _reorder(p)),
                _mini(p.isControlled ? 'Register' : 'History', ValueKey('stock-history-${p.id}'), () => _history(p)),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// Batches the record says are empty, so stock found of one is counted
  /// back rather than received as new.
  Widget _emptyBatches(BuildContext context, ProductStock s) => Padding(
        padding: const EdgeInsets.only(top: AppSpacing.xs),
        child: Wrap(
          spacing: AppSpacing.xs,
          runSpacing: AppSpacing.xs,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text('Empty on record:', style: context.text.caption),
            for (final b in s.emptyBatches)
              _mini(
                'Count ${b.batchNumber}${b.isPharmacy ? '' : ' (${_ctrl.locationName(b.location)})'}',
                ValueKey('stock-count-${b.id}'),
                () => _adjust(s, b, StockMovementKind.adjustment),
              ),
          ],
        ),
      );

  Widget _batchLine(BuildContext context, ProductStock s, StockItem b, DateTime today) {
    final colors = context.colors;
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
      padding: const EdgeInsets.only(top: AppSpacing.xs),
      // The actions go under the batch when the card is too narrow for both.
      child: Wrap(
        spacing: AppSpacing.xs,
        runSpacing: AppSpacing.xxs,
        crossAxisAlignment: WrapCrossAlignment.center,
        alignment: WrapAlignment.spaceBetween,
        children: [
          Text(
            text,
            style: context.text.bodySmall.copyWith(
              color: expired ? colors.dangerStrong : (soon ? colors.warningStrong : null),
            ),
          ),
          if (widget.canManage)
            Wrap(
              spacing: AppSpacing.xxs,
              children: [
                _mini('Count', ValueKey('stock-count-${b.id}'), () => _adjust(s, b, StockMovementKind.adjustment)),
                _mini('Write off', ValueKey('stock-writeoff-${b.id}'),
                    () => _adjust(s, b, expired ? StockMovementKind.expired : StockMovementKind.damaged)),
                if (!expired) _mini('Transfer', ValueKey('stock-transfer-${b.id}'), () => _transfer(s, b)),
              ],
            ),
        ],
      ),
    );
  }
}

// --- Shared pieces ----------------------------------------------------------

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
      decoration: InputDecoration(labelText: label, helperText: helper, helperMaxLines: 3),
    );

/// The dialog's error, under its fields.
class _ErrorText extends StatelessWidget {
  final String? error;

  const _ErrorText(this.error);

  @override
  Widget build(BuildContext context) => error == null
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.only(top: AppSpacing.md),
          child: Text(error!, key: const Key('stock-error'), style: context.text.error),
        );
}

String? _text(TextEditingController c) {
  final s = c.text.trim();
  return s.isEmpty ? null : s;
}

/// Fields one after another, a gap between each.
Widget _fields(List<Widget> children) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < children.length; i++) ...[
          if (i > 0) const SizedBox(height: AppSpacing.md),
          children[i],
        ],
      ],
    );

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
          helperText: locations.isEmpty ? 'No stock locations are set up.' : null,
        ),
        child: DropdownButtonHideUnderline(
          child: DropdownButton<String>(
            isExpanded: true,
            isDense: true,
            value: locations.any((l) => l.code == value) ? value : null,
            hint: const Text('Choose a location'),
            items: [for (final l in locations) DropdownMenuItem(value: l.code, child: Text(l.name))],
            onChanged: onChanged,
          ),
        ),
      );
}

// --- Dialogs ----------------------------------------------------------------

/// Receives a delivery of one batch. Returns what to receive, or null. It is
/// counted in the product's dispensing unit, or entered as packs of its
/// pack size: a batch in another unit added bottles to tablets.
class ReceiveStockDialog extends StatefulWidget {
  final List<DrugProduct> products;
  final DrugProduct? initialProduct;

  /// Every registered location. Only the ones still in use are offered.
  final List<StockLocation> locations;

  const ReceiveStockDialog({
    super.key,
    required this.products,
    this.initialProduct,
    this.locations = const [],
  });

  @override
  State<ReceiveStockDialog> createState() => _ReceiveStockDialogState();
}

class _ReceiveStockDialogState extends State<ReceiveStockDialog> {
  final _batch = TextEditingController();
  final _expiry = TextEditingController();
  final _quantity = TextEditingController();
  final _reference = TextEditingController();
  String? _productId;
  String? _location;
  bool _inPacks = false;

  /// The witness's badge-and-PIN check, for a controlled drug.
  String? _witnessId;
  String? _error;

  DrugProduct? get _product => widget.products.firstWhereOrNull((p) => p.id == _productId);
  int? get _packSize => (_product?.packSize ?? 0) > 1 ? _product!.packSize : null;

  @override
  void initState() {
    super.initState();
    _productId = widget.initialProduct?.id;
    // A delivery arrives at the pharmacy unless it is said to go elsewhere.
    final open = widget.locations.where((l) => l.isActive).toList();
    _location = open.any((l) => l.code == pharmacyLocation)
        ? pharmacyLocation
        : (open.isEmpty ? null : open.first.code);
  }

  @override
  void dispose() {
    for (final c in [_batch, _expiry, _quantity, _reference]) {
      c.dispose();
    }
    super.dispose();
  }

  void _submit() {
    final product = _product;
    final expiryText = _expiry.text.trim();
    final expiry = RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(expiryText) ? DateTime.tryParse(expiryText) : null;
    final entered = double.tryParse(_quantity.text.trim());
    final quantity = entered == null ? null : (_inPacks && _packSize != null ? entered * _packSize! : entered);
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
    } else if (_location == null) {
      error = 'Choose where the stock is going.';
    } else if (product.isControlled && _witnessId == null) {
      error = 'A controlled drug needs a witness: ask them to scan their badge.';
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
      unit: product.dispensingUnit,
      location: _location!,
      reason: _text(_reference),
      witnessAttestationId: _witnessId,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final product = _product;
    final pack = _packSize;
    return AppDialog(
      title: 'Receive stock',
      icon: LucideIcons.packagePlus,
      maxWidth: AppDimensions.dialogLarge,
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(key: const Key('stock-submit'), onPressed: _submit, child: const Text('Receive')),
      ],
      child: _fields([
        InputDecorator(
          decoration: const InputDecoration(labelText: 'Product *'),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<String>(
              key: const Key('stock-product'),
              isExpanded: true,
              isDense: true,
              value: _productId,
              hint: const Text('Choose a product'),
              items: [for (final p in widget.products) DropdownMenuItem(value: p.id, child: Text(p.label))],
              onChanged: (v) => setState(() {
                _productId = v;
                _inPacks = false;
                _witnessId = null;
              }),
            ),
          ),
        ),
        _field(_batch, 'Batch *', key: const Key('stock-batch')),
        _field(_expiry, 'Expiry *', key: const Key('stock-expiry'), helper: 'YYYY-MM-DD'),
        if (pack != null)
          AppTabBar<bool>(
            key: const Key('stock-in-packs'),
            selectedValue: _inPacks,
            items: [
              AppTabItem(value: false, label: 'In ${product!.dispensingUnit}'),
              AppTabItem(value: true, label: 'In packs of $pack'),
            ],
            onSelected: (v) => setState(() => _inPacks = v),
          ),
        _field(
          _quantity,
          _inPacks && pack != null ? 'Packs *' : 'Quantity *',
          key: const Key('stock-quantity'),
          number: true,
          helper: product == null
              ? null
              : _inPacks && pack != null
                  ? 'Counted in ${product.dispensingUnit}: each pack is $pack.'
                  : 'Counted in ${product.dispensingUnit}, the unit the pharmacy dispenses.',
        ),
        LocationField(
          key: const Key('stock-location'),
          locations: widget.locations.where((l) => l.isActive).toList(),
          value: _location,
          onChanged: (v) => setState(() => _location = v),
        ),
        _field(_reference, 'Supplier or delivery note', key: const Key('stock-reference')),
        if (product?.isControlled ?? false)
          WitnessBadgeCheck(
            // About this product: a new product needs a new check.
            key: ValueKey('stock-witness-${product!.id}'),
            orderId: product.id,
            purpose: 'pharmacy',
            required: true,
            onChanged: (a) => setState(() => _witnessId = a?.id),
          ),
        _ErrorText(_error),
      ]),
    );
  }
}

/// A count or a write-off of one batch. A count is blind: the record is
/// shown only once what is on the shelf has been entered, and a difference
/// is said for what it is (CountReason).
class AdjustStockDialog extends StatefulWidget {
  final StockItem item;
  final DrugProduct product;
  final StockMovementKind initialKind;

  /// Every registered location, to name where the batch is.
  final List<StockLocation> locations;

  const AdjustStockDialog({
    super.key,
    required this.item,
    required this.product,
    this.initialKind = StockMovementKind.adjustment,
    this.locations = const [],
  });

  @override
  State<AdjustStockDialog> createState() => _AdjustStockDialogState();
}

class _AdjustStockDialogState extends State<AdjustStockDialog> {
  final _quantity = TextEditingController();
  final _reason = TextEditingController();
  late StockMovementKind _kind;
  CountReason? _reasonCode;

  /// The count entered and checked against the record; null until then.
  double? _checked;

  /// The witness's badge-and-PIN check, for a controlled drug.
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

  /// The count against the record, once it is entered.
  void _check() {
    final quantity = double.tryParse(_quantity.text.trim());
    if (quantity == null || quantity < 0) {
      setState(() => _error = 'Enter the quantity counted as a number.');
      return;
    }
    setState(() {
      _checked = quantity;
      _error = null;
    });
  }

  void _submit() {
    final onHand = widget.item.quantityOnHand;
    final quantity = _isCount ? _checked : double.tryParse(_quantity.text.trim());
    String? error;
    if (quantity == null) {
      error = 'Enter the quantity as a number.';
    } else if (_isCount && quantity == onHand) {
      Navigator.of(context).pop();
      AppToast.info('Pharmacy Stock', 'The count matches the record.');
      return;
    } else if (_isCount && _reasonCode == null) {
      error = 'Say what the difference is.';
    } else if (!_isCount && quantity <= 0) {
      error = 'Enter a quantity above zero.';
    } else if (!_isCount && quantity > onHand) {
      error = 'Only ${widget.item.quantityLabel} is in this batch.';
    } else if (_reason.text.trim().isEmpty) {
      error = 'Give a reason.';
    } else if (widget.product.isControlled && _witnessId == null) {
      error = 'A controlled drug needs a witness: ask them to scan their badge.';
    }
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    Navigator.of(context).pop(AdjustStockRequest(
      kind: _kind,
      quantity: quantity!,
      reason: _reason.text.trim(),
      reasonCode: _isCount ? _reasonCode : null,
      witnessAttestationId: _witnessId,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final colors = context.colors;
    final checked = _checked;
    final difference = checked == null ? null : checked - item.quantityOnHand;
    final where = item.isPharmacy ? '' : ' · ${StockLocation.nameOf(widget.locations, item.location)}';
    final differs = difference != null && difference != 0;
    return AppDialog(
      title: '${widget.product.label}: batch ${item.batchNumber}',
      subtitle: _isCount
          ? 'Count what is on the shelf; the record is shown after.$where'
          : 'On record: ${item.quantityLabel} · exp ${_day(item.expiryDate)}$where',
      icon: _isCount ? LucideIcons.listChecks : LucideIcons.trash2,
      maxWidth: AppDimensions.dialogLarge,
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        if (_isCount && checked == null)
          FilledButton(key: const Key('stock-check'), onPressed: _check, child: const Text('Check against the record'))
        else
          FilledButton(
            key: const Key('stock-submit'),
            onPressed: _submit,
            child: Text(_isCount ? (differs ? 'Record count' : 'Done') : 'Write off'),
          ),
      ],
      child: _fields([
        AppTabBar<StockMovementKind>(
          selectedValue: _kind,
          items: const [
            AppTabItem(value: StockMovementKind.adjustment, label: 'Count'),
            AppTabItem(value: StockMovementKind.expired, label: 'Expired'),
            AppTabItem(value: StockMovementKind.damaged, label: 'Damaged'),
          ],
          onSelected: (s) => setState(() {
            _kind = s;
            _checked = null;
            _error = null;
          }),
        ),
        _field(
          _quantity,
          _isCount ? 'Quantity counted (${item.unit}) *' : 'Quantity removed (${item.unit}) *',
          key: const Key('stock-quantity'),
          number: true,
          readOnly: _isCount && checked != null,
        ),
        if (_isCount && checked != null)
          AppInset(
            key: const Key('stock-count-result'),
            child: Text(
              differs
                  ? 'The record says ${item.quantityLabel}; you counted ${stockQty(checked)} '
                      '(${difference > 0 ? '+' : ''}${stockQty(difference)}).'
                  : 'The count matches the record: ${item.quantityLabel}.',
              style: context.text.clinicalValue.copyWith(color: differs ? colors.dangerStrong : colors.successStrong),
            ),
          ),
        if (_isCount && differs) ...[
          Text('What is the difference? *', style: context.text.label),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              for (final r in CountReason.values)
                ChoiceChip(
                  key: ValueKey('stock-reason-code-${r.name}'),
                  label: Text(r.label),
                  selected: _reasonCode == r,
                  onSelected: (_) => setState(() => _reasonCode = r),
                ),
            ],
          ),
          if (widget.product.isControlled)
            Text(
              'A controlled drug: the count becomes the balance once someone else approves it.',
              style: context.text.helper.copyWith(color: colors.dangerStrong),
            ),
        ],
        if (!_isCount || differs)
          _field(
            _reason,
            'Reason *',
            key: const Key('stock-reason'),
            helper: _isCount ? 'What was found, e.g. an ampoule broken in the box' : 'e.g. broken ampoule, past expiry',
          ),
        if (widget.product.isControlled && (!_isCount || differs))
          WitnessBadgeCheck(
            key: const Key('stock-witness'),
            orderId: widget.item.id,
            purpose: 'pharmacy',
            required: true,
            onChanged: (a) => setState(() => _witnessId = a?.id),
          ),
        _ErrorText(_error),
      ]),
    );
  }
}

/// Moves part of a batch to another location. Returns the move, or null.
class TransferStockDialog extends StatefulWidget {
  final StockItem item;
  final DrugProduct product;

  /// Every registered location. Where the batch already is, and anywhere
  /// retired, is not offered as a destination.
  final List<StockLocation> locations;

  const TransferStockDialog({
    super.key,
    required this.item,
    required this.product,
    this.locations = const [],
  });

  @override
  State<TransferStockDialog> createState() => _TransferStockDialogState();
}

class _TransferStockDialogState extends State<TransferStockDialog> {
  final _quantity = TextEditingController();
  final _reason = TextEditingController();
  String? _to;

  /// The witness's badge-and-PIN check, for a controlled drug.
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
      error = 'A controlled drug needs a witness: ask them to scan their badge.';
    }
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    Navigator.of(context).pop(TransferStockRequest(
      toLocation: to!,
      quantity: quantity!,
      reason: _text(_reason),
      witnessAttestationId: _witnessId,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    return AppDialog(
      title: 'Transfer ${widget.product.label}',
      subtitle: 'Batch ${item.batchNumber} · ${item.quantityLabel} in '
          '${StockLocation.nameOf(widget.locations, item.location)}',
      icon: LucideIcons.arrowRightLeft,
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(key: const Key('stock-submit'), onPressed: _submit, child: const Text('Transfer')),
      ],
      child: _fields([
        LocationField(
          key: const Key('stock-location'),
          locations: _destinations,
          value: _to,
          label: 'To *',
          onChanged: (v) => setState(() => _to = v),
        ),
        _field(_quantity, 'Quantity (${item.unit}) *', key: const Key('stock-quantity'), number: true),
        _field(_reason, 'Reason', key: const Key('stock-reason')),
        if (widget.product.isControlled)
          WitnessBadgeCheck(
            key: const Key('stock-witness'),
            orderId: widget.item.id,
            purpose: 'pharmacy',
            required: true,
            onChanged: (a) => setState(() => _witnessId = a?.id),
          ),
        _ErrorText(_error),
      ]),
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
    _level = TextEditingController(text: current == null ? '' : stockQty(current));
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
    return AppDialog(
      title: 'Reorder level: ${widget.product.label}',
      icon: LucideIcons.bellRing,
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(key: const Key('stock-submit'), onPressed: _submit, child: const Text('Save')),
      ],
      child: _fields([
        _field(
          _level,
          'Reorder at (${widget.product.dispensingUnit})',
          key: const Key('stock-reorder-level'),
          number: true,
          helper: 'The pharmacy is told when in-date stock falls to this. Empty for none.',
        ),
        _ErrorText(_error),
      ]),
    );
  }
}

/// A note, or null when cancelled; a blank one is refused.
class _NoteDialog extends StatefulWidget {
  final String title;
  final String label;

  const _NoteDialog({required this.title, required this.label});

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
    if (text.isEmpty) {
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
          FilledButton(key: const Key('stock-note-submit'), onPressed: _submit, child: const Text('Save')),
        ],
        child: TextField(
          key: const Key('stock-note'),
          controller: _note,
          autofocus: true,
          maxLines: null,
          decoration: InputDecoration(labelText: widget.label, errorText: _error),
        ),
      );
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
    return AppDialog(
      title: title,
      icon: LucideIcons.history,
      maxWidth: AppDimensions.dialogLarge,
      actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Close'))],
      child: StreamBuilder<List<StockMovement>>(
        stream: movements,
        builder: (context, snapshot) {
          final list = snapshot.data;
          if (list == null) return const AppLoadingState();
          if (list.isEmpty) {
            return const AppEmptyState(icon: LucideIcons.packageOpen, title: 'Nothing has been received yet');
          }
          final lines = [for (final m in list) _line(m, byId[m.stockItemId])];
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: TextButton.icon(
                  key: const Key('stock-history-copy'),
                  icon: const Icon(LucideIcons.copy, size: AppDimensions.iconSm),
                  label: const Text('Copy text'),
                  onPressed: () => Clipboard.setData(ClipboardData(text: [title, ...lines].join('\n'))),
                ),
              ),
              for (var i = 0; i < list.length; i++)
                Padding(
                  key: ValueKey('stock-movement-${list[i].id}'),
                  padding: const EdgeInsets.symmetric(vertical: AppSpacing.xxs),
                  child: Text(lines[i], style: context.text.bodySmall),
                ),
            ],
          );
        },
      ),
    );
  }
}
