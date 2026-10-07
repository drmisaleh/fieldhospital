import 'package:flutter/material.dart';

import 'witness_badge_check.dart';
import '../../../../data/models/staff_credentials.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../../data/models/clinical_action_models.dart';
import '../../../../data/models/drug_product.dart';
import '../../../../data/services/database_service.dart';
import '../../auth/controllers/auth_controller.dart';
import '../controllers/patient_controller.dart';
import 'package:icrc_fieldhospital/ui/design_system/design_system.dart';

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

enum AdminMode {
  given,
  notGiven,
}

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
        _actionsStream = Get.find<DatabaseService>()
            .getMedicationOrderActionsStream(widget.order.id);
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
    return Get.find<PatientController>().drugProducts.firstWhereOrNull((p) => p.id == id);
  }

  /// Whether this dose needs a witness. A controlled drug does, and without
  /// one the ward's stock is left holding a dose it no longer has.
  bool get _needsWitness =>
      _adminMode == AdminMode.given && (_product?.isControlled ?? false);

  @override
  void dispose() {
    _doseGivenController.dispose();
    _routeUsedController.dispose();
    _routeReasonController.dispose();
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
      _routeUsedController.text.trim().toLowerCase() != widget.order.route.trim().toLowerCase();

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
    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Container(
        constraints: const BoxConstraints(maxWidth: 640),
        width: MediaQuery.of(context).size.width * 0.95,
        padding: const EdgeInsets.all(24),
        child: SingleChildScrollView(
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Top Dialog Bar
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFFEFF6FF),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(
                        LucideIcons.clipboardCheck,
                        color: AppTheme.action,
                        size: 22,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Medication Administration Record (MAR)',
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          Text(
                            'Point-of-Care Nursing Documentation • Regimen v${widget.order.version}',
                            style: const TextStyle(
                              fontSize: 12,
                              color: Color(0xFF64748B),
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: const Icon(LucideIcons.x, size: 20),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
                const SizedBox(height: 16),

                // Prominent Medication Showcase Card
                _buildMedicationCard(),
                const SizedBox(height: 16),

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
                const Text(
                  'Administration Status *',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                ),
                const SizedBox(height: 8),
                Container(
                  decoration: BoxDecoration(
                    color: const Color(0xFFF1F5F9),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                  ),
                  padding: const EdgeInsets.all(4),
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
                          borderRadius: BorderRadius.circular(8),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 150),
                            padding: const EdgeInsets.symmetric(
                              vertical: 12,
                              horizontal: 8,
                            ),
                            decoration: BoxDecoration(
                              color: _adminMode == AdminMode.given
                                  ? const Color(0xFF059669)
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(8),
                              boxShadow: _adminMode == AdminMode.given
                                  ? [
                                      BoxShadow(
                                        color: Colors.black.withValues(
                                          alpha: 0.08,
                                        ),
                                        blurRadius: 4,
                                        offset: const Offset(0, 2),
                                      ),
                                    ]
                                  : null,
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  LucideIcons.circleCheck,
                                  size: 18,
                                  color: _adminMode == AdminMode.given
                                      ? Colors.white
                                      : const Color(0xFF475569),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  'Given',
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.bold,
                                    color: _adminMode == AdminMode.given
                                        ? Colors.white
                                        : const Color(0xFF334155),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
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
                                _selectedNotGivenCategory ??= NotGivenReasonCategory.held;
                              }
                            });
                          },
                          borderRadius: BorderRadius.circular(8),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 150),
                            padding: const EdgeInsets.symmetric(
                              vertical: 12,
                              horizontal: 8,
                            ),
                            decoration: BoxDecoration(
                              color: _adminMode == AdminMode.notGiven
                                  ? const Color(0xFFDC2626)
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(8),
                              boxShadow: _adminMode == AdminMode.notGiven
                                  ? [
                                      BoxShadow(
                                        color: Colors.black.withValues(
                                          alpha: 0.08,
                                        ),
                                        blurRadius: 4,
                                        offset: const Offset(0, 2),
                                      ),
                                    ]
                                  : null,
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  LucideIcons.circleSlash,
                                  size: 18,
                                  color: _adminMode == AdminMode.notGiven
                                      ? Colors.white
                                      : const Color(0xFF475569),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  'Not Given',
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.bold,
                                    color: _adminMode == AdminMode.notGiven
                                        ? Colors.white
                                        : const Color(0xFF334155),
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

                const SizedBox(height: 16),

                // ==================== NOT GIVEN FLOW ====================
                if (_adminMode == AdminMode.notGiven) ...[
                  const Text(
                    'Reason Not Given *',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'Select the primary clinical or operational reason why this dose was not administered:',
                    style: TextStyle(fontSize: 11, color: Color(0xFF64748B)),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: NotGivenReasonCategory.values.map((cat) {
                      final isSel = _selectedNotGivenCategory == cat;
                      MaterialColor color;
                      IconData icon;
                      switch (cat) {
                        case NotGivenReasonCategory.held:
                          color = Colors.amber;
                          icon = LucideIcons.pauseCircle;
                          break;
                        case NotGivenReasonCategory.refused:
                          color = Colors.red;
                          icon = LucideIcons.userX;
                          break;
                        case NotGivenReasonCategory.notAvailable:
                          color = Colors.orange;
                          icon = LucideIcons.packageX;
                          break;
                        case NotGivenReasonCategory.outOfBed:
                          color = Colors.blue;
                          icon = LucideIcons.bed;
                          break;
                        case NotGivenReasonCategory.others:
                          color = Colors.purple;
                          icon = LucideIcons.helpCircle;
                          break;
                      }

                      return ChoiceChip(
                        selected: isSel,
                        avatar: Icon(
                          icon,
                          size: 16,
                          color: isSel ? Colors.white : color.shade700,
                        ),
                        label: Text(
                          cat.label,
                          style: TextStyle(
                            color: isSel ? Colors.white : color.shade900,
                            fontWeight: isSel
                                ? FontWeight.bold
                                : FontWeight.normal,
                          ),
                        ),
                        color: AppChip.fill(context, selected: color.shade700, unselected: color.shade50),
                        side: BorderSide(
                          color: isSel ? color.shade700 : color.shade200,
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
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: _getQuickChipsForNotGiven(
                        _selectedNotGivenCategory!,
                      ).map((preset) {
                        return ActionChip(
                          backgroundColor: Colors.grey.shade50,
                          label: Text(
                            preset,
                            style: const TextStyle(fontSize: 11),
                          ),
                          onPressed: () {
                            setState(() {
                              _reasonNotGivenController.text = preset;
                            });
                          },
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 10),
                    TextFormField(
                      controller: _reasonNotGivenController,
                      decoration: InputDecoration(
                        labelText:
                            'Specific Reason Detail (${_selectedNotGivenCategory!.label}) *',
                        hintText:
                            'e.g. Systolic BP < 90 mmHg, withholding dose',
                        border: const OutlineInputBorder(),
                        filled: true,
                        fillColor: Colors.white,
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
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFEF2F2),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFFEF4444)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: const [
                              Icon(
                                LucideIcons.shieldAlert,
                                size: 18,
                                color: Color(0xFFDC2626),
                              ),
                              SizedBox(width: 8),
                              Text(
                                'Clinical Override Required for Held Order',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 13,
                                  color: Color(0xFF991B1B),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          const Text(
                            'You are administering a medication that is currently ON HOLD. Provide a mandatory clinical justification for the audit trail:',
                            style: TextStyle(
                              fontSize: 12,
                              color: Color(0xFF7F1D1D),
                            ),
                          ),
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children:
                                [
                                  'Attending Verbal Order',
                                  'Emergency Breakthrough Dose',
                                  'Authorized Pre-Resume Dose',
                                  'Patient Condition Stabilized',
                                ].map((chipReason) {
                                  return ActionChip(
                                    backgroundColor: Colors.white,
                                    side: const BorderSide(
                                      color: Color(0xFFFCA5A5),
                                    ),
                                    label: Text(
                                      chipReason,
                                      style: const TextStyle(
                                        fontSize: 11,
                                        color: Color(0xFF991B1B),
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
                          const SizedBox(height: 10),
                          TextFormField(
                            controller: _holdOverrideReasonController,
                            decoration: const InputDecoration(
                              labelText:
                                  'Override Reason & Authorizing Clinician *',
                              hintText:
                                  'e.g. Verbal order by Dr. Smith for breakthrough pain',
                              border: OutlineInputBorder(),
                              filled: true,
                              fillColor: Colors.white,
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
                    const SizedBox(height: 14),
                  ],

                  // Delayed Dose Notice & Reason (if delayed > 1 hour or manual)
                  if (_isDelayedDose) ...[
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFAF5FF),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFFC084FC)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Icon(
                                LucideIcons.clockAlert,
                                size: 16,
                                color: Color(0xFF7E22CE),
                              ),
                              const SizedBox(width: 8),
                              const Expanded(
                                child: Text(
                                  'Delayed Administration (> 1 Hour After Scheduled Time)',
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 12,
                                    color: Color(0xFF6B21A8),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          if (widget.slot?.scheduledTime != null &&
                              _delayDuration != null &&
                              _delayDuration!.inMinutes > 0) ...[
                            const SizedBox(height: 4),
                            Text(
                              'Scheduled: ${_formatTime(widget.slot!.scheduledTime)} • Actual: ${_formatTime(_actualTime)} (${_delayDuration!.inHours > 0 ? '${_delayDuration!.inHours}h ' : ''}${_delayDuration!.inMinutes % 60}m late)',
                              style: const TextStyle(
                                fontSize: 11,
                                color: Color(0xFF7E22CE),
                              ),
                            ),
                          ],
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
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
                                    backgroundColor: Colors.white,
                                    label: Text(
                                      chip,
                                      style: const TextStyle(fontSize: 10),
                                    ),
                                    onPressed: () {
                                      setState(() {
                                        _delayReasonController.text = chip;
                                      });
                                    },
                                  );
                                }).toList(),
                          ),
                          const SizedBox(height: 8),
                          TextFormField(
                            controller: _delayReasonController,
                            decoration: const InputDecoration(
                              labelText:
                                  'Reason for Delayed Administration *',
                              hintText:
                                  'e.g. Patient was in CT scan until 15:30',
                              border: OutlineInputBorder(),
                              filled: true,
                              fillColor: Colors.white,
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
                    const SizedBox(height: 14),
                  ],

                  // Dose Given & Route Used
                  Row(
                    children: [
                      Expanded(
                        child: TextFormField(
                          controller: _doseGivenController,
                          decoration: InputDecoration(
                            labelText:
                                'Dose Given (${widget.order.unit}) *',
                            border: const OutlineInputBorder(),
                            suffixText: widget.order.unit,
                          ),
                          keyboardType:
                              const TextInputType.numberWithOptions(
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
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextFormField(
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
                    ],
                  ),

                  // A route other than the one ordered says why.
                  if (_routeDiffers) ...[
                    const SizedBox(height: 8),
                    TextFormField(
                      key: const Key('administer-route-reason'),
                      controller: _routeReasonController,
                      decoration: InputDecoration(
                        labelText: 'Why ${_routeUsedController.text.trim()}, not ${widget.order.route}? *',
                        border: const OutlineInputBorder(),
                        isDense: true,
                      ),
                      validator: (v) => _routeDiffers && (v == null || v.trim().isEmpty)
                          ? 'Say why the route differs from the order'
                          : null,
                    ),
                  ],

                  // Manual Toggles for Partial / Delayed
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      FilterChip(
                        label: Text(
                          _isPartialDose
                              ? 'Partial Dose (Flagged)'
                              : 'Flag Partial Dose',
                          style: TextStyle(
                            fontSize: 11,
                            color: _isPartialDose
                                ? const Color(0xFF92400E)
                                : Colors.black87,
                            fontWeight: _isPartialDose
                                ? FontWeight.bold
                                : FontWeight.normal,
                          ),
                        ),
                        selected: _isPartialDose,
                        color: AppChip.fill(context, selected: const Color(0xFFFEF3C7)),
                        onSelected: (val) {
                          setState(() {
                            _manualPartial = val;
                          });
                        },
                      ),
                      const SizedBox(width: 8),
                      FilterChip(
                        label: Text(
                          _isDelayedDose
                              ? 'Delayed Dose (Flagged)'
                              : 'Flag Delayed Dose',
                          style: TextStyle(
                            fontSize: 11,
                            color: _isDelayedDose
                                ? const Color(0xFF6B21A8)
                                : Colors.black87,
                            fontWeight: _isDelayedDose
                                ? FontWeight.bold
                                : FontWeight.normal,
                          ),
                        ),
                        selected: _isDelayedDose,
                        color: AppChip.fill(context, selected: const Color(0xFFF3E8FF)),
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
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFFBEB),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFFFBBF24)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: const [
                              Icon(
                                LucideIcons.alertTriangle,
                                size: 16,
                                color: Color(0xFFD97706),
                              ),
                              SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'Partial Dose Detected',
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 12,
                                    color: Color(0xFF92400E),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Administering ${_doseGivenController.text.trim().isEmpty ? "?" : _doseGivenController.text.trim()} ${widget.order.unit} out of prescribed ${widget.order.dose} ${widget.order.unit}.',
                            style: const TextStyle(
                              fontSize: 11,
                              color: Color(0xFF92400E),
                            ),
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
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
                                    backgroundColor: Colors.white,
                                    label: Text(
                                      chip,
                                      style: const TextStyle(fontSize: 10),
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
                          const SizedBox(height: 8),
                          TextFormField(
                            controller: _partialDoseReasonController,
                            decoration: const InputDecoration(
                              labelText: 'Reason for Partial Dose *',
                              hintText:
                                  'e.g. Infusion stopped early due to discomfort',
                              border: OutlineInputBorder(),
                              filled: true,
                              fillColor: Colors.white,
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

                const SizedBox(height: 14),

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
                          final picked = DateTime(day.year, day.month, day.day, time.hour, time.minute);
                          setState(() {
                            if (picked.isAfter(DateTime.now())) {
                              _formError = 'A dose is charted at the time it was given, which cannot be later than now.';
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
                            prefixIcon:
                                const Icon(LucideIcons.clock, size: 18),
                          ),
                          child: Text(DateUtils.isSameDay(_actualTime, DateTime.now())
                              ? _formatTime(_actualTime)
                              : '${_actualTime.day}/${_actualTime.month} ${_formatTime(_actualTime)}'),
                        ),
                      ),

                const SizedBox(height: 14),

                // The witness: their badge and PIN, here, with nobody
                // signed out. A controlled drug cannot be charted without.
                WitnessBadgeCheck(
                  key: const Key('administer-witness'),
                  orderId: widget.order.id,
                  required: _needsWitness,
                  label: _needsWitness ? 'Witness (controlled drug)' : 'Witness (optional)',
                  onChanged: (w) => setState(() {
                    _witness = w;
                    if (w != null) _witnessMissing = false;
                  }),
                ),
                if (_witnessMissing && _needsWitness)
                  Padding(
                    padding: const EdgeInsets.only(top: AppSpacing.xs),
                    child: Text(
                      'A controlled drug needs a witness: ask them to scan their badge and enter their PIN.',
                      key: const Key('administer-witness-missing'),
                      style: context.text.bodySmall.copyWith(color: context.colors.danger),
                    ),
                  ),

                const SizedBox(height: 14),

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

                const SizedBox(height: 20),

                // Notice: Immutable record
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Colors.blue.shade50,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Row(
                    children: [
                      Icon(LucideIcons.lock, size: 16, color: Colors.blue),
                      SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Audit Notice: Administration events create immutable MAR records.',
                          style: TextStyle(fontSize: 12, color: Colors.blue),
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 20),

                if (_formError != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                    child: Text(
                      _formError!,
                      key: const Key('administer-form-error'),
                      style: context.text.bodySmall.copyWith(color: context.colors.danger),
                    ),
                  ),

                // Action buttons
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('Cancel'),
                    ),
                    const SizedBox(width: 12),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: _adminMode == AdminMode.given
                            ? const Color(0xFF059669)
                            : const Color(0xFFDC2626),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 12,
                        ),
                      ),
                      icon: const Icon(LucideIcons.save, size: 18),
                      label: Text(
                        _adminMode == AdminMode.given
                            ? 'Finalize Administration'
                            : 'Finalize Not Given',
                      ),
                      onPressed: _saving ? null : () async {
                        if (_needsWitness && _witness == null) {
                          setState(() => _witnessMissing = true);
                          return;
                        }
                        if (_formKey.currentState!.validate()) {
                          final authCtrl = Get.isRegistered<AuthController>()
                              ? Get.find<AuthController>()
                              : null;
                          final effectiveAdministeredById =
                              _administeredById ?? authCtrl?.user.value?.uid;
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
                              finalStatus = AdministrationStatus.delayed;
                              final delayReason =
                                  _delayReasonController.text.trim();
                              if (delayReason.isNotEmpty) {
                                notesList.add(
                                  'Delayed Dose Reason: $delayReason',
                                );
                              }
                            } else {
                              finalStatus = AdministrationStatus.given;
                            }
                            finalDose = _doseGivenController.text.trim();
                            if (_routeDiffers) {
                              notesList.add(
                                'Route ${_routeUsedController.text.trim()} instead of ${widget.order.route}: '
                                '${_routeReasonController.text.trim()}',
                              );
                            }
                            if (_isPartialDose) {
                              final partialReason =
                                  _partialDoseReasonController.text.trim();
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
                            finalReasonNotGiven = '${cat.label}: $reasonDetail';
                          }

                          if (_actualTime.isAfter(DateTime.now().add(const Duration(minutes: 1)))) {
                            setState(() => _formError =
                                'A dose is charted at the time it was given, which cannot be later than now.');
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
                                    onPressed: () => Navigator.of(ctx).pop(false),
                                    child: const Text('Correct the dose'),
                                  ),
                                  FilledButton(
                                    key: const Key('overdose-confirm'),
                                    onPressed: () => Navigator.of(ctx).pop(true),
                                    child: const Text('It was given'),
                                  ),
                                ],
                              ),
                            );
                            if (more != true || !context.mounted) return;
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
                            actualTime: _actualTime,
                            reasonNotGiven: finalReasonNotGiven,
                            notes: notesList.isNotEmpty
                                ? notesList.join(' • ')
                                : null,
                            overrideHold: isHoldOverride,
                            overrideReason: isHoldOverride
                                ? _holdOverrideReasonController.text.trim()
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
              ],
            ),
          ),
        ),
      ),
    );
  }

  String _formatTime(DateTime dt) {
    final h = dt.hour.toString().padLeft(2, '0');
    final m = dt.minute.toString().padLeft(2, '0');
    return '$h:$m';
  }

  Widget _buildMedicationCard() {
    final order = widget.order;
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Row 1: Drug Name, Generic Name, & Status/Schedule Badges
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      order.medicationName,
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF0F172A),
                        letterSpacing: -0.3,
                      ),
                    ),
                    if (order.formulation != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        order.formulation!,
                        style: const TextStyle(
                          fontSize: 13,
                          color: Color(0xFF64748B),
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                    if (order.genericName != null &&
                        order.genericName!.trim().isNotEmpty &&
                        order.genericName!.toLowerCase() !=
                            order.medicationName.toLowerCase()) ...[
                      const SizedBox(height: 2),
                      Text(
                        '(${order.genericName})',
                        style: const TextStyle(
                          fontSize: 13,
                          fontStyle: FontStyle.italic,
                          color: Color(0xFF64748B),
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                alignment: WrapAlignment.end,
                children: [
                  _buildScheduleBadge(order.scheduleType),
                  if (order.priority != ActionPriority.routine)
                    _buildPriorityBadge(order.priority),
                  if (order.isOnHold)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFEF3C7),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: const Color(0xFFF59E0B)),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            LucideIcons.circlePause,
                            size: 12,
                            color: Color(0xFFD97706),
                          ),
                          SizedBox(width: 4),
                          Text(
                            'ON HOLD',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              color: Color(0xFFB45309),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ],
          ),

          if (order.indication != null &&
              order.indication!.trim().isNotEmpty) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                const Icon(
                  LucideIcons.stethoscope,
                  size: 14,
                  color: Color(0xFF64748B),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Indication: ${order.indication}',
                    style: const TextStyle(
                      fontSize: 12,
                      color: Color(0xFF475569),
                      fontWeight: FontWeight.w500,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ],

          const SizedBox(height: 14),
          const Divider(height: 1, color: Color(0xFFE2E8F0)),
          const SizedBox(height: 14),

          // Row 2: Four Core Metric Tiles (Ordered Dose, Route, Frequency, Course)
          LayoutBuilder(
            builder: (context, constraints) {
              final tiles = [
                _buildMetricTile(
                  icon: LucideIcons.scale,
                  iconColor: const Color(0xFF2563EB),
                  label: 'Prescribed Dose',
                  value: '${order.dose} ${order.unit}',
                ),
                _buildMetricTile(
                  icon: LucideIcons.route,
                  iconColor: const Color(0xFF059669),
                  label: 'Route',
                  value: order.route,
                ),
                _buildMetricTile(
                  icon: LucideIcons.repeat,
                  iconColor: const Color(0xFF7C3AED),
                  label: 'Frequency',
                  value: order.frequency,
                ),
                _buildMetricTile(
                  icon: LucideIcons.calendar,
                  iconColor: const Color(0xFFD97706),
                  label: 'Course',
                  value: order.duration ?? 'Ongoing',
                ),
              ];

              final itemWidth = (constraints.maxWidth - 24) / 4;
              if (itemWidth < 115) {
                return Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: tiles
                      .map(
                        (t) => SizedBox(
                          width: (constraints.maxWidth - 8) / 2,
                          child: t,
                        ),
                      )
                      .toList(),
                );
              }

              return Row(
                children: [
                  for (int i = 0; i < tiles.length; i++) ...[
                    if (i > 0) const SizedBox(width: 8),
                    Expanded(child: tiles[i]),
                  ],
                ],
              );
            },
          ),

          // Row 3: Special Prescriber Instructions (if present)
          if (order.instructions != null &&
              order.instructions!.trim().isNotEmpty) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: const Color(0xFFEFF6FF),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFFBFDBFE)),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(
                    LucideIcons.info,
                    size: 16,
                    color: AppTheme.action,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: RichText(
                      text: TextSpan(
                        style: const TextStyle(
                          fontSize: 12,
                          color: Color(0xFF1E3A8A),
                        ),
                        children: [
                          const TextSpan(
                            text: 'Instructions: ',
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                          TextSpan(text: order.instructions),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],

          // Row 4: Scheduled Target Slot Info (if present)
          if (widget.slot != null) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFFCBD5E1)),
              ),
              child: Row(
                children: [
                  const Icon(
                    LucideIcons.clock,
                    size: 16,
                    color: AppTheme.action,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Scheduled Target: ${_formatTime(widget.slot!.scheduledTime)}  •  ${widget.slot!.shiftName} Shift',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF1E293B),
                      ),
                      overflow: TextOverflow.ellipsis,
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
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(icon, size: 13, color: iconColor),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  label.toUpperCase(),
                  style: const TextStyle(
                    fontSize: 9,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF64748B),
                    letterSpacing: 0.5,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            value,
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.bold,
              color: Color(0xFF0F172A),
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }

  Widget _buildScheduleBadge(MedicationScheduleType type) {
    Color bg;
    Color fg;
    IconData icon;
    switch (type) {
      case MedicationScheduleType.stat:
        bg = const Color(0xFFFEE2E2);
        fg = const Color(0xFFDC2626);
        icon = LucideIcons.zap;
        break;
      case MedicationScheduleType.prn:
        bg = const Color(0xFFF3E8FF);
        fg = const Color(0xFF7E22CE);
        icon = LucideIcons.sparkles;
        break;
      case MedicationScheduleType.continuous:
        bg = const Color(0xFFFEF3C7);
        fg = const Color(0xFFD97706);
        icon = LucideIcons.activity;
        break;
      case MedicationScheduleType.scheduled:
        bg = const Color(0xFFDBEAFE);
        fg = const Color(0xFF1D4ED8);
        icon = LucideIcons.calendarClock;
        break;
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: fg.withValues(alpha: 0.3)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: fg),
          const SizedBox(width: 4),
          Text(
            type.displayName,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: fg,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPriorityBadge(ActionPriority priority) {
    final color = priority.color;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(LucideIcons.alertTriangle, size: 12, color: color),
          const SizedBox(width: 4),
          Text(
            priority.displayName.toUpperCase(),
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHoldWarningBanner({
    String? holdReason,
    String? holdInstructions,
    DateTime? heldAt,
    String? clinicianName,
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFFFFBEB),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFF59E0B), width: 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: const Color(0xFFFEF3C7),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: const Icon(
                  LucideIcons.circlePause,
                  color: Color(0xFFD97706),
                  size: 20,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Text(
                          'MEDICATION ORDER IS ON HOLD',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 13,
                            color: Color(0xFF92400E),
                            letterSpacing: 0.3,
                          ),
                        ),
                        const Spacer(),
                        if (heldAt != null)
                          Text(
                            DateFormat('MMM dd, HH:mm').format(heldAt),
                            style: const TextStyle(
                              fontSize: 11,
                              color: Color(0xFFB45309),
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                      ],
                    ),
                    if (clinicianName != null && clinicianName.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        'Authorized by: $clinicianName',
                        style: const TextStyle(
                          fontSize: 11,
                          color: Color(0xFFB45309),
                          fontStyle: FontStyle.italic,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          const Divider(height: 1, color: Color(0xFFFDE68A)),
          const SizedBox(height: 10),

          // Hold Reason Box
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: const Color(0xFFFCD34D)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Hold Reason: ',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 12,
                    color: Color(0xFF92400E),
                  ),
                ),
                Expanded(
                  child: Text(
                    (holdReason != null && holdReason.isNotEmpty)
                        ? holdReason
                        : 'Order placed on hold by clinician (no specific reason specified)',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF78350F),
                    ),
                  ),
                ),
              ],
            ),
          ),

          // Hold Instructions / Hold Until Box (if provided)
          if (holdInstructions != null && holdInstructions.isNotEmpty) ...[
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: const Color(0xFFFEF2F2),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: const Color(0xFFFECACA)),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(
                    LucideIcons.fileText,
                    size: 14,
                    color: Color(0xFFDC2626),
                  ),
                  const SizedBox(width: 6),
                  const Text(
                    'Hold Instructions: ',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 12,
                      color: Color(0xFF991B1B),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      holdInstructions,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF7F1D1D),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],

          const SizedBox(height: 8),
          const Text(
            'Routine administrations are suspended per clinician order. Marking as Given requires a mandatory clinical override justification.',
            style: TextStyle(fontSize: 11, color: Color(0xFFB45309)),
          ),
        ],
      ),
    );
  }
}
