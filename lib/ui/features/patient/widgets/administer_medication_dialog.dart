import 'package:flutter/material.dart';

import 'witness_badge_check.dart';
import '../../../../data/models/staff_credentials.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../../data/models/clinical_action_models.dart';
import '../../../../data/models/allergen_catalog.dart';
import '../../../../data/models/drug_product.dart';
import '../../../../data/services/database_service.dart';
import '../../../../data/services/medication_scheduler_service.dart';
import '../../auth/controllers/auth_controller.dart';
import '../controllers/patient_controller.dart';
import '../../workspace/widgets/patient_scope.dart';
import '../controllers/patient_session_registry.dart';
import 'package:fieldhospital/ui/design_system/design_system.dart';
import 'package:fieldhospital/data/services/live_feeds.dart';

class AdministerMedicationDialog extends StatefulWidget {
  final MedicationOrder order;
  final MedicationChartSlot? slot;
  final Function({
    required AdministrationStatus status,
    required String doseGiven,
    required String routeUsed,
    String? administeredBy,
    String? administeredById,
    String? witnessId,
    String? witnessAttestationId,
    String? injectionSite,
    String? prnReason,
    String? preDoseAssessment,
    String? holdParameterReason,
    String? earlyReason,
    DateTime? actualTime,
    String? reasonNotGiven,
    String? notes,
    bool overrideHold,
    String? overrideReason,
  })
  onDocumented;

  const AdministerMedicationDialog({
    super.key,
    required this.order,
    this.slot,
    required this.onDocumented,
  });

  @override
  State<AdministerMedicationDialog> createState() =>
      _AdministerMedicationDialogState();
}

enum AdminMode { given, notGiven }

enum NotGivenReasonCategory {
  held,
  refused,
  notAvailable,
  outOfBed,
  others;

  String get label {
    switch (this) {
      case NotGivenReasonCategory.held:
        return 'Held';
      case NotGivenReasonCategory.refused:
        return 'Refused';
      case NotGivenReasonCategory.notAvailable:
        return 'Not Available';
      case NotGivenReasonCategory.outOfBed:
        return 'Out of Bed';
      case NotGivenReasonCategory.others:
        return 'Others';
    }
  }

  AdministrationStatus get mappedStatus {
    switch (this) {
      case NotGivenReasonCategory.held:
        return AdministrationStatus.held;
      case NotGivenReasonCategory.refused:
        return AdministrationStatus.refused;
      case NotGivenReasonCategory.notAvailable:
        return AdministrationStatus.notAvailable;
      case NotGivenReasonCategory.outOfBed:
      case NotGivenReasonCategory.others:
        return AdministrationStatus.missed;
    }
  }
}

class _AdministerMedicationDialogState
    extends State<AdministerMedicationDialog> {
  final _formKey = GlobalKey<FormState>();
  late TextEditingController _doseGivenController;
  late TextEditingController _routeUsedController;

  /// Why the route given is not the one ordered; asked only then.
  final _routeReasonController = TextEditingController();

  /// A PRN dose: what it is for, and how the patient is before it, so its
  /// effect can be judged when it is reassessed.
  final _prnReasonController = TextEditingController();
  final _preDoseController = TextEditingController();
  bool get _isPrnDose =>
      _adminMode == AdminMode.given &&
      (widget.order.scheduleType == MedicationScheduleType.prn ||
          widget.order.schedule.kind == ScheduleKind.prn);

  /// An opioid, by the allergen catalogue's drug classes: before it is
  /// given, the patient's pain and sedation are recorded (POSS), and a
  /// patient at sedation 3 or 4 is not given it. Morphine went in with
  /// neither asked.
  late final bool _isOpioid = () {
    final catalog = Get.isRegistered<PatientController>()
        ? Get.find<PatientController>().allergyCatalog
        : AllergyCatalog.seeded;
    final codes = catalog.codesForDrug(
      drugProductId: widget.order.drugProductId,
      names: [widget.order.medicationName, widget.order.genericName],
    );
    return codes.any((c) => c == 'opioids' || catalog.ancestors(c).contains('opioids'));
  }();
  bool get _isOpioidDose => _adminMode == AdminMode.given && _isOpioid;

  /// Pain (0-10) and sedation (POSS) before an opioid.
  int? _painBefore;
  String? _sedationBefore;
  bool _opioidCheckMissing = false;

  /// The Pasero Opioid-induced Sedation Scale.
  static const _poss = {
    'S': 'S - Asleep, easy to rouse',
    '1': '1 - Awake and alert',
    '2': '2 - Slightly drowsy, easily roused',
    '3': '3 - Frequently drowsy, drifts off mid-sentence',
    '4': '4 - Somnolent, minimal or no response',
  };
  bool get _tooSedated => _sedationBefore == '3' || _sedationBefore == '4';

  /// The pain and sedation as kept on the dose.
  String? get _opioidCheckLine => _isOpioidDose && _painBefore != null && _sedationBefore != null
      ? 'Pain $_painBefore/10; sedation POSS ${_poss[_sedationBefore]!}'
      : null;

  /// The order's hold parameters against the patient's latest reading of
  /// each in the last day: (parameter, reading or null, when).
  late final List<(HoldParameter, num?, DateTime?)> _holdChecks = () {
    final params = widget.order.schedule.holdParameters;
    if (params.isEmpty || !Get.isRegistered<PatientController>()) {
      return [for (final h in params) (h, null, null)];
    }
    final dayAgo = DateTime.now().subtract(const Duration(hours: 24));
    final recent = Get.find<PatientController>()
        .allVitals
        .where((v) => v.patientId == widget.order.patientId && v.timestamp.isAfter(dayAgo))
        .toList()
      ..sort((a, b) => b.timestamp.compareTo(a.timestamp));
    return [
      for (final h in params)
        () {
          for (final v in recent) {
            final r = h.readingIn(v);
            if (r != null) return (h, r, v.timestamp);
          }
          return (h, null, null);
        }(),
    ];
  }();

  /// Hold parameters the latest vitals meet.
  List<(HoldParameter, num?, DateTime?)> get _holdMet =>
      [for (final c in _holdChecks) if (c.$2 != null && c.$1.isMetBy(c.$2!)) c];

  final _holdParamReasonController = TextEditingController();

  /// Where an IM or SC dose went; asked only for an injection.
  String? _injectionSite;
  bool _siteMissing = false;

  bool get _isInjection =>
      _adminMode == AdminMode.given &&
      InjectionSites.isInjection(_routeUsedController.text.trim().isEmpty
          ? widget.order.route
          : _routeUsedController.text.trim());

  /// The last site this drug went into, so the next one rotates.
  late final MedicationAdministrationRecord? _lastInjection = () {
    if (!Get.isRegistered<PatientSessionRegistry>()) return null;
    try {
      final recs = PatientScope.medicationsFor(widget.order.patientId)
          .administrations
          .where((m) =>
              m.lineSite != null &&
              m.eventType == null &&
              m.status.countsAsAdministered &&
              (m.medicationOrderId == widget.order.id ||
                  (m.medicationName ?? '').toLowerCase() == widget.order.medicationName.toLowerCase()))
          .toList()
        ..sort((a, b) => (b.administeredTime ?? b.createdAt).compareTo(a.administeredTime ?? a.createdAt));
      return recs.firstOrNull;
    } catch (_) {
      return null;
    }
  }();

  /// What stops the dose being finalised, said above the buttons.
  String? _formError;
  final _reasonNotGivenController = TextEditingController();
  final _delayReasonController = TextEditingController();
  final _partialDoseReasonController = TextEditingController();
  final _notesController = TextEditingController();
  final _holdOverrideReasonController = TextEditingController();
  String? _administeredById;

  /// The second person's badge-and-PIN check, once made (attest_witness).
  WitnessAttestation? _witness;

  /// While the dose is being charted: the dialog waits for the answer, and
  /// closes only when it is charted.
  bool _saving = false;
  bool _witnessMissing = false;

  late AdminMode _adminMode;
  NotGivenReasonCategory? _selectedNotGivenCategory;
  DateTime _actualTime = DateTime.now();
  bool _manualDelayed = false;
  bool _manualPartial = false;
  Stream<List<MedicationOrderActionLog>>? _actionsStream;

  @override
  void initState() {
    super.initState();
    _doseGivenController = TextEditingController(text: widget.order.dose);
    _routeUsedController = TextEditingController(text: widget.order.route);
    _adminMode = widget.order.isOnHold ? AdminMode.notGiven : AdminMode.given;
    if (widget.order.isOnHold) {
      _selectedNotGivenCategory = NotGivenReasonCategory.held;
      final initialHoldReason =
          widget.order.discontinueReason != null &&
              widget.order.discontinueReason!.trim().isNotEmpty
          ? widget.order.discontinueReason!.trim()
          : null;
      _reasonNotGivenController.text = initialHoldReason != null
          ? 'On Hold: $initialHoldReason'
          : 'Medication order is on hold';

      if (Get.isRegistered<DatabaseService>()) {
        _actionsStream = LiveFeeds.stream('Order history', () => Get.find<DatabaseService>()
            .getMedicationOrderActionsStream(widget.order.id));
      }
    }
    final currentUser = Get.isRegistered<AuthController>()
        ? Get.find<AuthController>().user.value
        : null;
    _administeredById = currentUser?.uid;
  }

  /// The formulary product this order is for, when it names one.
  DrugProduct? get _product {
    final id = widget.order.drugProductId;
    if (id == null || id.isEmpty || !Get.isRegistered<PatientController>()) {
      return null;
    }
    return Get.find<PatientController>().drugProducts.firstWhereOrNull(
      (p) => p.id == id,
    );
  }

  /// Whether this dose needs a witness. A controlled drug does, and without
  /// one the ward's stock is left holding a dose it no longer has.
  bool get _needsWitness => _adminMode == AdminMode.given && _witnessKind != null;

  /// Why this dose needs a second person, or null: a controlled drug, for
  /// the register; a high-alert drug, for an independent double check of
  /// drug, dose, route and patient. The database asks the same.
  String? get _witnessKind {
    final p = _product;
    if (p == null) return null;
    if (p.isControlled) return 'controlled drug';
    if (p.isHighAlert) return 'high-alert drug';
    return null;
  }

  @override
  void dispose() {
    _doseGivenController.dispose();
    _routeUsedController.dispose();
    _routeReasonController.dispose();
    _prnReasonController.dispose();
    _holdParamReasonController.dispose();
    _earlyReasonController.dispose();
    _preDoseController.dispose();
    _reasonNotGivenController.dispose();
    _delayReasonController.dispose();
    _partialDoseReasonController.dispose();
    _notesController.dispose();
    _holdOverrideReasonController.dispose();
    super.dispose();
  }

  double? _parseDose(String text) {
    final match = RegExp(r'([0-9]+(?:\.[0-9]+)?)').firstMatch(text);
    return match != null ? double.tryParse(match.group(1)!) : null;
  }

  bool get _isPartialDose {
    if (_adminMode != AdminMode.given) return false;
    if (_manualPartial) return true;
    final ordered = _parseDose(widget.order.dose);
    final given = _parseDose(_doseGivenController.text);
    if (ordered != null && given != null && given > 0 && given < ordered) {
      return true;
    }
    return false;
  }

  /// More than was ordered: asked about before it is charted.
  bool get _isOverDose {
    if (_adminMode != AdminMode.given) return false;
    final ordered = _parseDose(widget.order.dose);
    final given = _parseDose(_doseGivenController.text);
    return ordered != null && given != null && given > ordered;
  }

  /// A route other than the one ordered.
  bool get _routeDiffers =>
      _adminMode == AdminMode.given &&
      _routeUsedController.text.trim().isNotEmpty &&
      _routeUsedController.text.trim().toLowerCase() !=
          widget.order.route.trim().toLowerCase();

  /// Given before its slot's window - an hour, or half a shorter interval:
  /// a 06:00 dose at 22:00 the evening before is two doses eight hours apart.
  bool get _isEarly {
    final scheduled = widget.slot?.scheduledTime;
    if (scheduled == null || _adminMode != AdminMode.given) return false;
    return _actualTime.isBefore(scheduled.subtract(MedicationSchedulerService.slotMatchWindow(widget.order)));
  }

  final _earlyReasonController = TextEditingController();

  Duration? get _delayDuration {
    final scheduled = widget.slot?.scheduledTime;
    if (scheduled == null) return null;
    return _actualTime.difference(scheduled);
  }

  bool get _isAutoDelayed {
    final diff = _delayDuration;
    if (diff == null) return false;
    return diff.inMinutes > 60;
  }

  bool get _isDelayedDose {
    if (_adminMode != AdminMode.given) return false;
    return _isAutoDelayed || _manualDelayed;
  }

  List<String> _getQuickChipsForNotGiven(NotGivenReasonCategory category) {
    switch (category) {
      case NotGivenReasonCategory.held:
        return [
          'Low blood pressure (hypotension)',
          'Low heart rate (bradycardia)',
          'Abnormal lab values / electrolytes',
          'NPO for surgery/procedure',
          'Awaiting physician order review',
          'Order suspended / on hold',
        ];
      case NotGivenReasonCategory.refused:
        return [
          'Patient refused - side effect concern',
          'Patient refused - feels better / not needed',
          'Patient refused - nauseated',
          'Patient sleeping - refused waking',
          'Patient/family declined dose',
        ];
      case NotGivenReasonCategory.notAvailable:
        return [
          'Pharmacy out of stock',
          'Medication pending pharmacy delivery',
          'Ward stock depleted',
          'Medication expired on unit',
          'Awaiting compounding/reconstitution',
        ];
      case NotGivenReasonCategory.outOfBed:
        return [
          'Patient in Radiology / CT / X-Ray',
          'Patient in Operating Theatre / PACU',
          'Patient in Physical / Occupational Therapy',
          'Patient off ward with family / transport',
          'Patient in clinic / consult',
        ];
      case NotGivenReasonCategory.others:
        return [
          'Route temporarily unavailable (NPO/no IV)',
          'Sedated / clinically unarousable',
          'Condition improved, dose withheld',
          'Duplicate dose prevented',
          'Order expired or replaced',
        ];
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Dialog(
      shape: const RoundedRectangleBorder(borderRadius: AppRadius.dialogAll),
      child: Container(
        constraints: const BoxConstraints(maxWidth: AppDimensions.dialogLarge),
        width: MediaQuery.of(context).size.width * 0.95,
        padding: AppInsets.dialog,
        child: SingleChildScrollView(
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Top Dialog Bar
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const AppIconTile(
                      icon: LucideIcons.clipboardCheck,
                      size: AppIconTileSize.large,
                    ),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Medication Administration Record (MAR)',
                            style: context.text.dialogTitle,
                          ),
                          Text(
                            'Point-of-Care Nursing Documentation • Regimen v${widget.order.version}',
                            style: context.text.bodySmall.copyWith(
                              color: colors.textMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: const Icon(
                        LucideIcons.x,
                        size: AppDimensions.iconLg,
                      ),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.lg),

                // Prominent Medication Showcase Card
                _buildMedicationCard(),
                const SizedBox(height: AppSpacing.lg),

                // On-Hold Warning Banner
                if (widget.order.isOnHold)
                  StreamBuilder<List<MedicationOrderActionLog>>(
                    stream: _actionsStream,
                    builder: (context, snapshot) {
                      final logs =
                          snapshot.data ?? const <MedicationOrderActionLog>[];
                      final holdLog = logs.firstWhereOrNull(
                        (l) => l.actionType == MedicationOrderActionType.hold,
                      );

                      final holdReason =
                          (holdLog?.reason != null &&
                              holdLog!.reason!.trim().isNotEmpty)
                          ? holdLog.reason!.trim()
                          : (widget.order.discontinueReason != null &&
                                    widget.order.discontinueReason!
                                        .trim()
                                        .isNotEmpty
                                ? widget.order.discontinueReason!.trim()
                                : null);

                      final holdInstructions =
                          (holdLog?.notes != null &&
                              holdLog!.notes!.trim().isNotEmpty)
                          ? holdLog.notes!.trim()
                          : null;

                      final authCtrl = Get.isRegistered<AuthController>()
                          ? Get.find<AuthController>()
                          : null;
                      final clinicianName = holdLog?.performedById != null
                          ? authCtrl?.userCache[holdLog!.performedById]?.name
                          : null;

                      // If reason is now resolved from log, update reasonNotGiven if still default
                      if (holdReason != null &&
                          (_reasonNotGivenController.text.isEmpty ||
                              _reasonNotGivenController.text ==
                                  'Medication order is on hold')) {
                        WidgetsBinding.instance.addPostFrameCallback((_) {
                          if (mounted &&
                              (_reasonNotGivenController.text.isEmpty ||
                                  _reasonNotGivenController.text ==
                                      'Medication order is on hold')) {
                            _reasonNotGivenController.text =
                                'On Hold: $holdReason';
                          }
                        });
                      }

                      return _buildHoldWarningBanner(
                        holdReason: holdReason,
                        holdInstructions: holdInstructions,
                        heldAt: holdLog?.performedAt ?? widget.order.updatedAt,
                        clinicianName: clinicianName,
                      );
                    },
                  ),

                // Primary Administration Status Selector
                Text('Administration Status *', style: context.text.cardTitle),
                const SizedBox(height: AppSpacing.sm),
                Container(
                  decoration: BoxDecoration(
                    color: colors.fill,
                    borderRadius: BorderRadius.circular(AppRadius.lg),
                    border: Border.all(color: colors.border),
                  ),
                  padding: const EdgeInsets.all(AppSpacing.xs),
                  child: Row(
                    children: [
                      // Given Option
                      Expanded(
                        child: InkWell(
                          onTap: () {
                            setState(() {
                              _adminMode = AdminMode.given;
                              if (_doseGivenController.text == '0' ||
                                  _doseGivenController.text.isEmpty) {
                                _doseGivenController.text = widget.order.dose;
                              }
                            });
                          },
                          borderRadius: AppRadius.buttonAll,
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 150),
                            padding: const EdgeInsets.symmetric(
                              vertical: AppSpacing.md,
                              horizontal: AppSpacing.sm,
                            ),
                            decoration: BoxDecoration(
                              color: _adminMode == AdminMode.given
                                  ? colors.successStrong
                                  : Colors.transparent,
                              borderRadius: AppRadius.buttonAll,
                              boxShadow: _adminMode == AdminMode.given
                                  ? AppShadows.raised(colors)
                                  : null,
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  LucideIcons.circleCheck,
                                  size: AppDimensions.iconMd,
                                  color: _adminMode == AdminMode.given
                                      ? colors.onAccent
                                      : colors.textSecondary,
                                ),
                                const SizedBox(width: AppSpacing.sm),
                                // Flexible, so the label wraps under a
                                // large text size instead of overflowing.
                                Flexible(
                                  child: Text(
                                    'Given',
                                    textAlign: TextAlign.center,
                                    style: AppTypography.cardTitle.copyWith(
                                      color: _adminMode == AdminMode.given
                                          ? colors.onAccent
                                          : colors.textBody,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: AppSpacing.xs),
                      // Not Given Option
                      Expanded(
                        child: InkWell(
                          onTap: () {
                            setState(() {
                              _adminMode = AdminMode.notGiven;
                              _doseGivenController.text = '0';
                              // Why it was not given is chosen: "Held" was
                              // picked for every dose, on hold or not.
                              if (widget.order.isOnHold) {
                                _selectedNotGivenCategory ??=
                                    NotGivenReasonCategory.held;
                              }
                            });
                          },
                          borderRadius: AppRadius.buttonAll,
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 150),
                            padding: const EdgeInsets.symmetric(
                              vertical: AppSpacing.md,
                              horizontal: AppSpacing.sm,
                            ),
                            decoration: BoxDecoration(
                              color: _adminMode == AdminMode.notGiven
                                  ? colors.dangerStrong
                                  : Colors.transparent,
                              borderRadius: AppRadius.buttonAll,
                              boxShadow: _adminMode == AdminMode.notGiven
                                  ? AppShadows.raised(colors)
                                  : null,
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  LucideIcons.circleSlash,
                                  size: AppDimensions.iconMd,
                                  color: _adminMode == AdminMode.notGiven
                                      ? colors.onAccent
                                      : colors.textSecondary,
                                ),
                                const SizedBox(width: AppSpacing.sm),
                                // Flexible, so the label wraps under a
                                // large text size instead of overflowing.
                                Flexible(
                                  child: Text(
                                    'Not Given',
                                    textAlign: TextAlign.center,
                                    style: AppTypography.cardTitle.copyWith(
                                      color: _adminMode == AdminMode.notGiven
                                          ? colors.onAccent
                                          : colors.textBody,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: AppSpacing.lg),

                // ==================== NOT GIVEN FLOW ====================
                if (_adminMode == AdminMode.notGiven) ...[
                  Text('Reason Not Given *', style: context.text.cardTitle),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    'Select the primary clinical or operational reason why this dose was not administered:',
                    style: context.text.caption,
                  ),
                  const SizedBox(height: AppSpacing.smPlus),
                  Wrap(
                    spacing: AppSpacing.sm,
                    runSpacing: AppSpacing.sm,
                    children: NotGivenReasonCategory.values.map((cat) {
                      final isSel = _selectedNotGivenCategory == cat;
                      Color color;
                      IconData icon;
                      switch (cat) {
                        case NotGivenReasonCategory.held:
                          color = colors.warningStrong;
                          icon = LucideIcons.pauseCircle;
                          break;
                        case NotGivenReasonCategory.refused:
                          color = colors.dangerStrong;
                          icon = LucideIcons.userX;
                          break;
                        case NotGivenReasonCategory.notAvailable:
                          color = AppPalette.orange600;
                          icon = LucideIcons.packageX;
                          break;
                        case NotGivenReasonCategory.outOfBed:
                          color = colors.infoStrong;
                          icon = LucideIcons.bed;
                          break;
                        case NotGivenReasonCategory.others:
                          color = AppPalette.violet600;
                          icon = LucideIcons.helpCircle;
                          break;
                      }

                      return ChoiceChip(
                        selected: isSel,
                        avatar: Icon(
                          icon,
                          size: AppDimensions.iconSm,
                          color: isSel ? colors.onAccent : color,
                        ),
                        label: Text(
                          cat.label,
                          style: TextStyle(
                            color: isSel ? colors.onAccent : color,
                            fontWeight: isSel
                                ? FontWeight.bold
                                : FontWeight.normal,
                          ),
                        ),
                        color: AppChip.fill(
                          context,
                          selected: color,
                          unselected: AppColors.tint(color),
                        ),
                        side: BorderSide(
                          color: isSel ? color : AppColors.tintBorder(color),
                        ),
                        onSelected: (selected) {
                          if (selected) {
                            setState(() {
                              _selectedNotGivenCategory = cat;
                              if (cat == NotGivenReasonCategory.held &&
                                  widget.order.isOnHold &&
                                  _reasonNotGivenController.text.isEmpty) {
                                _reasonNotGivenController.text =
                                    widget.order.discontinueReason != null &&
                                        widget.order.discontinueReason!
                                            .trim()
                                            .isNotEmpty
                                    ? 'On Hold: ${widget.order.discontinueReason!.trim()}'
                                    : 'Medication order is on hold';
                              }
                            });
                          }
                        },
                      );
                    }).toList(),
                  ),

                  if (_selectedNotGivenCategory != null) ...[
                    const SizedBox(height: AppSpacing.md),
                    Wrap(
                      spacing: AppSpacing.xsPlus,
                      runSpacing: AppSpacing.xsPlus,
                      children:
                          _getQuickChipsForNotGiven(
                            _selectedNotGivenCategory!,
                          ).map((preset) {
                            return ActionChip(
                              backgroundColor: colors.inset,
                              label: Text(preset, style: AppTypography.caption),
                              onPressed: () {
                                setState(() {
                                  _reasonNotGivenController.text = preset;
                                });
                              },
                            );
                          }).toList(),
                    ),
                    const SizedBox(height: AppSpacing.smPlus),
                    TextFormField(
                      controller: _reasonNotGivenController,
                      decoration: InputDecoration(
                        labelText:
                            'Specific Reason Detail (${_selectedNotGivenCategory!.label}) *',
                        hintText:
                            'e.g. Systolic BP < 90 mmHg, withholding dose',
                        border: const OutlineInputBorder(),
                        filled: true,
                        fillColor: colors.card,
                      ),
                      validator: (v) {
                        if (_adminMode == AdminMode.notGiven) {
                          if (_selectedNotGivenCategory == null) {
                            return 'Please select a reason category';
                          }
                          if (v == null || v.trim().isEmpty) {
                            return 'Please specify the reason detail';
                          }
                        }
                        return null;
                      },
                    ),
                  ],
                ],

                // ==================== GIVEN FLOW ====================
                if (_adminMode == AdminMode.given) ...[
                  // Hold Override Justification Card (when Given is selected for an On-Hold order)
                  if (widget.order.isOnHold) ...[
                    Container(
                      padding: const EdgeInsets.all(AppSpacing.mdPlus),
                      decoration: BoxDecoration(
                        color: AppColors.tint(colors.danger),
                        borderRadius: AppRadius.buttonAll,
                        border: Border.all(color: colors.danger),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(
                                LucideIcons.shieldAlert,
                                size: AppDimensions.iconMd,
                                color: colors.dangerStrong,
                              ),
                              const SizedBox(width: AppSpacing.sm),
                              Expanded(
                                child: Text(
                                  'Clinical Override Required for Held Order',
                                  style: context.text.cardTitle.copyWith(
                                    color: colors.dangerStrong,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: AppSpacing.xsPlus),
                          Text(
                            'You are administering a medication that is currently ON HOLD. Provide a mandatory clinical justification for the audit trail:',
                            style: context.text.bodySmall.copyWith(
                              color: colors.dangerStrong,
                            ),
                          ),
                          const SizedBox(height: AppSpacing.smPlus),
                          Wrap(
                            spacing: AppSpacing.xsPlus,
                            runSpacing: AppSpacing.xsPlus,
                            children:
                                [
                                  'Attending Verbal Order',
                                  'Emergency Breakthrough Dose',
                                  'Authorized Pre-Resume Dose',
                                  'Patient Condition Stabilized',
                                ].map((chipReason) {
                                  return ActionChip(
                                    backgroundColor: colors.card,
                                    side: BorderSide(
                                      color: AppColors.tintBorder(
                                        colors.danger,
                                      ),
                                    ),
                                    label: Text(
                                      chipReason,
                                      style: AppTypography.caption.copyWith(
                                        color: colors.dangerStrong,
                                      ),
                                    ),
                                    onPressed: () {
                                      setState(() {
                                        _holdOverrideReasonController.text =
                                            chipReason;
                                      });
                                    },
                                  );
                                }).toList(),
                          ),
                          const SizedBox(height: AppSpacing.smPlus),
                          TextFormField(
                            controller: _holdOverrideReasonController,
                            decoration: InputDecoration(
                              labelText:
                                  'Override Reason & Authorizing Clinician *',
                              hintText:
                                  'e.g. Verbal order by Dr. Smith for breakthrough pain',
                              border: const OutlineInputBorder(),
                              filled: true,
                              fillColor: colors.card,
                            ),
                            validator: (v) {
                              if (widget.order.isOnHold &&
                                  _adminMode == AdminMode.given &&
                                  (v == null || v.trim().isEmpty)) {
                                return 'Clinical override reason is required';
                              }
                              return null;
                            },
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: AppSpacing.mdPlus),
                  ],

                  // Delayed Dose Notice & Reason (if delayed > 1 hour or manual)
                  if (_isDelayedDose) ...[
                    Container(
                      padding: AppInsets.cardDense,
                      decoration: BoxDecoration(
                        color: AppColors.tint(_delayedHue),
                        borderRadius: AppRadius.buttonAll,
                        border: Border.all(
                          color: AppColors.tintBorder(_delayedHue),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Icon(
                                LucideIcons.clockAlert,
                                size: AppDimensions.iconSm,
                                color: _delayedHue,
                              ),
                              const SizedBox(width: AppSpacing.sm),
                              Expanded(
                                child: Text(
                                  'Delayed Administration (> 1 Hour After Scheduled Time)',
                                  style: context.text.bodySmall.copyWith(
                                    fontWeight: FontWeight.bold,
                                    color: _delayedHue,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          if (widget.slot?.scheduledTime != null &&
                              _delayDuration != null &&
                              _delayDuration!.inMinutes > 0) ...[
                            const SizedBox(height: AppSpacing.xs),
                            Text(
                              'Scheduled: ${_formatTime(widget.slot!.scheduledTime)} • Actual: ${_formatTime(_actualTime)} (${_delayDuration!.inHours > 0 ? '${_delayDuration!.inHours}h ' : ''}${_delayDuration!.inMinutes % 60}m late)',
                              style: context.text.caption.copyWith(
                                color: _delayedHue,
                              ),
                            ),
                          ],
                          const SizedBox(height: AppSpacing.sm),
                          Wrap(
                            spacing: AppSpacing.xsPlus,
                            runSpacing: AppSpacing.xsPlus,
                            children:
                                [
                                  'Patient in procedure / imaging',
                                  'Difficult IV access / re-siting',
                                  'Pharmacy delivery delay',
                                  'Patient sleeping / rest',
                                  'Physician clarification',
                                  'Unit emergency',
                                  'Other',
                                ].map((chip) {
                                  return ActionChip(
                                    backgroundColor: colors.card,
                                    label: Text(
                                      chip,
                                      style: AppTypography.caption,
                                    ),
                                    onPressed: () {
                                      setState(() {
                                        _delayReasonController.text = chip;
                                      });
                                    },
                                  );
                                }).toList(),
                          ),
                          const SizedBox(height: AppSpacing.sm),
                          TextFormField(
                            controller: _delayReasonController,
                            decoration: InputDecoration(
                              labelText: 'Reason for Delayed Administration *',
                              hintText:
                                  'e.g. Patient was in CT scan until 15:30',
                              border: const OutlineInputBorder(),
                              filled: true,
                              fillColor: colors.card,
                              isDense: true,
                            ),
                            validator: (v) {
                              if (_adminMode == AdminMode.given &&
                                  _isDelayedDose &&
                                  (v == null || v.trim().isEmpty)) {
                                return 'Reason for delayed dose is required';
                              }
                              return null;
                            },
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: AppSpacing.mdPlus),
                  ],

                  // Dose Given & Route Used
                  _fieldPair(
                    TextFormField(
                      controller: _doseGivenController,
                      decoration: InputDecoration(
                        labelText: 'Dose Given (${widget.order.unit}) *',
                        border: const OutlineInputBorder(),
                        suffixText: widget.order.unit,
                      ),
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      onChanged: (_) => setState(() {}),
                      validator: (v) {
                        if (_adminMode == AdminMode.given &&
                            (v == null || v.trim().isEmpty)) {
                          return 'Required';
                        }
                        return null;
                      },
                    ),
                    TextFormField(
                      key: const Key('administer-route'),
                      controller: _routeUsedController,
                      onChanged: (_) => setState(() {}),
                      decoration: const InputDecoration(
                        labelText: 'Route Used *',
                        border: OutlineInputBorder(),
                      ),
                      validator: (v) {
                        if (_adminMode == AdminMode.given &&
                            (v == null || v.trim().isEmpty)) {
                          return 'Required';
                        }
                        return null;
                      },
                    ),
                  ),

                  // The order's hold parameters, against the latest vitals.
                  if (_holdChecks.isNotEmpty) ...[
                    const SizedBox(height: AppSpacing.sm),
                    AppInset(
                      key: const Key('administer-hold-parameters'),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          for (final (h, reading, at) in _holdChecks)
                            Padding(
                              padding: const EdgeInsets.only(bottom: AppSpacing.xxs),
                              child: Text(
                                reading == null
                                    ? '${h.label}: no reading in the last day - take it before giving'
                                    : '${h.label}: latest ${HoldParameter.format(reading)} ${h.unit} at '
                                        '${DateFormat('HH:mm').format(at!)}${h.isMetBy(reading) ? ' - MET' : ''}',
                                style: context.text.bodySmall.copyWith(
                                  color: reading == null
                                      ? context.colors.warningStrong
                                      : (h.isMetBy(reading) ? context.colors.dangerStrong : context.colors.textBody),
                                  fontWeight: reading != null && h.isMetBy(reading) ? FontWeight.w700 : null,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (_adminMode == AdminMode.given && _holdMet.isNotEmpty) ...[
                      const SizedBox(height: AppSpacing.sm),
                      TextFormField(
                        key: const Key('administer-hold-param-reason'),
                        controller: _holdParamReasonController,
                        decoration: const InputDecoration(
                          labelText: 'A hold parameter is met. Why give it anyway? *',
                          hintText: 'Or chart it as not given: held',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                        validator: (v) => _adminMode == AdminMode.given &&
                                _holdMet.isNotEmpty &&
                                (v == null || v.trim().isEmpty)
                            ? 'Hold the dose, or say why it is given'
                            : null,
                      ),
                    ],
                  ],

                  // A PRN dose: what for, and how the patient is before it.
                  if (_isPrnDose) ...[
                    const SizedBox(height: AppSpacing.sm),
                    if ((widget.order.schedule.prnIndication ?? '').trim().isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(bottom: AppSpacing.xs),
                        child: Text(
                          'Prescribed for: ${widget.order.schedule.prnIndication!.trim()}',
                          style: context.text.helper,
                        ),
                      ),
                    TextFormField(
                      key: const Key('administer-prn-reason'),
                      controller: _prnReasonController,
                      decoration: const InputDecoration(
                        labelText: 'Given for *',
                        hintText: 'e.g. Pain in the wound; nausea',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      validator: (v) => _isPrnDose && (v == null || v.trim().isEmpty)
                          ? 'Say what this dose is for'
                          : null,
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    TextFormField(
                      key: const Key('administer-pre-dose'),
                      controller: _preDoseController,
                      decoration: const InputDecoration(
                        labelText: 'Before the dose *',
                        hintText: 'e.g. Pain 8/10; vomiting twice',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      validator: (v) => _isPrnDose && (v == null || v.trim().isEmpty)
                          ? 'Say how the patient is before it, to judge its effect'
                          : null,
                    ),
                  ],

                  // An opioid: how much pain, and how awake, before it.
                  if (_isOpioidDose) ...[
                    const SizedBox(height: AppSpacing.md),
                    AppChoiceGroup<int>(
                      label: 'Pain before the dose (0-10) *',
                      options: List.generate(11, (i) => i),
                      value: _painBefore,
                      labelOf: (i) => '$i',
                      keyPrefix: 'administer-opioid-pain',
                      onChanged: (v) => setState(() => _painBefore = v),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    AppChoiceGroup<String>(
                      label: 'Sedation before the dose (POSS) *',
                      options: _poss.keys.toList(),
                      value: _sedationBefore,
                      labelOf: (k) => _poss[k]!,
                      keyPrefix: 'administer-opioid-sedation',
                      onChanged: (v) => setState(() => _sedationBefore = v),
                    ),
                    if (_tooSedated)
                      Padding(
                        padding: const EdgeInsets.only(top: AppSpacing.xs),
                        child: Text(
                          'Sedation 3 or 4: do not give the opioid. Chart it as not given (held) '
                          'and tell the prescriber.',
                          key: const Key('administer-opioid-too-sedated'),
                          style: context.text.error,
                        ),
                      )
                    else if (_opioidCheckMissing && (_painBefore == null || _sedationBefore == null))
                      Padding(
                        padding: const EdgeInsets.only(top: AppSpacing.xs),
                        child: Text(
                          'Record the pain and the sedation before an opioid.',
                          key: const Key('administer-opioid-missing'),
                          style: context.text.error,
                        ),
                      ),
                  ],

                  // An injection says where it went: rotation, and the site
                  // to look at when a reaction follows.
                  if (_isInjection) ...[
                    const SizedBox(height: AppSpacing.sm),
                    Text('Injection site *', style: context.text.label),
                    if (_lastInjection != null)
                      Padding(
                        padding: const EdgeInsets.only(top: AppSpacing.xxs),
                        child: Text(
                          'Last: ${_lastInjection.lineSite} at '
                          '${DateFormat('d MMM HH:mm').format(_lastInjection.administeredTime ?? _lastInjection.createdAt)}',
                          key: const Key('administer-last-site'),
                          style: context.text.helper,
                        ),
                      ),
                    const SizedBox(height: AppSpacing.xs),
                    Wrap(
                      spacing: AppSpacing.sm,
                      runSpacing: AppSpacing.sm,
                      children: [
                        for (final site in InjectionSites.optionsFor(
                            _routeUsedController.text.trim().isEmpty
                                ? widget.order.route
                                : _routeUsedController.text.trim()))
                          ChoiceChip(
                            key: ValueKey('administer-site-$site'),
                            label: Text(site),
                            selected: _injectionSite == site,
                            onSelected: (_) => setState(() {
                              _injectionSite = site;
                              _siteMissing = false;
                            }),
                          ),
                      ],
                    ),
                    if (_siteMissing)
                      Padding(
                        padding: const EdgeInsets.only(top: AppSpacing.xs),
                        child: Text(
                          'Choose where it was given.',
                          key: const Key('administer-site-missing'),
                          style: context.text.bodySmall.copyWith(color: context.colors.danger),
                        ),
                      ),
                  ],

                  // Given well before its time says why.
                  if (_isEarly) ...[
                    const SizedBox(height: AppSpacing.sm),
                    TextFormField(
                      key: const Key('administer-early-reason'),
                      controller: _earlyReasonController,
                      decoration: InputDecoration(
                        labelText: 'Due at ${_formatTime(widget.slot!.scheduledTime)}. Why give it now? *',
                        hintText: 'e.g. Going to theatre; clinic time',
                        border: const OutlineInputBorder(),
                        isDense: true,
                      ),
                      validator: (v) => _isEarly && (v == null || v.trim().isEmpty)
                          ? 'Say why the dose is given early'
                          : null,
                    ),
                  ],

                  // A route other than the one ordered says why.
                  if (_routeDiffers) ...[
                    const SizedBox(height: AppSpacing.sm),
                    TextFormField(
                      key: const Key('administer-route-reason'),
                      controller: _routeReasonController,
                      decoration: InputDecoration(
                        labelText:
                            'Why ${_routeUsedController.text.trim()}, not ${widget.order.route}? *',
                        border: const OutlineInputBorder(),
                        isDense: true,
                      ),
                      validator: (v) =>
                          _routeDiffers && (v == null || v.trim().isEmpty)
                          ? 'Say why the route differs from the order'
                          : null,
                    ),
                  ],

                  // Manual Toggles for Partial / Delayed
                  const SizedBox(height: AppSpacing.sm),
                  // A Wrap, so the two flags stack under a large text size.
                  Wrap(
                    spacing: AppSpacing.sm,
                    runSpacing: AppSpacing.sm,
                    children: [
                      FilterChip(
                        label: Text(
                          _isPartialDose
                              ? 'Partial Dose (Flagged)'
                              : 'Flag Partial Dose',
                          style: AppTypography.caption.copyWith(
                            color: _isPartialDose
                                ? colors.warningStrong
                                : colors.textBody,
                            fontWeight: _isPartialDose
                                ? FontWeight.bold
                                : FontWeight.normal,
                          ),
                        ),
                        selected: _isPartialDose,
                        color: AppChip.fill(
                          context,
                          selected: AppColors.tint(colors.warning),
                        ),
                        onSelected: (val) {
                          setState(() {
                            _manualPartial = val;
                          });
                        },
                      ),
                      FilterChip(
                        label: Text(
                          _isDelayedDose
                              ? 'Delayed Dose (Flagged)'
                              : 'Flag Delayed Dose',
                          style: AppTypography.caption.copyWith(
                            color: _isDelayedDose
                                ? _delayedHue
                                : colors.textBody,
                            fontWeight: _isDelayedDose
                                ? FontWeight.bold
                                : FontWeight.normal,
                          ),
                        ),
                        selected: _isDelayedDose,
                        color: AppChip.fill(
                          context,
                          selected: AppColors.tint(_delayedHue),
                        ),
                        onSelected: (val) {
                          setState(() {
                            _manualDelayed = val;
                          });
                        },
                      ),
                    ],
                  ),

                  // Partial Dose Notice & Reason (if dose given < prescribed or manual)
                  if (_isPartialDose) ...[
                    const SizedBox(height: AppSpacing.smPlus),
                    Container(
                      padding: AppInsets.cardDense,
                      decoration: BoxDecoration(
                        color: AppColors.tint(colors.warning),
                        borderRadius: AppRadius.buttonAll,
                        border: Border.all(color: colors.warning),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(
                                LucideIcons.alertTriangle,
                                size: AppDimensions.iconSm,
                                color: colors.warningStrong,
                              ),
                              const SizedBox(width: AppSpacing.sm),
                              Expanded(
                                child: Text(
                                  'Partial Dose Detected',
                                  style: context.text.bodySmall.copyWith(
                                    fontWeight: FontWeight.bold,
                                    color: colors.warningStrong,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: AppSpacing.xs),
                          Text(
                            'Administering ${_doseGivenController.text.trim().isEmpty ? "?" : _doseGivenController.text.trim()} ${widget.order.unit} out of prescribed ${widget.order.dose} ${widget.order.unit}.',
                            style: context.text.caption.copyWith(
                              color: colors.warningStrong,
                            ),
                          ),
                          const SizedBox(height: AppSpacing.sm),
                          Wrap(
                            spacing: AppSpacing.xsPlus,
                            runSpacing: AppSpacing.xsPlus,
                            children:
                                [
                                  'Patient nausea / emesis',
                                  'IV infiltration / lost access',
                                  'Partial dose tolerated',
                                  'Bedside clinical discretion',
                                  'Patient requested lower dose',
                                  'Adverse reaction symptoms',
                                  'Other',
                                ].map((chip) {
                                  return ActionChip(
                                    backgroundColor: colors.card,
                                    label: Text(
                                      chip,
                                      style: AppTypography.caption,
                                    ),
                                    onPressed: () {
                                      setState(() {
                                        _partialDoseReasonController.text =
                                            chip;
                                      });
                                    },
                                  );
                                }).toList(),
                          ),
                          const SizedBox(height: AppSpacing.sm),
                          TextFormField(
                            controller: _partialDoseReasonController,
                            decoration: InputDecoration(
                              labelText: 'Reason for Partial Dose *',
                              hintText:
                                  'e.g. Infusion stopped early due to discomfort',
                              border: const OutlineInputBorder(),
                              filled: true,
                              fillColor: colors.card,
                              isDense: true,
                            ),
                            validator: (v) {
                              if (_adminMode == AdminMode.given &&
                                  _isPartialDose &&
                                  (v == null || v.trim().isEmpty)) {
                                return 'Reason for partial dose is required';
                              }
                              return null;
                            },
                          ),
                        ],
                      ),
                    ),
                  ],
                ],

                const SizedBox(height: AppSpacing.mdPlus),

                // Actual Administration / Event Time
                InkWell(
                  onTap: () async {
                    // The day as well as the time: at 00:10 a dose
                    // given at 23:50 was charted 23 hours ahead.
                    final now = DateTime.now();
                    final day = await showDatePicker(
                      context: context,
                      initialDate: _actualTime.isAfter(now) ? now : _actualTime,
                      firstDate: now.subtract(const Duration(days: 7)),
                      lastDate: now,
                    );
                    if (day == null || !context.mounted) return;
                    final time = await showTimePicker(
                      context: context,
                      initialTime: TimeOfDay.fromDateTime(_actualTime),
                    );
                    if (time == null) return;
                    final picked = DateTime(
                      day.year,
                      day.month,
                      day.day,
                      time.hour,
                      time.minute,
                    );
                    setState(() {
                      if (picked.isAfter(DateTime.now())) {
                        _formError =
                            'A dose is charted at the time it was given, which cannot be later than now.';
                      } else {
                        _actualTime = picked;
                        _formError = null;
                      }
                    });
                  },
                  child: InputDecorator(
                    decoration: InputDecoration(
                      labelText: _adminMode == AdminMode.given
                          ? 'Actual Administration Time'
                          : 'Documentation / Event Time',
                      border: const OutlineInputBorder(),
                      prefixIcon: const Icon(
                        LucideIcons.clock,
                        size: AppDimensions.iconMd,
                      ),
                    ),
                    child: Text(
                      DateUtils.isSameDay(_actualTime, DateTime.now())
                          ? _formatTime(_actualTime)
                          : '${_actualTime.day}/${_actualTime.month} ${_formatTime(_actualTime)}',
                    ),
                  ),
                ),

                const SizedBox(height: AppSpacing.mdPlus),

                // The witness: their badge and PIN, here, with nobody
                // signed out. A controlled drug cannot be charted without.
                WitnessBadgeCheck(
                  key: const Key('administer-witness'),
                  orderId: widget.order.id,
                  required: _needsWitness,
                  label: _needsWitness
                      ? 'Witness ($_witnessKind)'
                      : 'Witness (optional)',
                  onChanged: (w) => setState(() {
                    _witness = w;
                    if (w != null) _witnessMissing = false;
                  }),
                ),
                if (_witnessMissing && _needsWitness)
                  Padding(
                    padding: const EdgeInsets.only(top: AppSpacing.xs),
                    child: Text(
                      'A $_witnessKind needs a witness: ask them to check it, scan their badge and enter their PIN.',
                      key: const Key('administer-witness-missing'),
                      style: context.text.bodySmall.copyWith(
                        color: context.colors.danger,
                      ),
                    ),
                  ),

                const SizedBox(height: AppSpacing.mdPlus),

                // Clinical Notes
                TextFormField(
                  controller: _notesController,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Clinical Notes / Adverse Reactions',
                    hintText:
                        'e.g. Tolerated well, site clean, no reaction noted',
                    border: OutlineInputBorder(),
                  ),
                ),

                const SizedBox(height: AppSpacing.lgPlus),

                // Notice: Immutable record
                Container(
                  padding: const EdgeInsets.all(AppSpacing.smPlus),
                  decoration: BoxDecoration(
                    color: AppColors.tint(colors.info),
                    borderRadius: AppRadius.buttonAll,
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        LucideIcons.lock,
                        size: AppDimensions.iconSm,
                        color: colors.infoStrong,
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(
                        child: Text(
                          'Audit Notice: Administration events create immutable MAR records.',
                          style: context.text.bodySmall.copyWith(
                            color: colors.infoStrong,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: AppSpacing.lgPlus),

                if (_formError != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                    child: Text(
                      _formError!,
                      key: const Key('administer-form-error'),
                      style: context.text.bodySmall.copyWith(
                        color: context.colors.danger,
                      ),
                    ),
                  ),

                // Action buttons. A Wrap, so a large text size puts the
                // finalise button under Cancel instead of overflowing.
                SizedBox(
                  width: double.infinity,
                  child: Wrap(
                    alignment: WrapAlignment.end,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: AppSpacing.md,
                    runSpacing: AppSpacing.sm,
                    children: [
                      TextButton(
                        onPressed: () => Navigator.of(context).pop(),
                        child: const Text('Cancel'),
                      ),
                      ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: _adminMode == AdminMode.given
                              ? colors.successStrong
                              : colors.dangerStrong,
                          foregroundColor: colors.onAccent,
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.lgPlus,
                            vertical: AppSpacing.md,
                          ),
                        ),
                        icon: const Icon(
                          LucideIcons.save,
                          size: AppDimensions.iconMd,
                        ),
                        label: Text(
                          _adminMode == AdminMode.given
                              ? 'Finalize Administration'
                              : 'Finalize Not Given',
                        ),
                        onPressed: _saving
                            ? null
                            : () async {
                                if (_needsWitness && _witness == null) {
                                  setState(() => _witnessMissing = true);
                                  return;
                                }
                                if (_isInjection && _injectionSite == null) {
                                  setState(() => _siteMissing = true);
                                  return;
                                }
                                if (_isOpioidDose &&
                                    (_painBefore == null || _sedationBefore == null || _tooSedated)) {
                                  setState(() => _opioidCheckMissing = true);
                                  return;
                                }
                                if (_formKey.currentState!.validate()) {
                                  final authCtrl =
                                      Get.isRegistered<AuthController>()
                                      ? Get.find<AuthController>()
                                      : null;
                                  final effectiveAdministeredById =
                                      _administeredById ??
                                      authCtrl?.user.value?.uid;
                                  final isHoldOverride =
                                      widget.order.isOnHold &&
                                      _adminMode == AdminMode.given;

                                  AdministrationStatus finalStatus;
                                  String finalDose;
                                  String? finalReasonNotGiven;
                                  final notesList = <String>[];

                                  if (_notesController.text.trim().isNotEmpty) {
                                    notesList.add(_notesController.text.trim());
                                  }

                                  if (_adminMode == AdminMode.given) {
                                    if (_isDelayedDose) {
                                      finalStatus =
                                          AdministrationStatus.delayed;
                                      final delayReason = _delayReasonController
                                          .text
                                          .trim();
                                      if (delayReason.isNotEmpty) {
                                        notesList.add(
                                          'Delayed Dose Reason: $delayReason',
                                        );
                                      }
                                    } else {
                                      finalStatus = AdministrationStatus.given;
                                    }
                                    finalDose = _doseGivenController.text
                                        .trim();
                                    if (_routeDiffers) {
                                      notesList.add(
                                        'Route ${_routeUsedController.text.trim()} instead of ${widget.order.route}: '
                                        '${_routeReasonController.text.trim()}',
                                      );
                                    }
                                    if (_isPartialDose) {
                                      final partialReason =
                                          _partialDoseReasonController.text
                                              .trim();
                                      if (partialReason.isNotEmpty) {
                                        notesList.add(
                                          'Partial Dose ($finalDose of ${widget.order.dose} ${widget.order.unit}): $partialReason',
                                        );
                                      }
                                    }
                                    finalReasonNotGiven = null;
                                  } else {
                                    // Not Given
                                    final cat =
                                        _selectedNotGivenCategory ??
                                        NotGivenReasonCategory.others;
                                    finalStatus = cat.mappedStatus;
                                    finalDose = '0';
                                    final reasonDetail =
                                        _reasonNotGivenController.text.trim();
                                    finalReasonNotGiven =
                                        '${cat.label}: $reasonDetail';
                                  }

                                  if (_actualTime.isAfter(
                                    DateTime.now().add(
                                      const Duration(minutes: 1),
                                    ),
                                  )) {
                                    setState(
                                      () => _formError =
                                          'A dose is charted at the time it was given, which cannot be later than now.',
                                    );
                                    return;
                                  }
                                  // More than was ordered is asked about, never
                                  // charted on its own: only less was checked.
                                  if (_isOverDose) {
                                    final more = await showDialog<bool>(
                                      context: context,
                                      builder: (ctx) => AlertDialog(
                                        title: const Text('More than ordered?'),
                                        content: Text(
                                          '$finalDose ${widget.order.unit} is more than the '
                                          '${widget.order.dose} ${widget.order.unit} ordered.',
                                        ),
                                        actions: [
                                          TextButton(
                                            key: const Key('overdose-correct'),
                                            onPressed: () =>
                                                Navigator.of(ctx).pop(false),
                                            child: const Text(
                                              'Correct the dose',
                                            ),
                                          ),
                                          FilledButton(
                                            key: const Key('overdose-confirm'),
                                            onPressed: () =>
                                                Navigator.of(ctx).pop(true),
                                            child: const Text('It was given'),
                                          ),
                                        ],
                                      ),
                                    );
                                    if (more != true || !context.mounted) {
                                      return;
                                    }
                                    notesList.add(
                                      'Dose above the order confirmed ($finalDose of ${widget.order.dose} ${widget.order.unit})',
                                    );
                                  }
                                  setState(() => _saving = true);
                                  final result = await widget.onDocumented(
                                    status: finalStatus,
                                    doseGiven: finalDose,
                                    routeUsed: _adminMode == AdminMode.given
                                        ? _routeUsedController.text.trim()
                                        : widget.order.route,
                                    administeredById: effectiveAdministeredById,
                                    witnessId: _witness?.witnessId,
                                    witnessAttestationId: _witness?.id,
                                    injectionSite: _isInjection ? _injectionSite : null,
                                    prnReason: _isPrnDose ? _prnReasonController.text.trim() : null,
                                    preDoseAssessment: () {
                                      final before = [
                                        if (_isPrnDose) _preDoseController.text.trim(),
                                        ?_opioidCheckLine,
                                      ].where((t) => t.isNotEmpty).join('; ');
                                      return before.isEmpty ? null : before;
                                    }(),
                                    earlyReason: _isEarly ? _earlyReasonController.text.trim() : null,
                                    holdParameterReason: _adminMode == AdminMode.given && _holdMet.isNotEmpty
                                        ? _holdParamReasonController.text.trim()
                                        : null,
                                    actualTime: _actualTime,
                                    reasonNotGiven: finalReasonNotGiven,
                                    notes: notesList.isNotEmpty
                                        ? notesList.join(' • ')
                                        : null,
                                    overrideHold: isHoldOverride,
                                    overrideReason: isHoldOverride
                                        ? _holdOverrideReasonController.text
                                              .trim()
                                        : null,
                                  );
                                  if (!context.mounted) return;
                                  setState(() => _saving = false);
                                  // Kept open, with what was typed, when it was not
                                  // charted; the chart has said why.
                                  if (result == false) return;
                                  Navigator.of(context).pop();
                                }
                              },
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// The MAR's purple for a delayed dose: a meaning hue, not a role.
  static const _delayedHue = AppPalette.violet600;

  /// Two fields side by side, or one above the other when the width left
  /// for each (at the user's text size) is too small to read them.
  Widget _fieldPair(Widget first, Widget second) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final perField = (constraints.maxWidth - AppSpacing.md) / 2;
        if (perField / AppDimensions.textFactor(context) < 120) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              first,
              const SizedBox(height: AppSpacing.field),
              second,
            ],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: first),
            const SizedBox(width: AppSpacing.md),
            Expanded(child: second),
          ],
        );
      },
    );
  }

  String _formatTime(DateTime dt) {
    final h = dt.hour.toString().padLeft(2, '0');
    final m = dt.minute.toString().padLeft(2, '0');
    return '$h:$m';
  }

  Widget _buildMedicationCard() {
    final order = widget.order;
    final colors = context.colors;
    return AppInset(
      padding: AppInsets.card,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Row 1: Drug Name, Generic Name, & Status/Schedule Badges
          LayoutBuilder(
            builder: (context, constraints) => Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        order.medicationName,
                        style: context.text.pageTitleCompact.copyWith(
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.3,
                        ),
                      ),
                      if (order.formulation != null) ...[
                        const SizedBox(height: AppSpacing.xxs),
                        Text(
                          order.formulation!,
                          style: context.text.pageSubtitle.copyWith(
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                      if (order.genericName != null &&
                          order.genericName!.trim().isNotEmpty &&
                          order.genericName!.toLowerCase() !=
                              order.medicationName.toLowerCase()) ...[
                        const SizedBox(height: AppSpacing.xxs),
                        Text(
                          '(${order.genericName})',
                          style: context.text.pageSubtitle.copyWith(
                            fontStyle: FontStyle.italic,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                // The badges take at most half the row, and wrap inside it,
                // so the drug name keeps room at a large text size.
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: constraints.maxWidth / 2,
                  ),
                  child: Wrap(
                    spacing: AppSpacing.xsPlus,
                    runSpacing: AppSpacing.xs,
                    alignment: WrapAlignment.end,
                    children: [
                      _buildScheduleBadge(order.scheduleType),
                      // A STAT dose's schedule already says so: it read
                      // "STAT (Immediate)" and "STAT" side by side.
                      if (order.priority != ActionPriority.routine &&
                          !(order.priority == ActionPriority.stat &&
                              order.scheduleType == MedicationScheduleType.stat))
                        _buildPriorityBadge(order.priority),
                      if (order.isOnHold)
                        AppBadge(
                          label: 'ON HOLD',
                          color: colors.warningStrong,
                          icon: LucideIcons.circlePause,
                          outlined: true,
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          if (order.indication != null &&
              order.indication!.trim().isNotEmpty) ...[
            const SizedBox(height: AppSpacing.sm),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  LucideIcons.stethoscope,
                  size: AppDimensions.iconXs,
                  color: colors.textMuted,
                ),
                const SizedBox(width: AppSpacing.xsPlus),
                Expanded(
                  child: Text(
                    'Indication: ${order.indication}',
                    style: context.text.bodySmall.copyWith(
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          ],

          const SizedBox(height: AppSpacing.mdPlus),
          Divider(height: 1, color: colors.border),
          const SizedBox(height: AppSpacing.mdPlus),

          // Row 2: Four Core Metric Tiles (Ordered Dose, Route, Frequency, Course)
          LayoutBuilder(
            builder: (context, constraints) {
              final tiles = [
                _buildMetricTile(
                  icon: LucideIcons.scale,
                  iconColor: colors.infoStrong,
                  label: 'Prescribed Dose',
                  value: '${order.dose} ${order.unit}',
                ),
                _buildMetricTile(
                  icon: LucideIcons.route,
                  iconColor: colors.successStrong,
                  label: 'Route',
                  value: order.route,
                ),
                _buildMetricTile(
                  icon: LucideIcons.repeat,
                  iconColor: AppPalette.violet600,
                  label: 'Frequency',
                  value: order.frequency,
                ),
                _buildMetricTile(
                  icon: LucideIcons.calendar,
                  iconColor: colors.warningStrong,
                  label: 'Course',
                  value: order.duration ?? 'Ongoing',
                ),
              ];

              // How wide a tile is at the user's text size decides how many
              // share a row: four, two, or one under a large text size.
              final factor = AppDimensions.textFactor(context);
              final itemWidth = (constraints.maxWidth - 24) / 4;
              if (itemWidth / factor < 115) {
                final halfWidth = (constraints.maxWidth - AppSpacing.sm) / 2;
                final tileWidth = halfWidth / factor < 115
                    ? constraints.maxWidth
                    : halfWidth;
                return Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.sm,
                  children: tiles
                      .map((t) => SizedBox(width: tileWidth, child: t))
                      .toList(),
                );
              }

              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (int i = 0; i < tiles.length; i++) ...[
                    if (i > 0) const SizedBox(width: AppSpacing.sm),
                    Expanded(child: tiles[i]),
                  ],
                ],
              );
            },
          ),

          // Row 3: Special Prescriber Instructions (if present)
          if (order.instructions != null &&
              order.instructions!.trim().isNotEmpty) ...[
            const SizedBox(height: AppSpacing.md),
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: AppSpacing.smPlus,
              ),
              decoration: BoxDecoration(
                color: AppColors.tint(colors.info),
                borderRadius: AppRadius.buttonAll,
                border: Border.all(color: AppColors.tintBorder(colors.info)),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    LucideIcons.info,
                    size: AppDimensions.iconSm,
                    color: colors.accent,
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    // Text.rich rather than RichText, so the user's text
                    // size applies.
                    child: Text.rich(
                      TextSpan(
                        children: [
                          const TextSpan(
                            text: 'Instructions: ',
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                          TextSpan(text: order.instructions),
                        ],
                      ),
                      style: context.text.bodySmall.copyWith(
                        color: colors.infoStrong,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],

          // Row 4: Scheduled Target Slot Info (if present)
          if (widget.slot != null) ...[
            const SizedBox(height: AppSpacing.md),
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: AppSpacing.sm,
              ),
              decoration: BoxDecoration(
                color: colors.card,
                borderRadius: AppRadius.buttonAll,
                border: Border.all(color: colors.borderStrong),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    LucideIcons.clock,
                    size: AppDimensions.iconSm,
                    color: colors.accent,
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Text(
                      'Scheduled Target: ${_formatTime(widget.slot!.scheduledTime)}  •  ${widget.slot!.shiftName} Shift',
                      style: context.text.bodySmall.copyWith(
                        fontWeight: FontWeight.w600,
                        color: colors.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildMetricTile({
    required IconData icon,
    required Color iconColor,
    required String label,
    required String value,
  }) {
    final colors = context.colors;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.smPlus,
        vertical: AppSpacing.sm,
      ),
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: AppRadius.buttonAll,
        border: Border.all(color: colors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(icon, size: AppDimensions.iconXs, color: iconColor),
              const SizedBox(width: AppSpacing.xs),
              Expanded(
                child: Text(
                  label.toUpperCase(),
                  style: context.text.overline,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          // A clinical value: it wraps, never truncates.
          Text(value, style: context.text.clinicalValue),
        ],
      ),
    );
  }

  Widget _buildScheduleBadge(MedicationScheduleType type) {
    final colors = context.colors;
    Color fg;
    IconData icon;
    switch (type) {
      case MedicationScheduleType.stat:
        fg = colors.dangerStrong;
        icon = LucideIcons.zap;
        break;
      case MedicationScheduleType.prn:
        fg = AppPalette.violet600;
        icon = LucideIcons.sparkles;
        break;
      case MedicationScheduleType.continuous:
        fg = colors.warningStrong;
        icon = LucideIcons.activity;
        break;
      case MedicationScheduleType.scheduled:
        fg = colors.infoStrong;
        icon = LucideIcons.calendarClock;
        break;
    }
    return AppBadge(
      label: type.displayName,
      color: fg,
      icon: icon,
      outlined: true,
    );
  }

  Widget _buildPriorityBadge(ActionPriority priority) {
    return AppBadge(
      label: priority.displayName.toUpperCase(),
      color: priority.color,
      icon: LucideIcons.alertTriangle,
      outlined: true,
    );
  }

  Widget _buildHoldWarningBanner({
    String? holdReason,
    String? holdInstructions,
    DateTime? heldAt,
    String? clinicianName,
  }) {
    final colors = context.colors;
    final hue = colors.warningStrong;
    return Container(
      margin: const EdgeInsets.only(bottom: AppSpacing.lg),
      padding: const EdgeInsets.all(AppSpacing.mdPlus),
      decoration: BoxDecoration(
        color: AppColors.tint(colors.warning),
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(color: colors.warning, width: 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AppIconTile(
                icon: LucideIcons.circlePause,
                color: hue,
                size: AppIconTileSize.medium,
              ),
              const SizedBox(width: AppSpacing.smPlus),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // The title and the time it was held share a line
                    // while they fit, and stack when they do not.
                    SizedBox(
                      width: double.infinity,
                      child: Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: AppSpacing.sm,
                        runSpacing: AppSpacing.xxs,
                        children: [
                          Text(
                            'MEDICATION ORDER IS ON HOLD',
                            style: context.text.cardTitle.copyWith(
                              color: hue,
                              letterSpacing: 0.3,
                            ),
                          ),
                          if (heldAt != null)
                            Text(
                              DateFormat('MMM dd, HH:mm').format(heldAt),
                              style: context.text.caption.copyWith(
                                color: hue,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (clinicianName != null && clinicianName.isNotEmpty) ...[
                      const SizedBox(height: AppSpacing.xxs),
                      Text(
                        'Authorized by: $clinicianName',
                        style: context.text.caption.copyWith(
                          color: hue,
                          fontStyle: FontStyle.italic,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.smPlus),
          Divider(height: 1, color: AppColors.tintBorder(colors.warning)),
          const SizedBox(height: AppSpacing.smPlus),

          // Hold Reason Box
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.smPlus,
              vertical: AppSpacing.sm,
            ),
            decoration: BoxDecoration(
              color: colors.card,
              borderRadius: AppRadius.badgeAll,
              border: Border.all(color: AppColors.tintBorder(colors.warning)),
            ),
            // The label and the reason wrap as one paragraph, so a large
            // text size cannot squeeze the reason into a sliver.
            child: Text.rich(
              TextSpan(
                children: [
                  const TextSpan(
                    text: 'Hold Reason: ',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  TextSpan(
                    text: (holdReason != null && holdReason.isNotEmpty)
                        ? holdReason
                        : 'Order placed on hold by clinician (no specific reason specified)',
                  ),
                ],
              ),
              style: context.text.bodySmall.copyWith(
                fontWeight: FontWeight.w600,
                color: hue,
              ),
            ),
          ),

          // Hold Instructions / Hold Until Box (if provided)
          if (holdInstructions != null && holdInstructions.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.sm),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.smPlus,
                vertical: AppSpacing.sm,
              ),
              decoration: BoxDecoration(
                color: AppColors.tint(colors.danger),
                borderRadius: AppRadius.badgeAll,
                border: Border.all(color: AppColors.tintBorder(colors.danger)),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    LucideIcons.fileText,
                    size: AppDimensions.iconXs,
                    color: colors.dangerStrong,
                  ),
                  const SizedBox(width: AppSpacing.xsPlus),
                  Expanded(
                    child: Text.rich(
                      TextSpan(
                        children: [
                          const TextSpan(
                            text: 'Hold Instructions: ',
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                          TextSpan(text: holdInstructions),
                        ],
                      ),
                      style: context.text.bodySmall.copyWith(
                        fontWeight: FontWeight.w600,
                        color: colors.dangerStrong,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],

          const SizedBox(height: AppSpacing.sm),
          Text(
            'Routine administrations are suspended per clinician order. Marking as Given requires a mandatory clinical override justification.',
            style: context.text.caption.copyWith(color: hue),
          ),
        ],
      ),
    );
  }
}
