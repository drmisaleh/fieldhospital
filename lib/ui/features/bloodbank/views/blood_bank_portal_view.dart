import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/models/blood_stock.dart';
import '../../../../data/models/blood_unit.dart';
import '../controllers/blood_bank_controller.dart';

/// The blood bank's shelf (docs/blood-bank-design.md phase 1): what is in the
/// fridge, by component and group, and every unit behind those numbers.
class BloodBankPortalTab extends StatefulWidget {
  const BloodBankPortalTab({super.key});

  @override
  State<BloodBankPortalTab> createState() => _BloodBankPortalTabState();
}

class _BloodBankPortalTabState extends State<BloodBankPortalTab> {
  late final BloodBankController ctrl = Get.isRegistered<BloodBankController>()
      ? Get.find<BloodBankController>()
      : Get.put(BloodBankController());

  BloodStockFilter filter = BloodStockFilter.available;
  final TextEditingController _searchCtrl = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Obx(() {
      final now = DateTime.now();
      final units = ctrl.units;
      final shelves = BloodStock.shelves(units, now: now);
      final counts = BloodStock.counts(units, now: now);
      final listed =
          BloodStock.apply(units, filter: filter, query: _query, now: now);

      return SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Blood Bank', style: theme.textTheme.headlineMedium),
            const SizedBox(height: 8),
            const Text(
              'What is in the fridge, by component and group. A unit is not '
              'available until every screening assay is non-reactive.',
              style: TextStyle(color: Colors.grey),
            ),
            const SizedBox(height: 20),

            if (shelves.isEmpty)
              _emptyState(
                isDark,
                'The registry is empty',
                'Units appear here as they are booked in.',
              )
            else
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  for (final row in shelves) _shelfCard(theme, isDark, row, now),
                ],
              ),

            const SizedBox(height: 28),

            TextField(
              controller: _searchCtrl,
              onChanged: (v) => setState(() => _query = v.trim()),
              decoration: InputDecoration(
                hintText: 'Search by donation number, component or group…',
                prefixIcon:
                    const Icon(LucideIcons.search, size: 18, color: Colors.grey),
                isDense: true,
                filled: true,
                fillColor: isDark ? const Color(0xFF1E293B) : Colors.white,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
            const SizedBox(height: 12),

            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final f in BloodStockFilter.values)
                  FilterChip(
                    key: Key('blood-filter-${f.name}'),
                    selected: filter == f,
                    showCheckmark: false,
                    label: Text(
                      '${f.label} (${counts[f] ?? 0})',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: filter == f
                            ? FontWeight.bold
                            : FontWeight.w500,
                        color: filter == f
                            ? _filterColour(f)
                            : Colors.grey,
                      ),
                    ),
                    backgroundColor:
                        isDark ? const Color(0xFF1E293B) : Colors.white,
                    selectedColor: _filterColour(f).withValues(alpha: 0.12),
                    side: BorderSide(
                      color: filter == f
                          ? _filterColour(f)
                          : (isDark
                              ? const Color(0xFF334155)
                              : const Color(0xFFE2E8F0)),
                    ),
                    onSelected: (_) => setState(() => filter = f),
                  ),
              ],
            ),
            const Divider(height: 32),

            if (listed.isEmpty)
              _emptyState(isDark, 'Nothing here', 'No unit matches that.')
            else
              Column(
                children: [
                  for (final unit in listed) _unitRow(theme, isDark, unit, now),
                ],
              ),
          ],
        ),
      );
    });
  }

  static Color _filterColour(BloodStockFilter f) => switch (f) {
        BloodStockFilter.available => const Color(0xFF10B981),
        BloodStockFilter.quarantine => const Color(0xFFF59E0B),
        BloodStockFilter.expiringSoon => const Color(0xFFEF4444),
        BloodStockFilter.held => const Color(0xFF6366F1),
        BloodStockFilter.discarded => const Color(0xFF64748B),
        BloodStockFilter.all => const Color(0xFFB91C1C),
      };

  Widget _shelfCard(
    ThemeData theme,
    bool isDark,
    BloodShelfRow row,
    DateTime now,
  ) {
    final expiring = row.nextExpiry != null &&
        row.nextExpiry!.isBefore(now.add(bloodExpiringSoon));
    return Container(
      key: Key('shelf-${row.component.name}-${row.abo.name}-${row.rh.name}'),
      width: 208,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: row.isEmpty
              ? const Color(0xFFEF4444).withValues(alpha: 0.4)
              : (isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(LucideIcons.droplet, size: 16, color: Color(0xFFB91C1C)),
              const SizedBox(width: 6),
              Text(
                row.groupLabel,
                style: theme.textTheme.titleMedium
                    ?.copyWith(fontWeight: FontWeight.bold),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            row.component.displayName,
            style: const TextStyle(fontSize: 11, color: Colors.grey),
          ),
          const SizedBox(height: 10),
          Text(
            '${row.available}',
            style: theme.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.bold,
              color: row.isEmpty ? const Color(0xFFEF4444) : null,
            ),
          ),
          const Text('available', style: TextStyle(fontSize: 11, color: Colors.grey)),
          if (row.inQuarantine > 0 || row.held > 0) ...[
            const SizedBox(height: 6),
            Text(
              [
                if (row.inQuarantine > 0) '${row.inQuarantine} in quarantine',
                if (row.held > 0) '${row.held} held',
              ].join(' · '),
              style: const TextStyle(fontSize: 11, color: Colors.grey),
            ),
          ],
          if (row.nextExpiry != null) ...[
            const SizedBox(height: 6),
            Text(
              'Next expiry ${DateFormat('dd MMM').format(row.nextExpiry!)}',
              style: TextStyle(
                fontSize: 11,
                fontWeight: expiring ? FontWeight.bold : FontWeight.normal,
                color: expiring ? const Color(0xFFEF4444) : Colors.grey,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _unitRow(
    ThemeData theme,
    bool isDark,
    BloodUnit unit,
    DateTime now,
  ) {
    final expiring = BloodStock.isExpiringSoon(unit, now);
    final expired = unit.expiredAt(now);
    return Container(
      key: Key('unit-${unit.id}'),
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
      ),
      child: Wrap(
        spacing: 12,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          SizedBox(
            width: 120,
            child: Text(
              unit.donationNumber,
              style: const TextStyle(
                fontWeight: FontWeight.bold,
                fontFamily: 'monospace',
              ),
            ),
          ),
          _pill(unit.groupLabel, const Color(0xFFB91C1C)),
          Text(
            unit.component.displayName,
            style: const TextStyle(fontSize: 12, color: Colors.grey),
          ),
          if (unit.isFresh) _pill('Fresh', const Color(0xFF0D9488)),
          _pill(
            unit.status.displayName,
            _filterColour(
              unit.status == BloodUnitStatus.available
                  ? BloodStockFilter.available
                  : unit.status == BloodUnitStatus.quarantine
                      ? BloodStockFilter.quarantine
                      : unit.status == BloodUnitStatus.discarded
                          ? BloodStockFilter.discarded
                          : BloodStockFilter.held,
            ),
          ),
          Text(
            expired
                ? 'Expired ${DateFormat('dd MMM HH:mm').format(unit.useBy)}'
                : 'Use by ${DateFormat('dd MMM HH:mm').format(unit.useBy)}',
            style: TextStyle(
              fontSize: 12,
              fontWeight: expiring || expired ? FontWeight.bold : FontWeight.normal,
              color: expiring || expired ? const Color(0xFFEF4444) : Colors.grey,
            ),
          ),
          if (unit.thawedAt != null)
            _pill('Thawed', const Color(0xFF6366F1)),
          if (unit.discardReason != null)
            Text(
              unit.discardReason!,
              style: const TextStyle(fontSize: 12, color: Colors.grey),
            ),
        ],
      ),
    );
  }

  Widget _pill(String text, Color colour) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(
          color: colour.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: colour.withValues(alpha: 0.25)),
        ),
        child: Text(
          text,
          style: TextStyle(
            color: colour,
            fontSize: 10,
            fontWeight: FontWeight.bold,
          ),
        ),
      );

  Widget _emptyState(bool isDark, String title, String subtitle) => Container(
        padding: const EdgeInsets.all(40),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF1E293B) : Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
          ),
        ),
        child: Column(
          children: [
            const Icon(LucideIcons.droplet, size: 40, color: Colors.grey),
            const SizedBox(height: 12),
            Text(title,
                style: const TextStyle(
                    fontSize: 16, fontWeight: FontWeight.bold)),
            const SizedBox(height: 6),
            Text(subtitle,
                style: const TextStyle(color: Colors.grey, fontSize: 13),
                textAlign: TextAlign.center),
          ],
        ),
      );
}
