import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../app/routes/app_links.dart';
import '../../../../data/models/app_permissions.dart';
import '../../../../data/models/clinical_action_models.dart';
import '../../../../data/models/pharmacy_queue.dart';
import '../../auth/controllers/auth_controller.dart';
import '../../patient/controllers/patient_controller.dart';
import '../controllers/pharmacy_controller.dart';

/// The pharmacy portal (docs/pharmacy-portal-design.md §4): every live
/// prescription in the hospital, most urgent first, with the pharmacist's
/// check (phase 2) and a way into the patient's medication chart.
class PharmacyPortalTab extends StatefulWidget {
  /// Whether this user may verify and query orders; defaults to their
  /// verify_medication_order permission.
  final bool? canVerify;

  const PharmacyPortalTab({super.key, this.canVerify});

  @override
  State<PharmacyPortalTab> createState() => _PharmacyPortalTabState();
}

class _PharmacyPortalTabState extends State<PharmacyPortalTab> {
  late final PharmacyController _ctrl;
  late final PatientController _patients;
  final _search = TextEditingController();
  final Set<String> _busy = {};
  PharmacyQueueFilter _filter = PharmacyQueueFilter.all;

  bool get _canVerify =>
      widget.canVerify ??
      (Get.isRegistered<AuthController>() &&
          Get.find<AuthController>().can(AppPermissions.verifyMedicationOrder));

  @override
  void initState() {
    super.initState();
    _ctrl = Get.isRegistered<PharmacyController>()
        ? Get.find<PharmacyController>()
        : Get.put(PharmacyController());
    _patients = Get.find<PatientController>();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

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
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(
      content: Text(error ??
          (status == VerificationStatus.verified
              ? '${order.medicationName} verified.'
              : 'Query sent to the prescriber.')),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final border = isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0);

    return Obx(() {
      final items = PharmacyQueue.build(
        orders: _ctrl.activeOrders,
        patientNames: {for (final p in _patients.patients) p.id: p.name},
        encounters: _patients.allEncounters,
        products: _patients.drugProducts,
      );
      final counts = PharmacyQueue.counts(items);
      final shown = PharmacyQueue.apply(items, filter: _filter, query: _search.text);

      return SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Pharmacy Portal', style: theme.textTheme.headlineMedium),
            const SizedBox(height: 8),
            const Text(
              'Every active prescription in the hospital, most urgent first. '
              'Check each one, or query the prescriber; nothing here stops a dose being given.',
              style: TextStyle(color: Colors.grey),
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final f in PharmacyQueueFilter.values)
                  ChoiceChip(
                    key: Key('pharmacy-filter-${f.name}'),
                    label: Text('${f.label} (${counts[f]})', style: const TextStyle(fontSize: 12)),
                    selected: _filter == f,
                    selectedColor: const Color(0xFFEDE9FE),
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
                prefixIcon: const Icon(LucideIcons.search, size: 18, color: Colors.grey),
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
              ),
            ),
            const Divider(height: 36),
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
          ],
        ),
      );
    });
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
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          color: color.withAlpha(28),
          borderRadius: BorderRadius.circular(4),
        ),
        child: Text(text, style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: color)),
      );

  Widget? _verificationBadge(MedicationOrder o) {
    switch (o.verificationStatus) {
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

  Widget _card(BuildContext context, PharmacyQueueItem item, bool isDark, Color border) {
    final o = item.order;
    final priority = item.priorityLabel;
    final verification = _verificationBadge(o);
    final checkLine = _checkLine(o);
    final busy = _busy.contains(o.id);
    final muted = TextStyle(fontSize: 12, color: isDark ? Colors.white54 : Colors.grey.shade600);
    final details = [
      item.patientName,
      if (item.location.isNotEmpty) item.location,
      'ordered ${DateFormat('d MMM, HH:mm').format(o.createdAt)}',
    ].join('  ·  ');
    return Container(
      key: ValueKey('pharmacy-order-${o.id}'),
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: item.priorityRank <= 1 ? const Color(0xFFF59E0B) : border,
          width: item.priorityRank <= 1 ? 1.5 : 1,
        ),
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
                    Text(o.medicationName, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                    if (priority != null)
                      _badge(priority, item.priorityRank <= 1 ? const Color(0xFFDC2626) : const Color(0xFFD97706)),
                    ?verification,
                    if (item.isOnHold) _badge('ON HOLD', const Color(0xFF64748B)),
                    if (item.isChange) _badge('CHANGED', const Color(0xFF2563EB)),
                    if (item.isControlled) _badge('CONTROLLED', const Color(0xFFDC2626)),
                    if (item.isHighAlert) _badge('HIGH ALERT', const Color(0xFFD97706)),
                    if (!item.isInFormulary) _badge('NOT IN FORMULARY', const Color(0xFF7C3AED)),
                  ],
                ),
                const SizedBox(height: 4),
                Text(item.regimen, style: const TextStyle(fontSize: 13)),
                const SizedBox(height: 4),
                Text(details, style: muted),
                if (o.indication != null && o.indication!.trim().isNotEmpty)
                  Text('Indication: ${o.indication}', style: muted),
                if (checkLine != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      checkLine,
                      key: ValueKey('pharmacy-check-${o.id}'),
                      style: muted.copyWith(
                        color: item.isQueried ? const Color(0xFFBE123C) : null,
                        fontStyle: FontStyle.italic,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              if (_canVerify && item.awaitsPharmacy) ...[
                FilledButton.icon(
                  key: ValueKey('pharmacy-verify-${o.id}'),
                  onPressed: busy ? null : () => _record(o, VerificationStatus.verified),
                  icon: const Icon(LucideIcons.check, size: 16),
                  label: const Text('Verify'),
                ),
                const SizedBox(height: 6),
                OutlinedButton.icon(
                  key: ValueKey('pharmacy-query-${o.id}'),
                  onPressed: busy ? null : () => _query(context, o),
                  icon: const Icon(LucideIcons.messageSquare, size: 16),
                  label: Text(item.isQueried ? 'Query again' : 'Query'),
                ),
                const SizedBox(height: 6),
              ],
              TextButton.icon(
                key: ValueKey('pharmacy-open-${o.id}'),
                icon: const Icon(LucideIcons.externalLink, size: 16),
                label: const Text('Open chart'),
                onPressed: () => context.go(AppLinks.encounter(o.encounterId, tab: EncounterTab.medications)),
              ),
            ],
          ),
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
