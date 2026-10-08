import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/models/stock_requisition.dart';
import '../../patient/controllers/patient_controller.dart';
import '../controllers/pharmacy_controller.dart';
import '../../patient/widgets/witness_badge_check.dart';
import 'package:icrc_fieldhospital/ui/design_system/design_system.dart';

const _red = Color(0xFFDC2626);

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
        RequisitionFilter.open => r.status == RequisitionStatus.requested || r.status == RequisitionStatus.approved,
        RequisitionFilter.requested => r.status == RequisitionStatus.requested,
        RequisitionFilter.approved => r.status == RequisitionStatus.approved,
        RequisitionFilter.done => r.status == RequisitionStatus.delivered || r.status == RequisitionStatus.rejected,
        RequisitionFilter.all => true,
      };
}

/// The pharmacy's list of wards' asks for stock (20260915100000): each
/// requisition with its lines, the decision to approve or reject it, and
/// the delivery that moves the stock onto the ward's shelf.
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

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final border = isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0);

    return Obx(() {
      final failed = _ctrl.requisitionsError;
      if (failed != null) return AppErrorState(title: 'Requisitions could not be loaded', message: failed);
      final all = _ctrl.requisitions.toList();
      final shown = all.where((r) => _filter.passes(r)).toList();

      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final f in RequisitionFilter.values)
                ChoiceChip(
                  key: Key('requisition-filter-${f.name}'),
                  label: Text(
                    '${f.label} (${all.where(f.passes).length})',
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
          const SizedBox(height: 12),
          if (shown.isEmpty)
            Padding(
              key: const Key('requisition-empty'),
              padding: const EdgeInsets.symmetric(vertical: 48),
              child: Center(
                child: Text(
                  'No requisitions here.',
                  style: TextStyle(color: isDark ? const Color(0xFF64748B) : const Color(0xFF94A3B8)),
                ),
              ),
            )
          else
            Expanded(
              child: ListView.separated(
                key: const Key('requisition-list'),
                itemCount: shown.length,
                separatorBuilder: (_, _) => const SizedBox(height: 12),
                itemBuilder: (context, i) => _card(context, isDark, border, shown[i]),
              ),
            ),
        ],
      );
    });
  }

  String _productName(String productId) =>
      _patients.drugProducts.firstWhereOrNull((p) => p.id == productId)?.label ?? 'Unknown product';

  Widget _card(BuildContext context, bool isDark, Color border, StockRequisition r) {
    final theme = Theme.of(context);
    final statusColor = switch (r.status) {
      RequisitionStatus.requested => const Color(0xFFD97706),
      RequisitionStatus.approved => const Color(0xFF2563EB),
      RequisitionStatus.delivered => const Color(0xFF059669),
      RequisitionStatus.rejected => _red,
      RequisitionStatus.cancelled => const Color(0xFF64748B),
    };

    return Container(
      key: Key('requisition-${r.id}'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(LucideIcons.packageOpen, size: 16, color: statusColor),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _ctrl.locationName(r.location),
                  style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
              if (r.isUrgent)
                Container(
                  margin: const EdgeInsets.only(right: 8),
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: _red.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: const Text(
                    'URGENT',
                    style: TextStyle(color: _red, fontSize: 10, fontWeight: FontWeight.w700),
                  ),
                ),
              Text(
                r.status.label,
                style: TextStyle(color: statusColor, fontSize: 12, fontWeight: FontWeight.w700),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Asked by ${r.requestedBy} • ${_when(r.requestedAt)}'
            '${r.note == null ? '' : ' • ${r.note}'}'
            '${r.decisionNote == null ? '' : ' • Pharmacy: ${r.decisionNote}'}',
            style: TextStyle(fontSize: 12, color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B)),
          ),
          const SizedBox(height: 12),
          for (final l in r.lines)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(
                children: [
                  Expanded(child: Text('${_productName(l.drugProductId)} — ${l.label}', style: const TextStyle(fontSize: 13))),
                  if (l.status == 'rejected')
                    const Text('rejected', style: TextStyle(color: _red, fontSize: 12)),
                  if (l.status == 'delivered')
                    const Icon(LucideIcons.check, size: 14, color: Color(0xFF059669)),
                ],
              ),
            ),
          if (widget.canManage && r.status == RequisitionStatus.requested) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                FilledButton.icon(
                  key: Key('requisition-approve-${r.id}'),
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF059669),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  ),
                  icon: const Icon(LucideIcons.check, size: 14),
                  label: const Text('Approve'),
                  onPressed: () => _decide(r, true),
                ),
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  key: Key('requisition-reject-${r.id}'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: _red,
                    side: const BorderSide(color: _red),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  ),
                  icon: const Icon(LucideIcons.x, size: 14),
                  label: const Text('Reject'),
                  onPressed: () => _decide(r, false),
                ),
              ],
            ),
          ],
          if (widget.canManage && r.hasPendingLines) ...[
            const SizedBox(height: 8),
            FilledButton.icon(
              key: Key('requisition-deliver-${r.id}'),
              style: FilledButton.styleFrom(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              ),
              icon: const Icon(LucideIcons.truck, size: 14),
              label: const Text('Deliver'),
              onPressed: () => _deliver(r),
            ),
          ],
        ],
      ),
    );
  }

  String _when(DateTime at) {
    final d = DateTime.now().difference(at);
    if (d.inMinutes < 1) return 'just now';
    if (d.inHours < 1) return '${d.inMinutes} min ago';
    if (d.inDays < 1) return '${d.inHours} h ago';
    return '${d.inDays} d ago';
  }

  Future<void> _decide(StockRequisition r, bool approve) async {
    String? note;
    if (!approve) {
      note = await _noteDialog();
      if (note == null) return; // Cancelled.
    }
    final error = await _ctrl.decide(r, approve: approve, note: note);
    if (!mounted || error == null) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(content: Text(error), backgroundColor: _red),
    );
  }

  Future<String?> _noteDialog() {
    final c = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Reject requisition'),
        content: TextField(
          controller: c,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Reason (sent to the ward)',
            border: OutlineInputBorder(),
            isDense: true,
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(dialog, c.text), child: const Text('Reject')),
        ],
      ),
    );
  }

  Future<void> _deliver(StockRequisition r) async {
    final pending = r.lines.where((l) => l.isPending).toList();
    final controlled = pending.any((l) =>
        _patients.drugProducts.firstWhereOrNull((p) => p.id == l.drugProductId)?.isControlled ?? false);
    final result = await showDialog<(List<StockRequisitionDelivery>, String?)>(
      context: context,
      builder: (dialog) => _DeliverDialog(
        requisition: r,
        pending: pending,
        controlled: controlled,
        locationName: _ctrl.locationName(r.location),
      ),
    );
    if (result == null) return;
    final error = await _ctrl.deliver(r, result.$1, witnessAttestationId: result.$2);
    if (!mounted || error == null) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(content: Text(error), backgroundColor: _red),
    );
  }
}

/// What to deliver of a requisition's pending lines. Each line defaults to
/// its whole remainder, taken from the pharmacy's in-date batches first to
/// expire first.
class _DeliverDialog extends StatefulWidget {
  final StockRequisition requisition;
  final List<StockRequisitionLine> pending;

  /// Whether a line is a controlled drug: the delivery is then witnessed
  /// with a badge and PIN.
  final bool controlled;

  /// What to call the ward this is going to.
  final String locationName;

  const _DeliverDialog({
    required this.requisition,
    required this.pending,
    required this.controlled,
    required this.locationName,
  });

  @override
  State<_DeliverDialog> createState() => _DeliverDialogState();
}

class _DeliverDialogState extends State<_DeliverDialog> {
  late final List<TextEditingController> _quantities;
  /// The witness's badge-and-PIN check.
  String? _witness;
  String? _error;

  @override
  void initState() {
    super.initState();
    _quantities = [for (final l in widget.pending) TextEditingController(text: _fmt(l.remaining))];
  }

  @override
  void dispose() {
    for (final q in _quantities) {
      q.dispose();
    }
    super.dispose();
  }

  static String _fmt(double v) => v == v.roundToDouble() ? v.toInt().toString() : v.toString();

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Deliver to ${widget.locationName}'),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Taken from the pharmacy\'s in-date batches, first to expire first.',
                style: TextStyle(fontSize: 12)),
            const SizedBox(height: 12),
            for (var i = 0; i < widget.pending.length; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  children: [
                    Expanded(flex: 3, child: Text(_label(widget.pending[i]))),
                    const SizedBox(width: 8),
                    Expanded(
                      flex: 2,
                      child: TextField(
                        controller: _quantities[i],
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
                        decoration: const InputDecoration(
                          border: OutlineInputBorder(),
                          isDense: true,
                          contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            if (widget.controlled) ...[
              const SizedBox(height: 8),
              WitnessBadgeCheck(
                key: const Key('deliver-witness'),
                orderId: widget.requisition.id,
                purpose: 'pharmacy',
                required: true,
                onChanged: (a) => setState(() => _witness = a?.id),
              ),
            ],
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(_error!, style: const TextStyle(color: _red, fontSize: 12)),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          onPressed: _submit,
          child: const Text('Deliver'),
        ),
      ],
    );
  }

  String _label(StockRequisitionLine l) {
    final ctrl = Get.find<PatientController>();
    final name = ctrl.drugProducts.firstWhereOrNull((p) => p.id == l.drugProductId)?.label ?? 'Unknown product';
    return '$name (${l.label})';
  }

  void _submit() {
    final deliveries = <StockRequisitionDelivery>[];
    for (var i = 0; i < widget.pending.length; i++) {
      final raw = _quantities[i].text.trim();
      final qty = double.tryParse(raw);
      if (qty == null || qty <= 0) {
        setState(() => _error = 'Enter a quantity above zero for every line.');
        return;
      }
      if (qty > widget.pending[i].remaining) {
        setState(() => _error = 'A line asked for less than that.');
        return;
      }
      deliveries.add(StockRequisitionDelivery(lineId: widget.pending[i].id, quantity: qty));
    }
    if (widget.controlled && _witness == null) {
      setState(() => _error = 'A controlled drug needs a witness: ask them to scan their badge.');
      return;
    }
    Navigator.pop(context, (deliveries, _witness));
  }
}