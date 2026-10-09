import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../app/utils/clinical_number.dart';
import '../../../../data/models/app_permissions.dart';
import '../../../../data/models/mci_tag_stock.dart';
import '../../../../data/services/database_service.dart';
import '../../../design_system/design_system.dart';
import '../../auth/controllers/auth_controller.dart';
import 'mci_tag_print.dart';

/// The hospital's stock of pre-made MCI tags: each batch and what is left
/// of it, printing, a new batch, and cancelling unused tags that were lost
/// or damaged. A tag already on a patient is not cancelled; their band
/// carries the same MRN.
Future<void> showMciTagStockDialog(BuildContext context) =>
    showDialog<void>(context: context, builder: (_) => const MciTagStockDialog());

class MciTagStockDialog extends StatefulWidget {
  const MciTagStockDialog({super.key});

  @override
  State<MciTagStockDialog> createState() => _MciTagStockDialogState();
}

class _MciTagStockDialogState extends State<MciTagStockDialog> {
  late Future<List<MciTagBatch>> _batches = _db.getMciTagBatches();
  final _count = TextEditingController(text: '100');
  final _label = TextEditingController();
  final _codes = TextEditingController();
  final _reason = TextEditingController();
  bool _busy = false;
  String? _error;
  String? _done;

  DatabaseService get _db => Get.find<DatabaseService>();

  bool get _mayManage =>
      Get.isRegistered<AuthController>() && Get.find<AuthController>().can(AppPermissions.declareMci);

  @override
  void dispose() {
    for (final c in [_count, _label, _codes, _reason]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _run(Future<String> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
      _done = null;
    });
    try {
      final done = await action();
      if (!mounted) return;
      setState(() {
        _done = done;
        _batches = _db.getMciTagBatches();
      });
    } catch (e) {
      if (mounted) setState(() => _error = e is StateError ? e.message : '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _generate() async {
    final count = ClinicalNumber.parseWhole(_count.text.trim());
    if (count == null || count < 1 || count > 1000) {
      setState(() => _error = 'A batch is 1 to 1000 tags.');
      return;
    }
    if (_label.text.trim().isEmpty) {
      setState(() => _error = 'Name the batch: where the tags will be kept.');
      return;
    }
    await _run(() async {
      await _db.generateMciTagBatch(count: count, label: _label.text.trim());
      _label.clear();
      return '$count tags reserved. Print them from the batch above.';
    });
  }

  Future<void> _cancel() async {
    final codes = _codes.text.split(RegExp(r'[\s,;]+')).where((c) => c.isNotEmpty).toList();
    if (codes.isEmpty) {
      setState(() => _error = 'Scan or type the tags to cancel.');
      return;
    }
    if (_reason.text.trim().isEmpty) {
      setState(() => _error = 'Say why the tags are cancelled.');
      return;
    }
    await _run(() async {
      final n = await _db.cancelMciTags(codes, reason: _reason.text.trim());
      _codes.clear();
      _reason.clear();
      return n == 1 ? '1 tag cancelled.' : '$n tags cancelled.';
    });
  }

  Future<void> _print(MciTagBatch b) async {
    final mrns = await _db.getAvailableMciTags(b.id);
    if (mrns.isEmpty) return;
    await printMciTags(mrns, batchLabel: b.label);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return AppDialog(
      key: const Key('mci-tag-stock-dialog'),
      title: 'Pre-made MCI tags',
      subtitle: 'Each tag carries a record number reserved when it was printed. '
          "Scanned at arrival, it becomes the casualty's MRN.",
      icon: LucideIcons.tags,
      maxWidth: AppDimensions.dialogLarge,
      actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Close'))],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FutureBuilder<List<MciTagBatch>>(
            future: _batches,
            builder: (context, snap) {
              if (snap.connectionState != ConnectionState.done) return const AppLoadingState();
              if (snap.hasError) return Text('The stock could not be read: ${snap.error}');
              final batches = snap.data ?? const <MciTagBatch>[];
              if (batches.isEmpty) {
                return Text('No tags printed yet.', key: const Key('mci-tags-none'), style: context.text.body);
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final b in batches)
                    Padding(
                      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                      child: AppCard(
                        key: Key('mci-tag-batch-${b.id}'),
                        padding: AppInsets.cardDense,
                        child: Wrap(
                          spacing: AppSpacing.md,
                          runSpacing: AppSpacing.sm,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(b.label, style: context.text.sectionTitle),
                                Text(
                                  '${b.available} available · ${b.assigned} on patients · ${b.cancelled} cancelled',
                                  style: context.text.body,
                                ),
                                Text(
                                  'Printed ${DateFormat('d MMM yyyy').format(b.createdAt)}'
                                  '${b.createdByName == null ? '' : ' by ${b.createdByName}'}',
                                  style: context.text.caption,
                                ),
                              ],
                            ),
                            if (b.available > 0)
                              OutlinedButton.icon(
                                key: Key('mci-tag-print-${b.id}'),
                                onPressed: _busy ? null : () => _print(b),
                                icon: const Icon(LucideIcons.printer, size: AppDimensions.iconSm),
                                label: Text('Print ${b.available} available'),
                              ),
                          ],
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
          if (_mayManage) ...[
            const SizedBox(height: AppSpacing.lg),
            Text('New batch', style: context.text.sectionTitle),
            const SizedBox(height: AppSpacing.sm),
            Wrap(
              spacing: AppSpacing.md,
              runSpacing: AppSpacing.sm,
              children: [
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: AppDimensions.dialogSmall / 2),
                  child: TextField(
                    key: const Key('mci-tag-count'),
                    controller: _count,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'How many'),
                  ),
                ),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: AppDimensions.dialogSmall),
                  child: TextField(
                    key: const Key('mci-tag-label'),
                    controller: _label,
                    decoration: const InputDecoration(labelText: 'Kept where', hintText: 'e.g. ER store cupboard'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: FilledButton.icon(
                key: const Key('mci-tag-generate'),
                onPressed: _busy ? null : _generate,
                icon: const Icon(LucideIcons.plus, size: AppDimensions.iconSm),
                label: const Text('Reserve and add batch'),
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            Text('Cancel unused tags', style: context.text.sectionTitle),
            const SizedBox(height: AppSpacing.sm),
            TextField(
              key: const Key('mci-tag-cancel-codes'),
              controller: _codes,
              minLines: 1,
              maxLines: null,
              decoration: const InputDecoration(labelText: 'Tags (scan or type, one after another)'),
            ),
            const SizedBox(height: AppSpacing.sm),
            TextField(
              key: const Key('mci-tag-cancel-reason'),
              controller: _reason,
              decoration: const InputDecoration(labelText: 'Why', hintText: 'e.g. Water damage in the store'),
            ),
            const SizedBox(height: AppSpacing.sm),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: OutlinedButton.icon(
                key: const Key('mci-tag-cancel'),
                onPressed: _busy ? null : _cancel,
                icon: const Icon(LucideIcons.ban, size: AppDimensions.iconSm),
                label: const Text('Cancel these tags'),
              ),
            ),
          ],
          if (_done != null) ...[
            const SizedBox(height: AppSpacing.md),
            Text(_done!, key: const Key('mci-tag-done'), style: context.text.body.copyWith(color: colors.success)),
          ],
          if (_error != null) ...[
            const SizedBox(height: AppSpacing.md),
            Text(_error!, key: const Key('mci-tag-error'), style: context.text.body.copyWith(color: colors.danger)),
          ],
        ],
      ),
    );
  }
}
