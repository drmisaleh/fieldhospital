import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../app/routes/app_routes.dart';
import '../../../../data/models/blood_stock.dart';
import '../../../../data/models/blood_unit.dart';
import '../../../../data/models/isbt128.dart';
import '../../../../data/services/database_service.dart';
import '../controllers/blood_bank_controller.dart';
import '../widgets/blood_bank_dialogs.dart';
import '../widgets/donor_panel.dart';
import 'package:icrc_fieldhospital/ui/design_system/design_system.dart';
import '../../workspace/widgets/remembers_portal_view.dart';

/// The blood bank's shelf (docs/blood-bank-design.md phase 1): what is in the
/// fridge, by component and group, and every unit behind those numbers.
class BloodBankPortalTab extends StatefulWidget {
  const BloodBankPortalTab({super.key});

  @override
  State<BloodBankPortalTab> createState() => _BloodBankPortalTabState();
}

class _BloodBankPortalTabState extends State<BloodBankPortalTab>
    with RemembersPortalView {
  late final BloodBankController ctrl = Get.isRegistered<BloodBankController>()
      ? Get.find<BloodBankController>()
      : Get.put(BloodBankController());

  BloodStockFilter filter = BloodStockFilter.available;

  /// The shelf, or the people who can refill it.
  bool showingPanel = false;
  final TextEditingController _searchCtrl = TextEditingController();
  String _query = '';
  bool _restored = false;

  /// The shelf filter and the donor panel come from the URL, which [_show]
  /// keeps up to date; the search box from the tab.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_restored) return;
    _restored = true;
    _searchCtrl.text = portalMemory.search;
    _query = portalMemory.search.trim();
    try {
      final params = GoRouterState.of(context).uri.queryParameters;
      filter = BloodStockFilter.values.firstWhereOrNull(
            (f) => f.name == params['filter'],
          ) ??
          filter;
      showingPanel = params['view'] == 'donors';
    } catch (_) {
      // Mounted without a router, as the widget tests do.
    }
  }

  /// Apply [change] to the filter or panel shown, and write both into the URL.
  void _show(VoidCallback change) {
    setState(change);
    if (GoRouter.maybeOf(context) == null) return;
    final params = {
      if (filter != BloodStockFilter.available) 'filter': filter.name,
      if (showingPanel) 'view': 'donors',
    };
    context.replace(Uri(
      path: Routes.BLOOD_BANK,
      queryParameters: params.isEmpty ? null : params,
    ).toString());
  }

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
        controller: rememberedScroll('page'),
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text('Blood Bank',
                      style: theme.textTheme.headlineMedium),
                ),
                OutlinedButton.icon(
                  key: const Key('bb-emergency'),
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (_) => const EmergencyReleaseDialog(),
                  ),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFFDC2626),
                    side: const BorderSide(color: Color(0xFFDC2626)),
                  ),
                  icon: const Icon(LucideIcons.triangleAlert, size: 16),
                  label: const Text('Emergency release'),
                ),
                const SizedBox(width: 8),
                FilledButton.icon(
                  key: const Key('bb-receive'),
                  onPressed: _receiveUnit,
                  icon: const Icon(LucideIcons.plus, size: 16),
                  label: const Text('Receive a unit'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            const Text(
              'What is in the fridge, by component and group. A unit is not '
              'available until every screening assay is non-reactive.',
              style: TextStyle(color: Colors.grey),
            ),
            const SizedBox(height: 16),

            AppTabBar<bool>(
              tabKey: const Key('bb-view'),
              selectedValue: showingPanel,
              items: [
                const AppTabItem<bool>(value: false, label: 'Stock'),
                AppTabItem<bool>(
                  value: true,
                  label: 'Donor panel (${ctrl.donors.length})',
                ),
              ],
              onSelected: (v) => _show(() => showingPanel = v),
            ),
            const SizedBox(height: 20),

            if (showingPanel)
              DonorPanel(
                donors: ctrl.donors,
                onSaid: (message, {bool isError = false}) =>
                    _say(message, isError: isError),
              )
            else ...[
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
              onChanged: (v) {
                portalMemory.search = v;
                setState(() => _query = v.trim());
              },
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
                    color: AppChip.fill(context, selected: _filterColour(f).withValues(alpha: 0.12), unselected: isDark ? const Color(0xFF1E293B) : Colors.white),
                    side: BorderSide(
                      color: filter == f
                          ? _filterColour(f)
                          : (isDark
                              ? const Color(0xFF334155)
                              : const Color(0xFFE2E8F0)),
                    ),
                    onSelected: (_) => _show(() => filter = f),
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
              // The eye-readable form, so the screen matches the label.
              Isbt128.readable(unit.donationNumber),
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
          // A bag released on someone else's certificate should never look
          // the same as one this laboratory tested.
          if (unit.screeningSource == ScreeningSource.supplier)
            _pill('Supplier screened', const Color(0xFF6366F1)),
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
          _actionsFor(unit),
        ],
      ),
    );
  }

  /// What can be done to a unit depends on where it is in its life, so the
  /// menu only offers what the server would accept.
  Widget _actionsFor(BloodUnit unit) {
    final actions = <String, String>{
      if (unit.status == BloodUnitStatus.quarantine ||
          unit.status == BloodUnitStatus.available)
        'screen': unit.screening.isEmpty ? 'Record screening' : 'Update screening',
      if (unit.status == BloodUnitStatus.available)
        'issue': 'Crossmatch & issue',
      if (unit.status == BloodUnitStatus.reserved ||
          unit.status == BloodUnitStatus.crossmatched)
        'release': 'Release to the shelf',
      if (unit.status == BloodUnitStatus.issued) 'return': 'Return',
      if (!unit.status.isTerminal) 'discard': 'Discard',
    };
    if (actions.isEmpty) return const SizedBox.shrink();
    return PopupMenuButton<String>(
      key: Key('bb-actions-${unit.id}'),
      icon: const Icon(LucideIcons.ellipsisVertical, size: 16),
      tooltip: 'Actions',
      itemBuilder: (_) => [
        for (final e in actions.entries)
          PopupMenuItem(value: e.key, child: Text(e.value)),
      ],
      onSelected: (action) => _run(action, unit),
    );
  }

  Future<void> _receiveUnit() async {
    final received = await showDialog<bool>(
      context: context,
      builder: (_) => const ReceiveBloodUnitDialog(),
    );
    if (received == true && mounted) {
      _say('Unit received. It is in quarantine until screening is complete.');
    }
  }

  Future<void> _run(String action, BloodUnit unit) async {
    final db = Get.find<DatabaseService>();
    switch (action) {
      case 'screen':
        final status = await showDialog<BloodUnitStatus>(
          context: context,
          builder: (_) => BloodScreeningDialog(unit: unit),
        );
        if (status != null && mounted) {
          _say(switch (status) {
            BloodUnitStatus.available =>
              '${unit.donationNumber} is screened and on the shelf.',
            BloodUnitStatus.discarded =>
              '${unit.donationNumber} was discarded: a reactive assay.',
            _ => '${unit.donationNumber} stays in quarantine.',
          });
        }
      case 'issue':
        final outcome = await showDialog<String>(
          context: context,
          builder: (_) => CrossmatchAndIssueDialog(unit: unit),
        );
        if (outcome != null && mounted) {
          _say(outcome == 'issued'
              ? '${unit.donationNumber} is issued. The 30-minute clock has started.'
              : '${unit.donationNumber} was incompatible and is back on the shelf.');
        }
      case 'release':
        await _guard(() => db.releaseBloodUnit(unit.id),
            '${unit.donationNumber} is back on the shelf.');
      case 'return':
        await _guard(() async {
          final status = await db.returnBloodUnit(unit.id);
          return status == BloodUnitStatus.discarded
              ? '${unit.donationNumber} was out too long and is discarded.'
              : '${unit.donationNumber} is back on the shelf.';
        }, null);
      case 'discard':
        final reason = await _askReason(unit);
        if (reason == null) return;
        await _guard(() => db.discardBloodUnit(unit.id, reason),
            '${unit.donationNumber} is discarded.');
    }
  }

  Future<String?> _askReason(BloodUnit unit) async {
    final controller = TextEditingController();
    final reason = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Discard ${unit.donationNumber}'),
        content: TextField(
          key: const Key('bb-discard-reason'),
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Why *',
            helperText: 'Recorded against the unit for good',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Cancel')),
          FilledButton(
            key: const Key('bb-discard-confirm'),
            onPressed: () => Navigator.of(context).pop(controller.text.trim()),
            child: const Text('Discard'),
          ),
        ],
      ),
    );
    controller.dispose();
    return (reason == null || reason.isEmpty) ? null : reason;
  }

  /// Runs a server action and reports what it said, success or refusal. The
  /// server's message is the one shown: it knows why.
  Future<void> _guard(Future<Object?> Function() action, String? onSuccess) async {
    try {
      final result = await action();
      if (!mounted) return;
      _say(onSuccess ?? (result is String ? result : 'Done.'));
    } catch (e) {
      if (!mounted) return;
      _say('$e'.replaceFirst('Bad state: ', ''), isError: true);
    }
  }

  void _say(String message, {bool isError = false}) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(message),
      backgroundColor: isError ? const Color(0xFFDC2626) : null,
    ));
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
