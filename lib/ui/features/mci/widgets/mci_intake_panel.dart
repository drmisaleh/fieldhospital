import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../../../../data/models/clinical_service.dart';
import '../../../../data/models/mci_intake.dart';
import '../../../../data/models/patient.dart';
import '../../../../data/services/database_service.dart';
import '../controllers/mci_controller.dart';
import 'add_mci_event_dialog.dart';
import 'anatomical_injury_selector.dart';
import 'mci_theme.dart';
import 'package:icrc_fieldhospital/app/utils/clinical_number.dart';
import 'package:icrc_fieldhospital/ui/design_system/design_system.dart';

typedef MciRegisteredCallback = void Function(MciIntakeResult result, {required bool openChart});

class MciIntakePanel extends StatefulWidget {
  final VoidCallback? onCasualtyRegistered;
  final MciRegisteredCallback? onRegistered;
  final VoidCallback? onClose;
  final bool isFullScreen;

  const MciIntakePanel({
    super.key,
    this.onCasualtyRegistered,
    this.onRegistered,
    this.onClose,
    this.isFullScreen = true,
  });

  @override
  State<MciIntakePanel> createState() => _MciIntakePanelState();
}

class _MciIntakePanelState extends State<MciIntakePanel> {
  final ScrollController _scrollController = ScrollController();
  String? _lastRegisteredTag;

  ErTriageLevel _triageLevel = ErTriageLevel.immediate;
  // Not chosen for the responder: a casualty registered without changing
  // "adult, male" passed every age and pregnancy check. Both are asked;
  // "Unknown" is an answer, recorded as other.
  MciAgeBand? _ageBand;
  Gender? _gender;
  final TextEditingController _labelCtrl = TextEditingController();
  final TextEditingController _tagCtrl = TextEditingController();
  final TextEditingController _complaintCtrl = TextEditingController();

  // Vitals
  final TextEditingController _systolicCtrl = TextEditingController();
  final TextEditingController _diastolicCtrl = TextEditingController();
  final TextEditingController _hrCtrl = TextEditingController();
  final TextEditingController _rrCtrl = TextEditingController();
  final TextEditingController _spo2Ctrl = TextEditingController();
  String? _consciousLevel;

  List<AnatomicalInjury> _injuries = [];
  bool _isSubmitting = false;

  /// Incident (event) of the live MCI the next registered casualty will be
  /// attributed to. Null means "the MCI's most recent event".
  String? _selectedEventId;

  @override
  void dispose() {
    _scrollController.dispose();
    _labelCtrl.dispose();
    _tagCtrl.dispose();
    _complaintCtrl.dispose();
    _systolicCtrl.dispose();
    _diastolicCtrl.dispose();
    _hrCtrl.dispose();
    _rrCtrl.dispose();
    _spo2Ctrl.dispose();
    super.dispose();
  }

  void _resetForm() {
    setState(() {
      _triageLevel = ErTriageLevel.immediate;
      _ageBand = null;
      _gender = null;
      _labelCtrl.clear();
      _tagCtrl.clear();
      _complaintCtrl.clear();
      _systolicCtrl.clear();
      _diastolicCtrl.clear();
      _hrCtrl.clear();
      _rrCtrl.clear();
      _spo2Ctrl.clear();
      _consciousLevel = null;
      _injuries = [];
      _selectedEventId = null;
    });
  }

  Future<void> _submitIntake({bool openChart = false}) async {
    if (_isSubmitting) return;
    if (_ageBand == null || _gender == null) {
      AppToast.error(
        'Age group and sex',
        'Choose the age group and the sex - Unknown is an answer. Doses and '
            'pregnancy checks are read from them.',
      );
      return;
    }
    // Anything typed that is not a whole number is refused by name, not
    // dropped from the casualty's first observations.
    final unreadable = ClinicalNumber.unreadable(wholes: {
      'Systolic': _systolicCtrl.text,
      'Diastolic': _diastolicCtrl.text,
      'Heart rate': _hrCtrl.text,
      'Respiratory rate': _rrCtrl.text,
      'SpO2': _spo2Ctrl.text,
    });
    if (unreadable.isNotEmpty) {
      AppToast.error('Check the numbers', ClinicalNumber.unreadableMessage(unreadable));
      return;
    }

    setState(() => _isSubmitting = true);
    try {
      final db = Get.find<DatabaseService>();
      final mciCtrl = Get.isRegistered<MciController>() ? Get.find<MciController>() : null;
      final incidentId = mciCtrl?.liveIncident.value?.id;
      final eventId = _selectedEventId ??
          (mciCtrl?.mciEvents.isNotEmpty == true
              ? mciCtrl!.mciEvents.last.id
              : null);

      final draft = MciIntakeDraft(
        incidentId: incidentId,
        eventId: eventId,
        tag: _tagCtrl.text.trim().isNotEmpty ? _tagCtrl.text.trim() : null,
        gender: _gender!,
        ageBand: _ageBand!,
        unidentifiedLabel: _labelCtrl.text.trim().isNotEmpty ? _labelCtrl.text.trim() : null,
        triageLevel: _triageLevel,
        chiefComplaint: _complaintCtrl.text.trim().isNotEmpty ? _complaintCtrl.text.trim() : null,
        systolic: ClinicalNumber.parseWhole(_systolicCtrl.text),
        diastolic: ClinicalNumber.parseWhole(_diastolicCtrl.text),
        heartRate: ClinicalNumber.parseWhole(_hrCtrl.text),
        respiratoryRate: ClinicalNumber.parseWhole(_rrCtrl.text),
        spo2: ClinicalNumber.parseWhole(_spo2Ctrl.text),
        consciousLevel: _consciousLevel,
        injuries: _injuries,
      );

      final result = await db.rapidIntake(draft);

      if (mounted) {
        setState(() {
          _lastRegisteredTag = result.casualtyTag;
        });

        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: const Color(0xFF1B5E20),
            behavior: SnackBarBehavior.floating,
            duration: const Duration(seconds: 4),
            content: Row(
              children: [
                const Icon(Icons.check_circle, color: Colors.white),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    openChart
                        ? 'Casualty Registered: ${result.casualtyTag} • Opening chart...'
                        : 'Casualty Registered: ${result.casualtyTag} • Ready for next',
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                  ),
                ),
              ],
            ),
          ),
        );

        if (!openChart) {
          _resetForm();
          if (_scrollController.hasClients) {
            _scrollController.animateTo(
              0,
              duration: const Duration(milliseconds: 250),
              curve: Curves.easeOut,
            );
          }
        }
        widget.onRegistered?.call(result, openChart: openChart);
        widget.onCasualtyRegistered?.call();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: Colors.red.shade900,
            content: Text('Error registering casualty: $e'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      controller: _scrollController,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_lastRegisteredTag != null) ...[
            Container(
              margin: const EdgeInsets.only(bottom: 16),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(
                color: const Color(0xFFDCFCE7),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFF16A34A)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.check_circle, color: Color(0xFF15803D), size: 22),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Last registered: $_lastRegisteredTag • Form is cleared and ready for the next patient.',
                      style: const TextStyle(
                        color: Color(0xFF14532D),
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close, size: 18, color: Color(0xFF15803D)),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(),
                    onPressed: () => setState(() => _lastRegisteredTag = null),
                  ),
                ],
              ),
            ),
          ],
          // Event / Mechanism of Injury selector: always shown when incidents exist in active MCI
          if (Get.isRegistered<MciController>())
            Obx(() {
              final mciCtrl = Get.find<MciController>();
              final events = mciCtrl.mciEvents;
              if (events.isEmpty) return const SizedBox.shrink();
              final activeId = _selectedEventId ?? events.last.id;
              return Container(
                margin: const EdgeInsets.only(bottom: 16),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.amber.shade50,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: Colors.amber.shade700, width: 2),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Row(
                            children: [
                              Icon(Icons.crisis_alert,
                                  size: 18, color: Colors.brown.shade900),
                              const SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  'MECHANISM OF INJURY / INCIDENT (${events.length})',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w900,
                                    fontSize: 13,
                                    letterSpacing: 0.8,
                                    color: Colors.brown.shade900,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        TextButton.icon(
                          style: TextButton.styleFrom(
                            foregroundColor: Colors.brown.shade900,
                            visualDensity: VisualDensity.compact,
                          ),
                          icon: const Icon(Icons.add, size: 16),
                          label: const Text(
                            'Add Incident',
                            style: TextStyle(
                                fontWeight: FontWeight.bold, fontSize: 12),
                          ),
                          onPressed: () async {
                            final newEventId = await showAddMciEventDialog(
                                context,
                                ctrl: mciCtrl);
                            if (newEventId != null && mounted) {
                              setState(() {
                                _selectedEventId = newEventId;
                              });
                            }
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: events.map((event) {
                        final selected = event.id == activeId;
                        return SizedBox(
                          height: MciTheme.minTouchTarget,
                          child: OutlinedButton(
                            style: OutlinedButton.styleFrom(
                              backgroundColor: selected
                                  ? Colors.amber.shade700
                                  : Colors.white,
                              side: BorderSide(
                                color: selected
                                    ? Colors.amber.shade900
                                    : Colors.amber.shade400,
                                width: selected ? 3 : 1,
                              ),
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(8)),
                            ),
                            onPressed: () => setState(() {
                              _selectedEventId = event.id;
                              _tagCtrl.clear();
                            }),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (selected) ...[
                                  const Icon(Icons.check_circle,
                                      size: 16, color: Colors.white),
                                  const SizedBox(width: 6),
                                ],
                                Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      event.name,
                                      style: TextStyle(
                                        fontWeight: FontWeight.w900,
                                        fontSize: 13,
                                        color: selected
                                            ? Colors.white
                                            : Colors.brown.shade900,
                                      ),
                                    ),
                                    Text(
                                      event.incidentType.displayName,
                                      style: TextStyle(
                                        fontSize: 10,
                                        color: selected
                                            ? Colors.white70
                                            : Colors.brown.shade700,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                  ],
                ),
              );
            }),

          // Section 1: Triage Level (64x64 minimum touch targets)
          const Text(
            '1. TRIAGE LEVEL ACUITY',
            style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16, letterSpacing: 0.8),
          ),
          const SizedBox(height: 10),
          _buildTriageSelector(),
          const SizedBox(height: 20),

          // Section 2: Demographic Estimation & Wristband Tag
          const Text(
            '2. CASUALTY ESTIMATION & WRISTBAND',
            style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16, letterSpacing: 0.8),
          ),
          const SizedBox(height: 10),
          _buildDemographicsSelector(),
          const SizedBox(height: 20),

          // Section 3: Anatomical Injury Mapper
          const Text(
            '3. ANATOMICAL INJURY SELECTOR',
            style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16, letterSpacing: 0.8),
          ),
          const SizedBox(height: 10),
          AnatomicalInjurySelector(
            initialInjuries: _injuries,
            onChanged: (injuries) => setState(() => _injuries = injuries),
          ),
          const SizedBox(height: 20),

          // Section 4: Rapid Vitals (Optional)
          const Text(
            '4. RAPID VITALS (OPTIONAL)',
            style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16, letterSpacing: 0.8),
          ),
          const SizedBox(height: 10),
          _buildRapidVitalsRow(),
          const SizedBox(height: 28),

          // Register Action Buttons: Register & Next and Register & Open Chart
          LayoutBuilder(
            builder: (context, actionConstraints) {
              final isNarrow = actionConstraints.maxWidth < 600;

              final registerAndNextBtn = SizedBox(
                height: 56,
                child: ElevatedButton.icon(
                  key: const Key('mci_intake_register_next_button'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF15803D),
                    foregroundColor: Colors.white,
                    elevation: 3,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900, letterSpacing: 0.5),
                  ),
                  icon: _isSubmitting
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                        )
                      : const Icon(Icons.person_add_alt_1_rounded, size: 24),
                  label: Text(_isSubmitting ? 'REGISTERING...' : 'REGISTER & NEXT (<10s)'),
                  onPressed: _isSubmitting ? null : () => _submitIntake(openChart: false),
                ),
              );

              final registerAndOpenBtn = SizedBox(
                height: 56,
                child: ElevatedButton.icon(
                  key: const Key('mci_intake_register_open_chart_button'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFB71C1C),
                    foregroundColor: Colors.white,
                    elevation: 3,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900, letterSpacing: 0.5),
                  ),
                  icon: _isSubmitting
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                        )
                      : const Icon(Icons.arrow_forward_rounded, size: 24),
                  label: Text(_isSubmitting ? 'REGISTERING...' : 'REGISTER & OPEN CHART'),
                  onPressed: _isSubmitting ? null : () => _submitIntake(openChart: true),
                ),
              );

              if (isNarrow) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    registerAndNextBtn,
                    const SizedBox(height: 12),
                    registerAndOpenBtn,
                  ],
                );
              }

              return Row(
                children: [
                  Expanded(child: registerAndNextBtn),
                  const SizedBox(width: 16),
                  Expanded(child: registerAndOpenBtn),
                ],
              );
            },
          ),
          const SizedBox(height: 16),
        ],
      ),
    );
  }

  Widget _buildTriageSelector() {
    final levels = [
      (ErTriageLevel.immediate, 'RED', 'Immediate', MciTheme.triageRed, MciTheme.onTriageRed),
      (ErTriageLevel.urgent, 'YELLOW', 'Delayed', MciTheme.triageYellow, MciTheme.onTriageYellow),
      (ErTriageLevel.nonUrgent, 'GREEN', 'Minor', MciTheme.triageGreen, MciTheme.onTriageGreen),
      (ErTriageLevel.expectant, 'BLUE', 'Expectant', MciTheme.triageBlue, MciTheme.onTriageBlue),
      (ErTriageLevel.deceased, 'BLACK', 'Deceased', MciTheme.triageBlack, MciTheme.onTriageBlack),
    ];

    return LayoutBuilder(builder: (context, constraints) {
      final isNarrow = constraints.maxWidth < 650;
      return Wrap(
        spacing: MciTheme.touchSpacing,
        runSpacing: MciTheme.touchSpacing,
        children: levels.map((lvl) {
          final isSelected = _triageLevel == lvl.$1;
          final width = isNarrow
              ? (constraints.maxWidth - MciTheme.touchSpacing) / 2 - 2
              : (constraints.maxWidth - (MciTheme.touchSpacing * 4)) / 5 - 2;

          return SizedBox(
            width: width.clamp(120.0, 300.0),
            height: MciTheme.minTouchTarget,
            child: ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: isSelected ? lvl.$4 : lvl.$4.withAlpha(200),
                foregroundColor: lvl.$5,
                elevation: isSelected ? 8 : 1,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                  side: BorderSide(
                    color: isSelected ? Colors.white : Colors.black26,
                    width: isSelected ? 3 : 1,
                  ),
                ),
              ),
              onPressed: () => setState(() => _triageLevel = lvl.$1),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      if (isSelected) ...[
                        Icon(Icons.check_circle, size: 18, color: lvl.$5),
                        const SizedBox(width: 4),
                      ],
                      Text(
                        lvl.$2,
                        style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16, color: lvl.$5),
                      ),
                    ],
                  ),
                  Text(
                    lvl.$3,
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: lvl.$5.withAlpha(210)),
                  ),
                ],
              ),
            ),
          );
        }).toList(),
      );
    });
  }

  Widget _buildDemographicsSelector() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.grey.shade300),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Age Bands (Gloved touch targets)
          const Text('Estimated Age Group:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: MciAgeBand.values.map((band) {
              final isSelected = _ageBand == band;
              return SizedBox(
                height: 48,
                child: FilterChip(
                  label: Text(band.displayName, style: TextStyle(fontWeight: FontWeight.bold, color: isSelected ? Colors.white : Colors.black87)),
                  selected: isSelected,
                  color: AppChip.fill(context, selected: Colors.blueGrey.shade800, unselected: Colors.grey.shade100),
                  onSelected: (_) => setState(() => _ageBand = band),
                ),
              );
            }).toList(),
          ),
          const SizedBox(height: 14),

          // Gender Selector
          const Text('Gender / Sex:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
          const SizedBox(height: 8),
          SegmentedButton<Gender>(
            segments: const [
              ButtonSegment(value: Gender.male, label: Text('Male')),
              ButtonSegment(value: Gender.female, label: Text('Female')),
              ButtonSegment(value: Gender.other, label: Text('Unknown / Other')),
            ],
            emptySelectionAllowed: true,
            selected: {?_gender},
            onSelectionChanged: (set) => setState(() => _gender = set.isEmpty ? null : set.first),
          ),
          const SizedBox(height: 14),

          // Physical Description Field
          TextField(
            controller: _labelCtrl,
            decoration: const InputDecoration(
              labelText: 'Physical Description / Distinctive Markers (Optional)',
              hintText: 'e.g. Unconscious male, red jacket, approx 30s, blue wristband',
              border: OutlineInputBorder(),
              prefixIcon: Icon(Icons.person_search),
            ),
          ),
          const SizedBox(height: 12),

          // Custom Tag or Wristband Barcode
          TextField(
            controller: _tagCtrl,
            decoration: const InputDecoration(
              labelText: 'Physical Wristband Tag # (Optional — Auto-generated if empty)',
              hintText: 'Scan a pre-made tag: its number becomes the MRN',
              border: OutlineInputBorder(),
              prefixIcon: Icon(Icons.qr_code_scanner),
            ),
          ),
          const SizedBox(height: 12),

          // Chief Complaint
          TextField(
            controller: _complaintCtrl,
            decoration: const InputDecoration(
              labelText: 'Chief Complaint / Mechanism of Injury',
              hintText: 'e.g. Blast wave, building collapse, penetrating shrapnel',
              border: OutlineInputBorder(),
              prefixIcon: Icon(Icons.medical_information_outlined),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRapidVitalsRow() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.grey.shade300),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _systolicCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Sys BP', hintText: '120', border: OutlineInputBorder()),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: _diastolicCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Dia BP', hintText: '80', border: OutlineInputBorder()),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: _hrCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Heart Rate', hintText: '90', border: OutlineInputBorder()),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _rrCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Resp Rate', hintText: '18', border: OutlineInputBorder()),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: _spo2Ctrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'SpO2 %', hintText: '98', border: OutlineInputBorder()),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          const Text('Consciousness (AVPU):', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
          const SizedBox(height: 6),
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'Alert', label: Text('Alert')),
              ButtonSegment(value: 'Voice', label: Text('Voice')),
              ButtonSegment(value: 'Pain', label: Text('Pain')),
              ButtonSegment(value: 'Unresponsive', label: Text('Unresponsive')),
            ],
            selected: _consciousLevel != null ? {_consciousLevel!} : {},
            emptySelectionAllowed: true,
            onSelectionChanged: (set) => setState(() => _consciousLevel = set.isEmpty ? null : set.first),
          ),
        ],
      ),
    );
  }
}
