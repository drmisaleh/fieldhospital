import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/models/pharmacy_stock.dart';
import '../../../../data/models/stock_requisition.dart';
import '../../patient/controllers/patient_controller.dart';
import '../../patient/widgets/witness_badge_check.dart';
import '../controllers/pharmacy_controller.dart';
import 'package:icrc_fieldhospital/ui/design_system/design_system.dart';

/// Which requisitions the tab lists.
enum RequisitionFilter { open, requested, approved, done, all }

extension on RequisitionFilter {
  String get label => switch (this) {
        RequisitionFilter.open => 'Open',
        RequisitionFilter.requested => 'Requested',
        RequisitionFilter.approved => 'Approved',
        RequisitionFilter.done => 'Finished',
        RequisitionFilter.all => 'All',
      };

  bool passes(StockRequisition r) => switch (this) {
        RequisitionFilter.open => r.status.isOpen,
        RequisitionFilter.requested => r.status == RequisitionStatus.requested,
        RequisitionFilter.approved => r.status == RequisitionStatus.approved,
        RequisitionFilter.done => !r.status.isOpen,
        RequisitionFilter.all => true,
      };
}

/// The pharmacy's list of wards' asks for stock (20260915100000): each
/// requisition with its lines, the decision to approve or reject it, the
/// delivery that moves the stock onto the ward's shelf, line by line or
/// skipped with a reason, closing short what is not coming, and who did
/// each, and when (20261220200005).
class PharmacyRequisitionsView extends StatefulWidget {
  /// Whether this user may decide and deliver (manage_stock).
  final bool canManage;

  const PharmacyRequisitionsView({super.key, required this.canManage});

  @override
  State<PharmacyRequisitionsView> createState() => _PharmacyRequisitionsViewState();
}

class _PharmacyRequisitionsViewState extends State<PharmacyRequisitionsView> {
  PharmacyController get _ctrl => Get.find<PharmacyController>();
  PatientController get _patients => Get.find<PatientController>();

  RequisitionFilter _filter = RequisitionFilter.open;

  static final _at = DateFormat('d MMM HH:mm');

  /// Open asks the way they are worked through: urgent first, then oldest
  /// first. Finished ones newest first.
  static List<StockRequisition> _ordered(Iterable<StockRequisition> list) => list.toList()
    ..sort((a, b) {
      if (a.status.isOpen != b.status.isOpen) return a.status.isOpen ? -1 : 1;
      if (!a.status.isOpen) return b.requestedAt.compareTo(a.requestedAt);
      if (a.isUrgent != b.isUrgent) return a.isUrgent ? -1 : 1;
      return a.requestedAt.compareTo(b.requestedAt);
    });

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final failed = _ctrl.requisitionsError;
      if (failed != null) return AppErrorState(title: 'Requisitions could not be loaded', message: failed);
      if (!_ctrl.requisitionsLoaded.value) return const AppLoadingState();
      final all = _ctrl.requisitions.toList();
      final shown = _ordered(all.where(_filter.passes));

      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              for (final f in RequisitionFilter.values)
                ChoiceChip(
                  key: Key('requisition-filter-${f.name}'),
                  label: Text('${f.label} (${all.where(f.passes).length})'),
                  selected: _filter == f,
                  onSelected: (_) => setState(() => _filter = f),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          if (shown.isEmpty)
            const AppEmptyState(
              key: Key('requisition-empty'),
              icon: LucideIcons.packageOpen,
              title: 'No requisitions here',
              message: 'A ward asks for stock from its stock card; the ask appears here.',
            )
          else
            Expanded(
              child: ListView.separated(
                key: const Key('requisition-list'),
                itemCount: shown.length,
                separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.md),
                itemBuilder: (context, i) => _card(context, shown[i]),
              ),
            ),
        ],
      );
    });
  }

  String _productName(String productId) =>
      _patients.drugProducts.firstWhereOrNull((p) => p.id == productId)?.label ?? 'Unknown product';

  Color _statusColor(BuildContext context, RequisitionStatus s) {
    final colors = context.colors;
    return switch (s) {
      RequisitionStatus.requested => colors.warningStrong,
      RequisitionStatus.approved => colors.infoStrong,
      RequisitionStatus.delivered => colors.successStrong,
      RequisitionStatus.closed => colors.textMuted,
      RequisitionStatus.rejected => colors.dangerStrong,
      RequisitionStatus.cancelled => colors.textMuted,
    };
  }

  /// Who did what to [r], and when, one line each.
  List<String> _history(StockRequisition r) => [
        'Asked by ${r.requestedBy}, ${_at.format(r.requestedAt)}${r.note == null ? '' : ': ${r.note}'}',
        if (r.decidedAt != null)
          '${r.status == RequisitionStatus.rejected ? 'Rejected' : 'Approved'} by ${r.decidedBy ?? 'the pharmacy'}, '
              '${_at.format(r.decidedAt!)}${r.decisionNote == null ? '' : ': ${r.decisionNote}'}',
        if (r.deliveredAt != null) 'Delivered by ${r.deliveredBy ?? 'the pharmacy'}, ${_at.format(r.deliveredAt!)}',
        if (r.status == RequisitionStatus.closed && r.closedNote != null) 'Closed short: ${r.closedNote}',
        if (r.status == RequisitionStatus.cancelled)
          'Withdrawn by ${r.cancelledBy ?? 'the ward'}'
              '${r.cancelledAt == null ? '' : ', ${_at.format(r.cancelledAt!)}'}'
              '${r.closedNote == null ? '' : ': ${r.closedNote}'}',
        if (r.receivedAt != null && !r.awaitsReceipt)
          'Received by ${r.receivedBy ?? 'the ward'}, ${_at.format(r.receivedAt!)}'
              '${r.receiptNote == null ? '' : ': ${r.receiptNote}'}',
        if (r.awaitsReceipt) 'Waiting for the ward to confirm it arrived',
      ];

  Widget _card(BuildContext context, StockRequisition r) {
    final colors = context.colors;
    final hue = _statusColor(context, r.status);
    final approved = r.status == RequisitionStatus.approved;

    return AppCard(
      key: Key('requisition-${r.id}'),
      borderColor: r.isUrgent && r.status.isOpen ? colors.danger : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Icon(LucideIcons.packageOpen, size: AppDimensions.iconSm, color: hue),
              Text(_ctrl.locationName(r.location), style: context.text.cardTitle),
              if (r.isUrgent) AppBadge(label: 'Urgent', color: colors.dangerStrong, uppercase: true),
              AppBadge(label: r.status.label, color: hue, outlined: true),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          for (final line in _history(r)) Text(line, style: context.text.caption),
          const SizedBox(height: AppSpacing.md),
          for (final l in r.lines)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.xs),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(
                      '${_productName(l.drugProductId)}: ${l.label}',
                      style: context.text.body.copyWith(
                        color: l.isSkipped || l.status == 'rejected' ? colors.textMuted : null,
                      ),
                    ),
                  ),
                  if (l.status == 'rejected') Text('rejected', style: context.text.caption.copyWith(color: colors.dangerStrong)),
                  if (l.status == 'delivered') Icon(LucideIcons.check, size: AppDimensions.iconSm, color: colors.success),
                ],
              ),
            ),
          if (widget.canManage && (r.status == RequisitionStatus.requested || approved)) ...[
            const SizedBox(height: AppSpacing.sm),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [
                if (r.status == RequisitionStatus.requested) ...[
                  FilledButton.icon(
                    key: Key('requisition-approve-${r.id}'),
                    icon: const Icon(LucideIcons.check, size: AppDimensions.iconSm),
                    label: const Text('Approve'),
                    onPressed: () => _decide(r, true),
                  ),
                  OutlinedButton.icon(
                    key: Key('requisition-reject-${r.id}'),
                    style: AppButtonStyles.destructive(context),
                    icon: const Icon(LucideIcons.x, size: AppDimensions.iconSm),
                    label: const Text('Reject'),
                    onPressed: () => _decide(r, false),
                  ),
                ],
                // Delivered once approved: one pharmacist alone delivered
                // what nobody had approved (20261220200005).
                if (approved && r.hasPendingLines) ...[
                  FilledButton.icon(
                    key: Key('requisition-deliver-${r.id}'),
                    icon: const Icon(LucideIcons.truck, size: AppDimensions.iconSm),
                    label: const Text('Deliver'),
                    onPressed: () => _deliver(r),
                  ),
                  OutlinedButton.icon(
                    key: Key('requisition-close-${r.id}'),
                    icon: const Icon(LucideIcons.circleSlash, size: AppDimensions.iconSm),
                    label: const Text('Close short'),
                    onPressed: () => _close(r),
                  ),
                ],
              ],
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _report(Future<String?> action, String done) async {
    final error = await action;
    if (!mounted) return;
    error == null ? AppToast.info('Requisition', done) : AppToast.error('Requisition not changed', error);
  }

  Future<void> _decide(StockRequisition r, bool approve) async {
    String? note;
    if (!approve) {
      note = await _reasonDialog(
        title: 'Reject requisition',
        label: 'Reason (sent to the ward)',
        action: 'Reject',
        key: 'requisition-reject-reason',
      );
      if (note == null) return;
    }
    await _report(_ctrl.decide(r, approve: approve, note: note), approve ? 'Approved.' : 'Rejected.');
  }

  Future<void> _close(StockRequisition r) async {
    final note = await _reasonDialog(
      title: 'Close short',
      label: 'Why the rest is not coming *',
      action: 'Close short',
      key: 'requisition-close-reason',
    );
    if (note == null) return;
    await _report(_ctrl.closeShort(r, note), 'Closed short.');
  }

  /// A reason, or null when cancelled. A blank one is not a reason.
  Future<String?> _reasonDialog({
    required String title,
    required String label,
    required String action,
    required String key,
  }) =>
      showAppDialog<String>(
        context: context,
        builder: (_) => _ReasonDialog(title: title, label: label, action: action, fieldKey: Key(key)),
      );

  Future<void> _deliver(StockRequisition r) async {
    final pending = r.lines.where((l) => l.isPending).toList();
    final controlled = pending.any((l) =>
        _patients.drugProducts.firstWhereOrNull((p) => p.id == l.drugProductId)?.isControlled ?? false);
    final today = DateTime.now();
    final result = await showAppDialog<(List<StockRequisitionDelivery>, String?)>(
      context: context,
      builder: (dialog) => _DeliverDialog(
        requisition: r,
        pending: pending,
        controlled: controlled,
        locationName: _ctrl.locationName(r.location),
        productName: _productName,
        inStock: (productId) => ProductStock.dispensable(_ctrl.stockItems, productId, today)
            .fold<double>(0, (sum, i) => sum + i.quantityOnHand),
      ),
    );
    if (result == null) return;
    await _report(
      _ctrl.deliver(r, result.$1, witnessAttestationId: result.$2),
      'Delivered to ${_ctrl.locationName(r.location)}.',
    );
  }
}

/// Asks for a reason; refuses a blank one.
class _ReasonDialog extends StatefulWidget {
  final String title;
  final String label;
  final String action;
  final Key fieldKey;

  const _ReasonDialog({required this.title, required this.label, required this.action, required this.fieldKey});

  @override
  State<_ReasonDialog> createState() => _ReasonDialogState();
}

class _ReasonDialogState extends State<_ReasonDialog> {
  final _reason = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  void _submit() {
    final text = _reason.text.trim();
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
          FilledButton(key: const Key('reason-submit'), onPressed: _submit, child: Text(widget.action)),
        ],
        child: TextField(
          key: widget.fieldKey,
          controller: _reason,
          autofocus: true,
          maxLines: null,
          decoration: InputDecoration(labelText: widget.label, errorText: _error),
        ),
      );
}

/// Delivers a requisition's lines still waiting: each a quantity (its
/// remainder unless changed), taken from the pharmacy's in-date batches
/// first to expire first, or skipped with a reason.
class _DeliverDialog extends StatefulWidget {
  final StockRequisition requisition;
  final List<StockRequisitionLine> pending;

  /// Whether a line is a controlled drug: the delivery is then witnessed
  /// with a badge and PIN.
  final bool controlled;

  /// What to call the ward this is going to.
  final String locationName;

  final String Function(String productId) productName;

  /// How much of a product the pharmacy holds in date.
  final double Function(String productId) inStock;

  const _DeliverDialog({
    required this.requisition,
    required this.pending,
    required this.controlled,
    required this.locationName,
    required this.productName,
    required this.inStock,
  });

  @override
  State<_DeliverDialog> createState() => _DeliverDialogState();
}

class _DeliverDialogState extends State<_DeliverDialog> {
  late final List<TextEditingController> _quantities;
  late final List<TextEditingController> _reasons;
  late final List<bool> _skipped;

  /// The witness's badge-and-PIN check.
  String? _witness;
  String? _error;

  @override
  void initState() {
    super.initState();
    _quantities = [
      for (final l in widget.pending)
        TextEditingController(text: stockQty(_capped(l.remaining, widget.inStock(l.drugProductId)))),
    ];
    _reasons = [for (final _ in widget.pending) TextEditingController()];
    // A line the pharmacy holds none of starts skipped: it cannot come.
    _skipped = [for (final l in widget.pending) widget.inStock(l.drugProductId) <= 0];
  }

  static double _capped(double asked, double held) => held <= 0 ? asked : (asked < held ? asked : held);

  @override
  void dispose() {
    for (final c in [..._quantities, ..._reasons]) {
      c.dispose();
    }
    super.dispose();
  }

  Widget _line(BuildContext context, int i) {
    final l = widget.pending[i];
    final held = widget.inStock(l.drugProductId);
    final colors = context.colors;
    return Padding(
      key: ValueKey('deliver-line-${l.id}'),
      padding: const EdgeInsets.only(bottom: AppSpacing.md),
      child: AppInset(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(widget.productName(l.drugProductId), style: context.text.cardTitle),
            Text(
              'Asked ${l.label} · in date in the pharmacy: ${stockQty(held)} ${l.unit}'.trim(),
              key: ValueKey('deliver-held-${l.id}'),
              style: context.text.caption.copyWith(color: held < l.remaining ? colors.warningStrong : null),
            ),
            // Its own Material: the inset's fill would hide the tile's ink.
            Material(
              type: MaterialType.transparency,
              child: CheckboxListTile(
                key: ValueKey('deliver-skip-${l.id}'),
                dense: true,
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: const Text('Not delivering this line'),
                value: _skipped[i],
                onChanged: (v) => setState(() => _skipped[i] = v ?? false),
              ),
            ),
            if (_skipped[i])
              TextField(
                key: ValueKey('deliver-skip-reason-${l.id}'),
                controller: _reasons[i],
                decoration: const InputDecoration(labelText: 'Why *', hintText: 'None in stock, not stocked here'),
              )
            else
              TextField(
                key: ValueKey('deliver-quantity-${l.id}'),
                controller: _quantities[i],
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
                decoration: InputDecoration(labelText: 'Quantity (${l.unit})'.replaceAll(' ()', '')),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AppDialog(
      title: 'Deliver to ${widget.locationName}',
      subtitle: "Taken from the pharmacy's in-date batches, first to expire first.",
      icon: LucideIcons.truck,
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(key: const Key('deliver-submit'), onPressed: _submit, child: const Text('Deliver')),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < widget.pending.length; i++) _line(context, i),
          if (widget.controlled)
            WitnessBadgeCheck(
              key: const Key('deliver-witness'),
              orderId: widget.requisition.id,
              purpose: 'pharmacy',
              required: true,
              onChanged: (a) => setState(() => _witness = a?.id),
            ),
          if (_error != null) ...[
            const SizedBox(height: AppSpacing.md),
            Text(_error!, key: const Key('deliver-error'), style: context.text.error),
          ],
        ],
      ),
    );
  }

  void _submit() {
    final deliveries = <StockRequisitionDelivery>[];
    for (var i = 0; i < widget.pending.length; i++) {
      final l = widget.pending[i];
      if (_skipped[i]) {
        final why = _reasons[i].text.trim();
        if (why.isEmpty) {
          setState(() => _error = 'Say why ${widget.productName(l.drugProductId)} is not delivered.');
          return;
        }
        deliveries.add(StockRequisitionDelivery.skipped(lineId: l.id, reason: why));
        continue;
      }
      final qty = double.tryParse(_quantities[i].text.trim());
      if (qty == null || qty <= 0) {
        setState(() => _error = 'Enter a quantity above zero, or mark the line not delivered.');
        return;
      }
      if (qty > l.remaining) {
        setState(() => _error = '${widget.productName(l.drugProductId)}: the ward asked for ${stockQty(l.remaining)}.');
        return;
      }
      deliveries.add(StockRequisitionDelivery(lineId: l.id, quantity: qty));
    }
    if (widget.controlled && _witness == null) {
      setState(() => _error = 'A controlled drug needs a witness: ask them to scan their badge.');
      return;
    }
    Navigator.pop(context, (deliveries, _witness));
  }
}
