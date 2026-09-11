import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../app/routes/app_links.dart';
import '../../../../data/models/pharmacy_queue.dart';
import '../../patient/controllers/patient_controller.dart';
import '../controllers/pharmacy_controller.dart';

/// The pharmacy portal (docs/pharmacy-portal-design.md §4, phase 1): every
/// live prescription in the hospital, most urgent first, with a way into the
/// patient's medication chart. Read-only until verification (phase 2) and
/// dispensing (phase 3) arrive.
class PharmacyPortalTab extends StatefulWidget {
  const PharmacyPortalTab({super.key});

  @override
  State<PharmacyPortalTab> createState() => _PharmacyPortalTabState();
}

class _PharmacyPortalTabState extends State<PharmacyPortalTab> {
  late final PharmacyController _ctrl;
  late final PatientController _patients;
  final _search = TextEditingController();
  PharmacyQueueFilter _filter = PharmacyQueueFilter.all;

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
              'New and changed orders arrive here as they are written.',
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

  Widget _card(BuildContext context, PharmacyQueueItem item, bool isDark, Color border) {
    final o = item.order;
    final priority = item.priorityLabel;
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
                Text(
                  details,
                  style: TextStyle(fontSize: 12, color: isDark ? Colors.white54 : Colors.grey.shade600),
                ),
                if (o.indication != null && o.indication!.trim().isNotEmpty)
                  Text(
                    'Indication: ${o.indication}',
                    style: TextStyle(fontSize: 12, color: isDark ? Colors.white54 : Colors.grey.shade600),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          TextButton.icon(
            key: ValueKey('pharmacy-open-${o.id}'),
            icon: const Icon(LucideIcons.externalLink, size: 16),
            label: const Text('Open chart'),
            onPressed: () => context.go(AppLinks.encounter(o.encounterId, tab: EncounterTab.medications)),
          ),
        ],
      ),
    );
  }
}
