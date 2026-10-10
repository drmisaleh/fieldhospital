import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../../data/models/checkpoint_form.dart';
import '../../../../../data/services/database_service.dart';
import 'package:icrc_fieldhospital/data/services/live_feeds.dart';
import '../../../../design_system/design_system.dart';

/// "2 care prompts due · 3 h" on a board row: what a visit still owes,
/// with a lock when one holds discharge. Nothing when [summary] is null.
class CarePromptsDueChip extends StatelessWidget {
  final CheckpointDueSummary? summary;

  /// The clock, unless a test fixes it.
  final DateTime? now;

  const CarePromptsDueChip({super.key, required this.summary, this.now});

  @override
  Widget build(BuildContext context) {
    final s = summary;
    if (s == null || s.toFill == 0) return const SizedBox.shrink();
    final colors = context.colors;
    final since = s.dueSince;
    final label = [
      s.toFill == 1 ? '1 care prompt due' : '${s.toFill} care prompts due',
      if (since != null)
        CheckpointFormDue.waitLabel((now ?? DateTime.now()).difference(since)),
    ].join(' · ');
    return AppBadge(
      key: Key('care-prompts-due-${s.encounterId}'),
      label: label,
      color: s.holding > 0 ? colors.warningStrong : colors.infoStrong,
      icon: s.holding > 0 ? LucideIcons.lock : LucideIcons.clipboardList,
    );
  }
}

/// Reads what each of [encounterIds] still owes and hands it to [builder],
/// kept current while the board is open
/// ([DatabaseService.watchCheckpointDueSummaries]). A board wraps its rows
/// in one of these and gives each row its [CarePromptsDueChip].
class CarePromptsDueBuilder extends StatefulWidget {
  final List<String> encounterIds;
  final Widget Function(
    BuildContext context,
    Map<String, CheckpointDueSummary> due,
  )
  builder;

  const CarePromptsDueBuilder({
    super.key,
    required this.encounterIds,
    required this.builder,
  });

  @override
  State<CarePromptsDueBuilder> createState() => _CarePromptsDueBuilderState();
}

class _CarePromptsDueBuilderState extends State<CarePromptsDueBuilder> {
  Map<String, CheckpointDueSummary> _due = const {};
  StreamSubscription<Map<String, CheckpointDueSummary>>? _sub;
  String _key = '';

  @override
  void initState() {
    super.initState();
    _listen();
  }

  @override
  void didUpdateWidget(CarePromptsDueBuilder old) {
    super.didUpdateWidget(old);
    _listen();
  }

  /// Listens again only when the set of visits changes, not on every
  /// rebuild of the board.
  void _listen() {
    final ids = widget.encounterIds.toSet().toList()..sort();
    final key = ids.join(',');
    if (key == _key) return;
    _key = key;
    _sub?.cancel();
    _sub = null;
    if (ids.isEmpty || !Get.isRegistered<DatabaseService>()) {
      _due = const {};
      return;
    }
    _sub = LiveSubscription<Map<String, CheckpointDueSummary>>(
      'Care prompts due',
      () => Get.find<DatabaseService>().watchCheckpointDueSummaries(ids),
      (due) {
        if (mounted) setState(() => _due = due);
      },
    );
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _due);
}
