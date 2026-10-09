import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../../app/routes/app_links.dart';
import '../../../../../data/models/patient.dart';
import '../../../../design_system/design_system.dart';
import '../../../common/widgets/scan_field.dart';
import '../../controllers/patient_controller.dart';

/// Scan a wristband, an MCI tag or a tube label - or type the MRN or alias
/// - and see whose it is before anything opens. A code can outlive the
/// record it was printed for (a merged record's MRN, an identified
/// patient's alias); the database answers with the record open now.
Future<void> showFindPatientByCodeDialog(BuildContext context) =>
    showDialog<void>(context: context, builder: (_) => const FindPatientByCodeDialog());

class FindPatientByCodeDialog extends StatefulWidget {
  const FindPatientByCodeDialog({super.key});

  @override
  State<FindPatientByCodeDialog> createState() => _FindPatientByCodeDialogState();
}

class _FindPatientByCodeDialogState extends State<FindPatientByCodeDialog> {
  List<PatientCodeMatch> _matches = const [];

  Future<String?> _find(String code) async {
    try {
      final found = await Get.find<PatientController>().findPatientsByCode(code);
      if (!mounted) return null;
      setState(() => _matches = found);
      return found.isEmpty ? 'No patient you may see carries that code.' : null;
    } catch (e) {
      return 'The search did not complete: $e';
    }
  }

  @override
  Widget build(BuildContext context) {
    return AppDialog(
      key: const Key('find-by-code-dialog'),
      title: 'Find a patient by band or tag',
      subtitle: 'Check the name and record number against the patient before acting.',
      icon: LucideIcons.scanLine,
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Close')),
      ],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ScanField(
            key: const Key('find-by-code-field'),
            label: 'Band, tag or MRN',
            helperText: 'Scan the wristband or an MCI tag, or type the MRN or alias',
            onSubmitted: _find,
          ),
          if (_matches.length > 1) ...[
            const SizedBox(height: AppSpacing.md),
            Text(
              'More than one patient carries this code. Choose by checking the patient.',
              style: context.text.body.copyWith(color: context.colors.warningStrong),
            ),
          ],
          for (final m in _matches) ...[
            const SizedBox(height: AppSpacing.md),
            _Match(match: m),
          ],
        ],
      ),
    );
  }
}

/// Who a code belongs to, said before the chart opens.
class _Match extends StatelessWidget {
  final PatientCodeMatch match;

  const _Match({required this.match});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final p = Get.find<PatientController>().patientsById[match.patientId];
    return AppCard(
      key: Key('find-by-code-match-${match.patientId}'),
      padding: AppInsets.cardDense,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(p?.name ?? 'Patient', style: context.text.sectionTitle),
              if (p?.isUnidentified ?? false) AppBadge(label: 'Unidentified', color: colors.warningStrong),
            ],
          ),
          if (p != null)
            Text(
              '${p.mrnLabel} · ${p.gender == Gender.other ? 'Sex not known' : p.gender.displayName} · '
              '${p.dobIsEstimated ? 'about ' : ''}${p.age} years',
              style: context.text.body,
            ),
          Text('Found by: ${match.how} (${match.value})', style: context.text.caption),
          const SizedBox(height: AppSpacing.sm),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: FilledButton.icon(
              key: Key('find-by-code-open-${match.patientId}'),
              onPressed: () {
                // The dialog's context goes with it.
                final router = GoRouter.maybeOf(context);
                Navigator.of(context).pop();
                router?.go(AppLinks.patient(match.patientId));
              },
              icon: const Icon(LucideIcons.arrowRight, size: AppDimensions.iconSm),
              label: const Text('Open record'),
            ),
          ),
        ],
      ),
    );
  }
}
