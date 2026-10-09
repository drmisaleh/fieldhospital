import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../../data/models/antenatal_visit.dart';
import '../../../../../data/models/app_permissions.dart';
import '../../../../../data/models/care_gaps.dart';
import '../../../../../data/models/immunisation.dart';
import '../../../../../data/models/patient.dart';
import '../../../../../data/models/pregnancy.dart';
import '../../../../../data/services/database_service.dart';
import '../../../../design_system/design_system.dart';
import '../../../auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/data/services/live_feeds.dart';

/// What the patient is due for and has not had (care_gaps.dart): a child's
/// vaccinations by the EPI schedule, a pregnancy's antenatal care by WHO's
/// eight contacts. Shown for a child under five or a current pregnancy; a
/// vaccination is recorded from here.
class CareGapsCard extends StatefulWidget {
  final Patient patient;

  /// The visit a dose given here is recorded on.
  final String? encounterId;

  /// The childhood schedule to check against: the visit's clinic's, else
  /// the WHO EPI baseline.
  final List<EpiDose> schedule;

  /// The visit is closed: what is due is shown, not recorded on it.
  final bool readOnly;

  const CareGapsCard({
    super.key,
    required this.patient,
    this.encounterId,
    this.schedule = epiSchedule,
    this.readOnly = false,
  });

  @override
  State<CareGapsCard> createState() => _CareGapsCardState();
}

class _CareGapsCardState extends State<CareGapsCard> {
  String? _boundPatientId;
  late Stream<List<Pregnancy>> _pregnancies;
  late Stream<List<AntenatalVisit>> _visits;
  late Stream<List<Immunisation>> _doses;

  @override
  void initState() {
    super.initState();
    _bind();
  }

  @override
  void didUpdateWidget(CareGapsCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    _bind();
  }

  void _bind() {
    final id = widget.patient.id;
    if (id == _boundPatientId) return;
    _boundPatientId = id;
    final db = Get.find<DatabaseService>();
    _pregnancies = LiveFeeds.stream('Pregnancies', () => db.getPregnanciesForPatientStream(id));
    _visits = LiveFeeds.stream('Antenatal visits', () => db.getAntenatalVisitsForPatientStream(id));
    _doses = LiveFeeds.stream('Immunisations', () => db.getImmunisationsForPatientStream(id));
  }

  bool get _isChild =>
      DateTime.now().difference(widget.patient.dateOfBirth).inDays < 5 * 365;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<Pregnancy>>(
      stream: _pregnancies,
      builder: (context, pregSnap) {
        final pregnancy = (pregSnap.data ?? const <Pregnancy>[])
            .where((p) => p.isActive)
            .firstOrNull;
        if (!_isChild && pregnancy == null) return const SizedBox.shrink();
        return StreamBuilder<List<Immunisation>>(
          stream: _doses,
          builder: (context, doseSnap) => StreamBuilder<List<AntenatalVisit>>(
            stream: _visits,
            builder: (context, visitSnap) {
              final now = DateTime.now();
              final gaps = [
                if (_isChild)
                  ...childImmunisationGaps(
                    widget.patient.dateOfBirth,
                    doseSnap.data ?? const [],
                    now,
                    schedule: widget.schedule,
                  ),
                if (pregnancy != null)
                  ...antenatalGaps(pregnancy, visitSnap.data ?? const [], now),
              ];
              return _card(context, gaps, child: _isChild);
            },
          ),
        );
      },
    );
  }

  Widget _card(
    BuildContext context,
    List<CareGap> gaps, {
    required bool child,
  }) {
    final colors = context.colors;
    final auth = Get.isRegistered<AuthController>()
        ? Get.find<AuthController>()
        : null;
    final canRecord = !widget.readOnly &&
        ((auth?.can(AppPermissions.recordVitals) ?? false) ||
            (auth?.can(AppPermissions.enterProgressNote) ?? false));
    final overdue = gaps.where((g) => g.level == CareGapLevel.overdue).length;
    // Spaced from what follows here, so nothing is left when it is hidden.
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.lg),
      child: AppCard(
        key: const Key('care-gaps-card'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const AppSectionHeader(
              title: 'Care Gaps',
              icon: LucideIcons.listTodo,
              tintTitle: false,
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              gaps.isEmpty
                  ? (child
                        ? 'Vaccinations are up to date for age.'
                        : 'Antenatal care is up to date.')
                  : '${gaps.length} due${overdue == 0 ? '' : ', $overdue overdue'}.',
              style: context.text.caption,
            ),
            for (final g in gaps) ...[
              const SizedBox(height: AppSpacing.sm),
              Row(
                key: Key('care-gap-${g.id}'),
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    g.dose != null ? LucideIcons.syringe : LucideIcons.baby,
                    size: AppDimensions.iconSm,
                    color: g.level == CareGapLevel.overdue
                        ? colors.dangerStrong
                        : colors.warningStrong,
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Wrap(
                      spacing: AppSpacing.sm,
                      runSpacing: AppSpacing.xxs,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(g.title, style: context.text.cardTitle),
                        AppBadge(
                          label: g.level == CareGapLevel.overdue
                              ? 'Overdue'
                              : 'Due',
                          color: g.level == CareGapLevel.overdue
                              ? colors.dangerStrong
                              : colors.warningStrong,
                        ),
                        Text(g.detail, style: context.text.caption),
                        if (g.dose != null && canRecord)
                          TextButton(
                            key: Key('care-gap-record-${g.id}'),
                            style: AppButtonStyles.dense(),
                            onPressed: () => _record(context, g.dose!),
                            child: const Text('Record'),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _record(BuildContext context, EpiDose dose) async {
    final result = await showAppDialog<(DateTime, ImmunisationSource, String?)>(
      context: context,
      builder: (_) => _RecordDoseDialog(dose: dose),
    );
    if (result == null) return;
    final (givenOn, source, batch) = result;
    final auth = Get.isRegistered<AuthController>()
        ? Get.find<AuthController>()
        : null;
    try {
      await Get.find<DatabaseService>().addImmunisation(
        Immunisation(
          id: '',
          patientId: widget.patient.id,
          encounterId: source == ImmunisationSource.given
              ? widget.encounterId
              : null,
          vaccine: dose.vaccine,
          dose: dose.dose,
          givenOn: givenOn,
          source: source,
          batch: batch,
          recordedByName: auth?.user.value?.name,
        ),
      );
      AppToast.success(
        'Dose recorded',
        '${dose.label}, ${DateFormat('d MMM yyyy').format(givenOn)}',
      );
    } catch (e) {
      AppToast.error('Dose not recorded', '$e'.replaceFirst('Bad state: ', ''));
    }
  }
}

/// When the dose was given, and whether here or as the child's card says.
class _RecordDoseDialog extends StatefulWidget {
  final EpiDose dose;

  const _RecordDoseDialog({required this.dose});

  @override
  State<_RecordDoseDialog> createState() => _RecordDoseDialogState();
}

class _RecordDoseDialogState extends State<_RecordDoseDialog> {
  DateTime _givenOn = DateTime.now();
  ImmunisationSource _source = ImmunisationSource.given;
  final _batch = TextEditingController();

  @override
  void dispose() {
    _batch.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _givenOn,
      firstDate: DateTime(now.year - 6),
      lastDate: now,
    );
    if (picked != null) setState(() => _givenOn = picked);
  }

  @override
  Widget build(BuildContext context) {
    return AppDialog(
      title: 'Record ${widget.dose.label}',
      subtitle: 'Due at ${widget.dose.dueAtLabel}.',
      icon: LucideIcons.syringe,
      maxWidth: AppDimensions.dialogSmall,
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const Key('care-gap-record-confirm'),
          onPressed: () => Navigator.of(context).pop((
            _givenOn,
            _source,
            _batch.text.trim().isEmpty ? null : _batch.text.trim(),
          )),
          child: const Text('Record Dose'),
        ),
      ],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: AppSpacing.xsPlus,
            runSpacing: AppSpacing.xsPlus,
            children: [
              for (final s in ImmunisationSource.values)
                ChoiceChip(
                  key: Key('care-gap-source-${s.wire}'),
                  label: Text(s.label),
                  selected: _source == s,
                  onSelected: (_) => setState(() => _source = s),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          OutlinedButton.icon(
            onPressed: _pickDate,
            icon: const Icon(LucideIcons.calendar, size: AppDimensions.iconSm),
            label: Text('Given ${DateFormat('d MMM yyyy').format(_givenOn)}'),
          ),
          if (_source == ImmunisationSource.given) ...[
            const SizedBox(height: AppSpacing.md),
            TextField(
              key: const Key('care-gap-batch'),
              controller: _batch,
              decoration: const InputDecoration(
                labelText: 'Batch number (optional)',
              ),
            ),
          ],
        ],
      ),
    );
  }
}
