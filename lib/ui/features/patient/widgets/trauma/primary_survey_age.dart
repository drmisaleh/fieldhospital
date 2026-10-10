import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../../data/models/primary_survey.dart';
import '../../../../../data/services/database_service.dart';
import '../../../../../data/services/live_feeds.dart';
import '../../../../design_system/design_system.dart';

/// "Survey 25 min ago" on a board row: how long since the trauma patient
/// was last surveyed, in the danger colour when that survey was critical.
/// Nothing when the visit has no survey.
class PrimarySurveyAgeChip extends StatelessWidget {
  final PrimarySurvey? survey;

  /// The clock, unless a test fixes it.
  final DateTime? now;

  const PrimarySurveyAgeChip({super.key, required this.survey, this.now});

  /// "just now", "25 min ago", "2 h 10 min ago".
  static String age(Duration d) {
    if (d.inMinutes < 1) return 'just now';
    if (d.inHours < 1) return '${d.inMinutes} min ago';
    final m = d.inMinutes.remainder(60);
    return m == 0 ? '${d.inHours} h ago' : '${d.inHours} h $m min ago';
  }

  @override
  Widget build(BuildContext context) {
    final s = survey;
    if (s == null) return const SizedBox.shrink();
    final colors = context.colors;
    final critical = s.isCritical ?? s.isCriticalNow;
    final ago = age((now ?? DateTime.now()).difference(s.surveyedAt));
    return AppBadge(
      key: Key('primary-survey-age-${s.encounterId}'),
      label: critical ? 'Survey $ago · critical' : 'Survey $ago',
      color: critical ? colors.dangerStrong : colors.infoStrong,
      icon: critical ? LucideIcons.triangleAlert : LucideIcons.shieldCheck,
    );
  }
}

/// Reads the latest survey of each of [encounterIds] and hands them to
/// [builder], kept current while the board is open
/// ([DatabaseService.watchLatestPrimarySurveys]).
class LatestPrimarySurveysBuilder extends StatefulWidget {
  final List<String> encounterIds;
  final Widget Function(BuildContext context, Map<String, PrimarySurvey> latest)
  builder;

  const LatestPrimarySurveysBuilder({
    super.key,
    required this.encounterIds,
    required this.builder,
  });

  @override
  State<LatestPrimarySurveysBuilder> createState() =>
      _LatestPrimarySurveysBuilderState();
}

class _LatestPrimarySurveysBuilderState
    extends State<LatestPrimarySurveysBuilder> {
  Map<String, PrimarySurvey> _latest = const {};
  StreamSubscription<Map<String, PrimarySurvey>>? _sub;
  String _key = '';

  @override
  void initState() {
    super.initState();
    _listen();
  }

  @override
  void didUpdateWidget(LatestPrimarySurveysBuilder old) {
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
      _latest = const {};
      return;
    }
    _sub = LiveSubscription<Map<String, PrimarySurvey>>(
      'Primary surveys',
      () => Get.find<DatabaseService>().watchLatestPrimarySurveys(ids),
      (latest) {
        if (mounted) setState(() => _latest = latest);
      },
    );
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _latest);
}
