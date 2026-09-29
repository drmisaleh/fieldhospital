import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../../data/models/fluid_calculators.dart';
import '../../../../data/models/fluid_therapy.dart';
import '../../../../data/models/medication_models.dart';
import '../../../../data/models/user_profile.dart';
import '../../auth/controllers/auth_controller.dart';
import '../../../../app/theme/app_theme.dart';

enum InfusionActionMode {
  start,
  titrate,
  changeBag,
  pause,
  resume,
  stop,
}

class InfusionActionDialog extends StatefulWidget {
  final MedicationOrder order;
  final InfusionActionMode initialMode;
  final Function({
    required InfusionActionMode mode,
    required String rate,
    String? administeredBy,
    String? administeredById,
    String? witness,
    String? witnessId,
    String? lineSite,
    String? pumpChannel,
    String? rationale,
    String? vitalTrigger,
    double? bagVolumeMl,
    String? fluidLot,
    DateTime? actionTime,
    String? notes,
  }) onActionCompleted;

  const InfusionActionDialog({
    super.key,
    required this.order,
    this.initialMode = InfusionActionMode.titrate,
    required this.onActionCompleted,
  });

  @override
  State<InfusionActionDialog> createState() => _InfusionActionDialogState();
}

class _InfusionActionDialogState extends State<InfusionActionDialog> {
  final _formKey = GlobalKey<FormState>();

  late InfusionActionMode _currentMode;
  late TextEditingController _rateController;

  /// Set when a burn order's rate was recomputed for a start now.
  String? _burnRateNote;

  static String _fmtRate(double v) =>
      v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(1);
  String? _administeredById;
  String? _selectedWitnessId;
  late TextEditingController _lineSiteController;
  late TextEditingController _pumpChannelController;
  late TextEditingController _rationaleController;
  late TextEditingController _vitalTriggerController;
  late TextEditingController _bagVolumeController;
  late TextEditingController _fluidLotController;
  late TextEditingController _notesController;

  DateTime _actionTime = DateTime.now();

  static const List<String> _commonLineSites = [
    'Peripheral IV — Left Forearm',
    'Peripheral IV — Right Forearm',
    'Peripheral IV — Left Hand',
    'Peripheral IV — Right Hand',
    'Central Venous Catheter (CVC) — Right IJ',
    'Central Venous Catheter (CVC) — Subclavian',
    'Peripherally Inserted Central Catheter (PICC)',
    'Femoral Line',
  ];

  static const List<String> _commonPumpChannels = [
    'Channel A (Main)',
    'Channel B',
    'Channel C',
    'Syringe Pump 1',
    'Syringe Pump 2',
    'Gravity Drip (Controlled)',
  ];

  static const List<String> _commonTitrationReasons = [
    'MAP / Blood Pressure Target adjustment',
    'Blood Glucose protocol adjustment',
    'Sedation level / RASS target titration',
    'Anticoagulation / PTT target adjustment',
    'Analgesia / Pain score titration',
    'Routine weaning trial',
  ];

  @override
  void initState() {
    super.initState();
    _currentMode = widget.initialMode;

    final currentRateStr = widget.order.currentInfusionRate ??
        widget.order.infusionRate ??
        widget.order.schedule.infusionRate ??
        '';

    // Strip out letters for the number field if needed
    var rawRateNum = currentRateStr.split(' ').first;

    // A burn order's rate was worked out when it was prescribed, from the
    // time since the burn at that moment. Started hours later, the same
    // first-phase volume has to go in over less time, so the rate is worked
    // out again for a start now and the nurse confirms it.
    final profile = widget.order.fluidProfile;
    if ((_currentMode == InfusionActionMode.start || _currentMode == InfusionActionMode.resume) &&
        profile?.purpose == FluidPurpose.burnResuscitation &&
        profile?.burnTime != null &&
        profile?.tbsaPercent != null &&
        profile?.weightKgUsed != null) {
      final now = DateTime.now();
      final burn = FluidCalc.parkland(
        weightKg: profile!.weightKgUsed!,
        tbsaPercent: profile.tbsaPercent!,
        burnTime: profile.burnTime!,
        asOf: now,
        givenMl: (profile.burnFluidGivenMl ?? 0) +
            (widget.order.infusionState?.totalVolumeInfusedMl ?? 0),
      );
      final rate = burn.currentRateMlPerHr;
      if (rate != null && rate > 0) {
        final recomputed = _fmtRate(rate);
        if (recomputed != rawRateNum) {
          _burnRateNote = 'Parkland, for a start now: $recomputed mL/hr. '
              'The order was written at ${rawRateNum.isEmpty ? 'no rate' : '$rawRateNum mL/hr'} '
              'for an earlier start. Confirm the rate before starting.';
        }
        rawRateNum = recomputed;
      }
    }

    _rateController = TextEditingController(text: rawRateNum);
    final currentUser = Get.isRegistered<AuthController>() ? Get.find<AuthController>().user.value : null;
    _administeredById = currentUser?.uid;
    _lineSiteController = TextEditingController(text: _commonLineSites.first);
    _pumpChannelController = TextEditingController(text: _commonPumpChannels.first);
    _rationaleController = TextEditingController(text: _commonTitrationReasons.first);
    _vitalTriggerController = TextEditingController();
    // The order's own volume when it is dosed in mL, else its carrier bag's.
    final orderVolume = widget.order.unit.trim().toLowerCase() == 'ml'
        ? double.tryParse(widget.order.dose.trim())
        : null;
    final carrierVolume = RegExp(r'^\s*(\d+)\s*ml\b', caseSensitive: false)
        .firstMatch(widget.order.carrierFluid ?? '')
        ?.group(1);
    _bagVolumeController = TextEditingController(
      text: orderVolume != null
          ? (orderVolume == orderVolume.roundToDouble()
              ? orderVolume.toInt().toString()
              : orderVolume.toString())
          : (carrierVolume ?? '500'),
    );
    _fluidLotController = TextEditingController();
    _notesController = TextEditingController();
  }

  @override
  void dispose() {
    _rateController.dispose();
    _lineSiteController.dispose();
    _pumpChannelController.dispose();
    _rationaleController.dispose();
    _vitalTriggerController.dispose();
    _bagVolumeController.dispose();
    _fluidLotController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final order = widget.order;
    final dosingUnit = order.dosingUnit ?? order.schedule.dosingUnit ?? 'mL/hr';
    final targetGoal = order.titrationTarget ?? order.schedule.titrationTarget;

    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Container(
        width: 680,
        constraints: const BoxConstraints(maxHeight: 750),
        padding: const EdgeInsets.all(24),
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: _getModeColor(_currentMode).withAlpha(30),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(_getModeIcon(_currentMode), color: _getModeColor(_currentMode), size: 24),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Continuous Infusion MAR Workflow',
                          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                        ),
                        Text(
                          '${order.medicationName} • ${order.dose} ${order.unit}${order.carrierFluid != null ? ' in ${order.carrierFluid}' : ''}',
                          style: TextStyle(fontSize: 13, color: Colors.grey.shade700, fontWeight: FontWeight.w500),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(LucideIcons.x),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 14),

              // Action Mode Tabs / Selector
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    _buildModeChip(InfusionActionMode.start, 'Start Infusion', LucideIcons.play),
                    const SizedBox(width: 6),
                    _buildModeChip(InfusionActionMode.titrate, 'Titrate Rate', LucideIcons.sliders),
                    const SizedBox(width: 6),
                    _buildModeChip(InfusionActionMode.changeBag, 'Change Bag', LucideIcons.refreshCw),
                    const SizedBox(width: 6),
                    _buildModeChip(InfusionActionMode.pause, 'Pause / Hold', LucideIcons.pause),
                    const SizedBox(width: 6),
                    _buildModeChip(InfusionActionMode.resume, 'Resume', LucideIcons.playCircle),
                    const SizedBox(width: 6),
                    _buildModeChip(InfusionActionMode.stop, 'Stop / Wean', LucideIcons.square),
                  ],
                ),
              ),

              const SizedBox(height: 12),
              const Divider(),
              const SizedBox(height: 8),

              // Scrollable Action Fields
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Target/guardrail banner — shown whenever either a
                      // titration target OR rate guardrails are prescribed,
                      // not only when a target is set (guardrails must
                      // always be visible; they're enforced on submit
                      // regardless of whether this banner is shown).
                      if ((targetGoal != null && targetGoal.isNotEmpty) || order.minInfusionRate != null) ...[
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          margin: const EdgeInsets.only(bottom: 12),
                          decoration: BoxDecoration(
                            color: const Color(0xFFEFF6FF),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: const Color(0xFFBFDBFE)),
                          ),
                          child: Row(
                            children: [
                              const Icon(LucideIcons.target, size: 16, color: AppTheme.action),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  [
                                    if (targetGoal != null && targetGoal.isNotEmpty) 'Prescribed Target Goal: $targetGoal',
                                    if (order.minInfusionRate != null) 'Rate Limits: ${order.minInfusionRate} – ${order.maxInfusionRate}',
                                  ].join(' • '),
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: Color(0xFF1E40AF),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],

                      // Action-Specific Body
                      if (_currentMode == InfusionActionMode.start) ...[
                        _buildStartFields(dosingUnit),
                      ] else if (_currentMode == InfusionActionMode.titrate) ...[
                        _buildTitrateFields(dosingUnit),
                      ] else if (_currentMode == InfusionActionMode.changeBag) ...[
                        _buildChangeBagFields(),
                      ] else if (_currentMode == InfusionActionMode.pause) ...[
                        _buildPauseFields(),
                      ] else if (_currentMode == InfusionActionMode.resume) ...[
                        _buildResumeFields(dosingUnit),
                      ] else if (_currentMode == InfusionActionMode.stop) ...[
                        _buildStopFields(),
                      ],

                      // Witness Dropdown Sign-Off
                      Builder(
                        builder: (context) {
                          final authCtrl = Get.isRegistered<AuthController>() ? Get.find<AuthController>() : null;
                          // Typed explicitly: an untyped [] fallback made this
                          // List<dynamic>, and displayName is a String extension,
                          // which the compiler cannot resolve on a dynamic receiver.
                          // The call below then failed at runtime instead of here.
                          final List<UserProfile> users =
                              authCtrl?.userCache.values.toList() ?? <UserProfile>[];
                          users.sort((a, b) => a.name.compareTo(b.name));

                          return DropdownButtonFormField<String?>(
                            value: _selectedWitnessId,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              labelText: 'Dual-Nurse Witness / Co-Signer',
                              prefixIcon: Icon(LucideIcons.shieldCheck, size: 16, color: Color(0xFF059669)),
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                            items: [
                              const DropdownMenuItem<String?>(
                                value: null,
                                child: Text('None / No Co-Signer', overflow: TextOverflow.ellipsis),
                              ),
                              ...users.map(
                                (u) => DropdownMenuItem<String?>(
                                  value: u.uid,
                                  child: Text(
                                    '${u.name} (${u.role.displayName})',
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ),
                            ],
                            onChanged: (val) {
                              setState(() {
                                _selectedWitnessId = val;
                              });
                            },
                          );
                        },
                      ),
                      const SizedBox(height: 12),

                      // Clinical Notes
                      TextFormField(
                        controller: _notesController,
                        maxLines: 2,
                        decoration: const InputDecoration(
                          labelText: 'Bedside Nursing Notes / Observations',
                          hintText: 'e.g. Infusion running smoothly, site soft and non-tender, patient stable',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              const SizedBox(height: 16),
              const Divider(),
              const SizedBox(height: 8),

              // Action Buttons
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
                      backgroundColor: _getModeColor(_currentMode),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                    ),
                    icon: Icon(_getModeIcon(_currentMode), size: 16),
                    label: Text(
                      _getSubmitButtonText(_currentMode),
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    onPressed: () => _submitAction(),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildModeChip(InfusionActionMode mode, String label, IconData icon) {
    final isSel = _currentMode == mode;
    final color = _getModeColor(mode);

    return ChoiceChip(
      selected: isSel,
      label: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: isSel ? Colors.white : color),
          const SizedBox(width: 6),
          Text(label, style: TextStyle(fontSize: 12, fontWeight: isSel ? FontWeight.bold : FontWeight.normal)),
        ],
      ),
      selectedColor: color,
      backgroundColor: color.withAlpha(20),
      labelStyle: TextStyle(color: isSel ? Colors.white : color),
      onSelected: (sel) {
        if (sel) setState(() => _currentMode = mode);
      },
    );
  }

  Widget _buildStartFields(String dosingUnit) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_burnRateNote != null) ...[
          Container(
            key: const Key('burn-rate-note'),
            padding: const EdgeInsets.all(8),
            margin: const EdgeInsets.only(bottom: 10),
            decoration: BoxDecoration(
              color: const Color(0xFFFFFBEB),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: const Color(0xFFFCD34D)),
            ),
            child: Row(
              children: [
                const Icon(LucideIcons.flame, size: 16, color: Color(0xFFB45309)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(_burnRateNote!, style: const TextStyle(fontSize: 12, color: Color(0xFF92400E))),
                ),
              ],
            ),
          ),
        ],
        Row(
          children: [
            Expanded(
              child: TextFormField(
                controller: _rateController,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  labelText: 'Initial Running Rate ($dosingUnit) *',
                  prefixIcon: const Icon(LucideIcons.activity, size: 16),
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
                validator: (v) => (v == null || v.trim().isEmpty) ? 'Rate required' : null,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: DropdownButtonFormField<String>(
                isExpanded: true,
                value: _commonPumpChannels.contains(_pumpChannelController.text)
                    ? _pumpChannelController.text
                    : _commonPumpChannels.first,
                decoration: const InputDecoration(
                  labelText: 'Pump Channel / Device *',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
                items: _commonPumpChannels.map((ch) {
                  return DropdownMenuItem(value: ch, child: Text(ch, overflow: TextOverflow.ellipsis));
                }).toList(),
                onChanged: (val) {
                  if (val != null) setState(() => _pumpChannelController.text = val);
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          isExpanded: true,
          value: _commonLineSites.contains(_lineSiteController.text)
              ? _lineSiteController.text
              : _commonLineSites.first,
          decoration: const InputDecoration(
            labelText: 'IV Catheter / Line Site *',
            prefixIcon: const Icon(LucideIcons.gitCommit, size: 16),
            border: const OutlineInputBorder(),
            isDense: true,
          ),
          items: _commonLineSites.map((site) {
            return DropdownMenuItem(value: site, child: Text(site, overflow: TextOverflow.ellipsis));
          }).toList(),
          onChanged: (val) {
            if (val != null) setState(() => _lineSiteController.text = val);
          },
        ),
      ],
    );
  }

  Widget _buildTitrateFields(String dosingUnit) {
    final currentRate = widget.order.currentInfusionRate ?? widget.order.infusionRate ?? '10 $dosingUnit';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: const Color(0xFFF3F4F6),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            children: [
              const Icon(LucideIcons.info, size: 16, color: Color(0xFF4B5563)),
              const SizedBox(width: 8),
              Text(
                'Current Running Rate: $currentRate',
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Color(0xFF1F2937)),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: TextFormField(
                controller: _rateController,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  labelText: 'New Titrated Rate ($dosingUnit) *',
                  prefixIcon: const Icon(LucideIcons.sliders, size: 16, color: AppTheme.action),
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
                validator: (v) => (v == null || v.trim().isEmpty) ? 'New rate required' : null,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: TextFormField(
                controller: _vitalTriggerController,
                decoration: const InputDecoration(
                  labelText: 'Vital / Lab Trigger',
                  hintText: 'e.g. MAP 58 mmHg, BG 240',
                  prefixIcon: Icon(LucideIcons.gauge, size: 16),
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          isExpanded: true,
          value: _commonTitrationReasons.contains(_rationaleController.text)
              ? _rationaleController.text
              : _commonTitrationReasons.first,
          decoration: const InputDecoration(
            labelText: 'Titration Rationale / Protocol Reason *',
            border: OutlineInputBorder(),
            isDense: true,
          ),
          items: _commonTitrationReasons.map((r) {
            return DropdownMenuItem(value: r, child: Text(r, overflow: TextOverflow.ellipsis));
          }).toList(),
          onChanged: (val) {
            if (val != null) setState(() => _rationaleController.text = val);
          },
        ),
      ],
    );
  }

  Widget _buildChangeBagFields() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: TextFormField(
                controller: _bagVolumeController,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'New Bag Volume (mL) *',
                  hintText: 'e.g. 500 or 1000',
                  prefixIcon: Icon(LucideIcons.droplets, size: 16),
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
                validator: (v) => (v == null || v.trim().isEmpty) ? 'Bag volume required' : null,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: TextFormField(
                controller: _fluidLotController,
                decoration: const InputDecoration(
                  labelText: 'Fluid Lot # / Barcode',
                  hintText: 'e.g. LOT-84920',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildPauseFields() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: const Color(0xFFFEF3C7),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: const Color(0xFFFCD34D)),
          ),
          child: const Row(
            children: [
              Icon(LucideIcons.alertTriangle, size: 18, color: Color(0xFFD97706)),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Infusion will be placed ON HOLD. Remember to resume once procedure/transport is finished.',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFF92400E)),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        TextFormField(
          controller: _rationaleController,
          decoration: const InputDecoration(
            labelText: 'Reason for Temporary Pause / Hold *',
            hintText: 'e.g. Off-floor for CT scan, Blood product running via same line',
            border: OutlineInputBorder(),
            isDense: true,
          ),
          validator: (v) => (v == null || v.trim().isEmpty) ? 'Reason required' : null,
        ),
      ],
    );
  }

  Widget _buildResumeFields(String dosingUnit) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextFormField(
          controller: _rateController,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            labelText: 'Verified Resumption Rate ($dosingUnit) *',
            prefixIcon: const Icon(LucideIcons.playCircle, size: 16, color: Color(0xFF059669)),
            border: const OutlineInputBorder(),
            isDense: true,
          ),
          validator: (v) => (v == null || v.trim().isEmpty) ? 'Resumption rate required' : null,
        ),
      ],
    );
  }

  Widget _buildStopFields() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: const Color(0xFFFEE2E2),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: const Color(0xFFFCA5A5)),
          ),
          child: const Row(
            children: [
              Icon(LucideIcons.alertOctagon, size: 18, color: Color(0xFFDC2626)),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'This will discontinue the active continuous infusion order and finalize cumulative volume.',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFF991B1B)),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        TextFormField(
          controller: _rationaleController,
          decoration: const InputDecoration(
            labelText: 'Clinical Reason for Discontinuation / Weaning *',
            hintText: 'e.g. Hemodynamically stable, Weaned to 0, Transition to oral',
            border: OutlineInputBorder(),
            isDense: true,
          ),
          validator: (v) => (v == null || v.trim().isEmpty) ? 'Reason required' : null,
        ),
      ],
    );
  }

  /// Parses the leading numeric portion of a stored guardrail string (e.g.
  /// "0.02 mcg/kg/min" -> 0.02). Guardrails are always recorded in the same
  /// dosingUnit as the rate itself, so a direct numeric comparison against
  /// the entered rate is sufficient — no cross-unit conversion needed.
  double? _parseGuardrailValue(String? combined) {
    if (combined == null || combined.trim().isEmpty) return null;
    final match = RegExp(r'^[\d.]+').firstMatch(combined.trim());
    if (match == null) return null;
    return double.tryParse(match.group(0)!);
  }

  Future<void> _submitAction() async {
    if (!_formKey.currentState!.validate()) return;

    final dosingUnit = widget.order.dosingUnit ?? widget.order.schedule.dosingUnit ?? 'mL/hr';
    final enteredRate = double.tryParse(_rateController.text.trim());

    // Guardrails are enforced for any mode that sets a new running rate.
    // Pause/changeBag/stop don't set a rate, so they're exempt.
    final isRateSettingMode = _currentMode == InfusionActionMode.start ||
        _currentMode == InfusionActionMode.titrate ||
        _currentMode == InfusionActionMode.resume;

    String? guardrailOverrideNote;
    if (isRateSettingMode && enteredRate != null) {
      final minRate = _parseGuardrailValue(widget.order.minInfusionRate ?? widget.order.schedule.minInfusionRate);
      final maxRate = _parseGuardrailValue(widget.order.maxInfusionRate ?? widget.order.schedule.maxInfusionRate);
      final belowMin = minRate != null && enteredRate < minRate;
      final aboveMax = maxRate != null && enteredRate > maxRate;

      if (belowMin || aboveMax) {
        final limitText = belowMin
            ? 'below the prescribed minimum of $minRate $dosingUnit'
            : 'above the prescribed maximum of $maxRate $dosingUnit';
        final reason = await _promptGuardrailOverrideReason(
          'Entered rate ${_rateController.text.trim()} $dosingUnit is $limitText.',
        );
        if (reason == null || reason.trim().isEmpty) {
          return; // Declined — rate is NOT applied.
        }
        guardrailOverrideNote = 'RATE GUARDRAIL OVERRIDDEN ($limitText): ${reason.trim()}';
      }
    }

    if (!mounted) return;

    final rateWithUnit = '${_rateController.text.trim()} $dosingUnit';
    final combinedNotes = [
      if (guardrailOverrideNote != null) guardrailOverrideNote,
      if (_notesController.text.trim().isNotEmpty) _notesController.text.trim(),
    ].join(' • ');

    final authCtrl = Get.isRegistered<AuthController>() ? Get.find<AuthController>() : null;
    final activeUser = authCtrl?.user.value;
    final effectiveAdministeredById = _administeredById ?? activeUser?.uid;

    widget.onActionCompleted(
      mode: _currentMode,
      rate: rateWithUnit,
      administeredById: effectiveAdministeredById,
      witnessId: _selectedWitnessId,
      lineSite: _lineSiteController.text.trim(),
      pumpChannel: _pumpChannelController.text.trim(),
      rationale: _rationaleController.text.trim(),
      vitalTrigger: _vitalTriggerController.text.trim(),
      bagVolumeMl: double.tryParse(_bagVolumeController.text.trim()),
      fluidLot: _fluidLotController.text.trim(),
      actionTime: _actionTime,
      notes: combinedNotes.isNotEmpty ? combinedNotes : null,
    );

    if (mounted) Navigator.of(context).pop();
  }

  Future<String?> _promptGuardrailOverrideReason(String message) {
    final reasonController = TextEditingController();
    return showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(LucideIcons.shieldAlert, color: Color(0xFFDC2626)),
            SizedBox(width: 8),
            Expanded(child: Text('Rate Outside Prescribed Limits')),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(message),
            const SizedBox(height: 12),
            const Text(
              'Overriding requires a clinical justification. This will be recorded to the audit trail.',
              style: TextStyle(fontSize: 12, color: Colors.grey),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: reasonController,
              autofocus: true,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'Override Reason *',
                hintText: 'e.g. Physician verbally ordered rate outside standard range',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(null),
            child: const Text('Cancel — Do Not Apply'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFDC2626),
              foregroundColor: Colors.white,
            ),
            onPressed: () {
              if (reasonController.text.trim().isEmpty) return;
              Navigator.of(ctx).pop(reasonController.text.trim());
            },
            child: const Text('Override & Apply'),
          ),
        ],
      ),
    );
  }

  Color _getModeColor(InfusionActionMode mode) {
    switch (mode) {
      case InfusionActionMode.start:
      case InfusionActionMode.resume:
        return const Color(0xFF059669);
      case InfusionActionMode.titrate:
        return const Color(0xFF2563EB);
      case InfusionActionMode.changeBag:
        return const Color(0xFF7C3AED);
      case InfusionActionMode.pause:
        return const Color(0xFFD97706);
      case InfusionActionMode.stop:
        return const Color(0xFFDC2626);
    }
  }

  IconData _getModeIcon(InfusionActionMode mode) {
    switch (mode) {
      case InfusionActionMode.start:
        return LucideIcons.play;
      case InfusionActionMode.titrate:
        return LucideIcons.sliders;
      case InfusionActionMode.changeBag:
        return LucideIcons.refreshCw;
      case InfusionActionMode.pause:
        return LucideIcons.pause;
      case InfusionActionMode.resume:
        return LucideIcons.playCircle;
      case InfusionActionMode.stop:
        return LucideIcons.square;
    }
  }

  String _getSubmitButtonText(InfusionActionMode mode) {
    switch (mode) {
      case InfusionActionMode.start:
        return 'Initiate Infusion';
      case InfusionActionMode.titrate:
        return 'Confirm Rate Titration';
      case InfusionActionMode.changeBag:
        return 'Record Bag Change';
      case InfusionActionMode.pause:
        return 'Pause Infusion';
      case InfusionActionMode.resume:
        return 'Resume Infusion';
      case InfusionActionMode.stop:
        return 'Finalize & Stop Infusion';
    }
  }
}
