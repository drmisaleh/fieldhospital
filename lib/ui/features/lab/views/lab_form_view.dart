import 'package:flutter/material.dart';
import 'package:icrc_fieldhospital/ui/features/common/widgets/app_toast.dart';
import 'package:get/get.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../dashboard/controllers/dashboard_controller.dart';
import '../../../../data/models/patient.dart';
import '../../../../data/models/clinical_service.dart';
import '../../../../data/models/clinical_action_models.dart';
import '../../../../data/models/lab_models.dart';
import '../../../../data/services/service_provider.dart';
import '../../auth/controllers/auth_controller.dart';
import '../../patient/controllers/patient_controller.dart';
import '../../../widgets/attachment_section.dart';

/// The value entered for [componentCode] of [orderedTest], from the field the
/// form keeps it in.
///
/// The blood count and the electrolytes panel have a field per value, keyed
/// `<test>_<code>` (or under the panel's own code); any other test's
/// components are looked for the same way in the ordinary value fields. The
/// electrolytes were missed, so potassium - the value most often critical -
/// was never saved with a flag.
@visibleForTesting
String? labComponentValue({
  required String catalogCode,
  required String orderedTest,
  required String componentCode,
  required Map<String, TextEditingController> cbc,
  required Map<String, TextEditingController> lytes,
  required Map<String, TextEditingController> values,
}) {
  String? read(Map<String, TextEditingController> fields, String test) =>
      fields['${test}_$componentCode']?.text.trim();
  final perValue = switch (catalogCode) {
    'CBC' => cbc,
    'LYTES' => lytes,
    _ => null,
  };
  if (perValue == null) return read(values, orderedTest);
  final entered = read(perValue, orderedTest);
  return entered != null && entered.isNotEmpty ? entered : read(perValue, catalogCode);
}

class LabFormView extends StatefulWidget {
  final Map<String, dynamic>? extra;
  final String? requestId;
  const LabFormView({super.key, this.extra, this.requestId});

  @override
  State<LabFormView> createState() => _LabFormViewState();
}

class _LabFormViewState extends State<LabFormView> {
  late final Patient patient;
  late final ClinicalService encounter;
  late final LabActionOrder? existingRequest;
  late final bool isRequestingMode;

  final selectedTests = <String>[].obs;
  final customTestCtrl = TextEditingController();
  final resultSummaryCtrl = TextEditingController();
  final techNotesCtrl = TextEditingController();
  final Map<String, TextEditingController> testValueCtrls = {};
  final Map<String, TextEditingController> cbcCtrls = {};
  final Map<String, TextEditingController> lyteCtrls = {};

  List<LabTest> _catalog = [];
  bool _isLoadingCatalog = true;

  List<String> attachments = [];
  bool isInitialized = false;
  bool _isSaving = false;

  TextEditingController _getCbcCtrl(String testName, String key) {
    final compositeKey = '${testName}_$key';
    return cbcCtrls.putIfAbsent(compositeKey, () => TextEditingController());
  }

  TextEditingController _getLyteCtrl(String testName, String key) {
    final compositeKey = '${testName}_$key';
    return lyteCtrls.putIfAbsent(compositeKey, () => TextEditingController());
  }

  bool _isElectrolyteTest(String testName) {
    final t = testName.toLowerCase();
    return t.contains('electrolyte') ||
        t.contains('sodium') ||
        t.contains('potassium') ||
        t.contains('chloride') ||
        t.contains('bicarbonate') ||
        t.contains('calcium') ||
        t.contains('magnesium') ||
        t.contains('phosphate') ||
        t.contains('na+') ||
        t.contains('k+') ||
        t.contains('cl-') ||
        t.contains('hco3') ||
        t.contains('ca2+');
  }

  void _syncElectrolytesSummaryText(String testName) {
    final na = _getLyteCtrl(testName, 'na').text.trim();
    final k = _getLyteCtrl(testName, 'k').text.trim();
    final cl = _getLyteCtrl(testName, 'cl').text.trim();
    final hco3 = _getLyteCtrl(testName, 'hco3').text.trim();
    final ca = _getLyteCtrl(testName, 'ca').text.trim();
    final mg = _getLyteCtrl(testName, 'mg').text.trim();
    final po4 = _getLyteCtrl(testName, 'po4').text.trim();

    final mmolParts = <String>[];
    if (na.isNotEmpty) mmolParts.add('Na: $na');
    if (k.isNotEmpty) mmolParts.add('K: $k');
    if (cl.isNotEmpty) mmolParts.add('Cl: $cl');
    if (hco3.isNotEmpty) mmolParts.add('HCO3: $hco3');

    final otherParts = <String>[];
    if (ca.isNotEmpty) otherParts.add('Ca: $ca mg/dL');
    if (mg.isNotEmpty) otherParts.add('Mg: $mg mg/dL');
    if (po4.isNotEmpty) otherParts.add('PO4: $po4 mg/dL');

    final parts = <String>[];
    if (mmolParts.isNotEmpty) {
      parts.add('${mmolParts.join(", ")} mmol/L');
    }
    if (otherParts.isNotEmpty) {
      parts.addAll(otherParts);
    }

    if (parts.isNotEmpty) {
      testValueCtrls[testName]?.text = parts.join(' | ');
    }
  }

  void _loadElectrolyteSubCtrls(String testName, String summaryText) {
    if (summaryText.isEmpty || summaryText == 'N/A' || summaryText == 'NA') return;

    final pairs = summaryText.split(RegExp(r'[|,]'));
    for (final pair in pairs) {
      final parts = pair.split(':');
      if (parts.length == 2) {
        final keyName = parts[0].trim().toLowerCase();
        final rawVal = parts[1].trim().replaceAll(RegExp(r'[^\d\.]'), '');
        if (keyName.contains('na') || keyName.contains('sodium')) {
          _getLyteCtrl(testName, 'na').text = rawVal;
        } else if (keyName.contains('k') || keyName.contains('potassium')) {
          _getLyteCtrl(testName, 'k').text = rawVal;
        } else if (keyName.contains('cl') || keyName.contains('chloride')) {
          _getLyteCtrl(testName, 'cl').text = rawVal;
        } else if (keyName.contains('hco3') || keyName.contains('bicarb')) {
          _getLyteCtrl(testName, 'hco3').text = rawVal;
        } else if (keyName.contains('ca') || keyName.contains('calcium')) {
          _getLyteCtrl(testName, 'ca').text = rawVal;
        } else if (keyName.contains('mg') || keyName.contains('magnesium')) {
          _getLyteCtrl(testName, 'mg').text = rawVal;
        } else if (keyName.contains('po4') || keyName.contains('phos')) {
          _getLyteCtrl(testName, 'po4').text = rawVal;
        }
      }
    }
  }

  void _syncCbcSummaryText(String testName) {
    final wbc = _getCbcCtrl(testName, 'wbc').text.trim();
    final rbc = _getCbcCtrl(testName, 'rbc').text.trim();
    final hb = _getCbcCtrl(testName, 'hb').text.trim();
    final hct = _getCbcCtrl(testName, 'hct').text.trim();
    final mcv = _getCbcCtrl(testName, 'mcv').text.trim();
    final mch = _getCbcCtrl(testName, 'mch').text.trim();
    final mchc = _getCbcCtrl(testName, 'mchc').text.trim();
    final plt = _getCbcCtrl(testName, 'plt').text.trim();

    final neuts = _getCbcCtrl(testName, 'neuts').text.trim();
    final lymps = _getCbcCtrl(testName, 'lymps').text.trim();
    final monos = _getCbcCtrl(testName, 'monos').text.trim();
    final eos = _getCbcCtrl(testName, 'eos').text.trim();
    final basos = _getCbcCtrl(testName, 'basos').text.trim();

    final parts = <String>[];
    if (wbc.isNotEmpty) parts.add('WBC: $wbc x10³/µL');
    if (rbc.isNotEmpty) parts.add('RBC: $rbc x10⁶/µL');
    if (hb.isNotEmpty) parts.add('Hb: $hb g/dL');
    if (hct.isNotEmpty) parts.add('HCT: $hct%');
    if (mcv.isNotEmpty) parts.add('MCV: $mcv fL');
    if (mch.isNotEmpty) parts.add('MCH: $mch pg');
    if (mchc.isNotEmpty) parts.add('MCHC: $mchc g/dL');
    if (plt.isNotEmpty) parts.add('PLT: $plt x10³/µL');

    final diffParts = <String>[];
    if (neuts.isNotEmpty) diffParts.add('Neut: $neuts%');
    if (lymps.isNotEmpty) diffParts.add('Lymp: $lymps%');
    if (monos.isNotEmpty) diffParts.add('Mono: $monos%');
    if (eos.isNotEmpty) diffParts.add('Eos: $eos%');
    if (basos.isNotEmpty) diffParts.add('Baso: $basos%');

    if (diffParts.isNotEmpty) {
      parts.add('Diff: ${diffParts.join(", ")}');
    }

    if (parts.isNotEmpty) {
      testValueCtrls[testName]?.text = parts.join(' | ');
    }
  }

  void _loadCbcSubCtrls(String testName, String summaryText) {
    if (summaryText.isEmpty || summaryText == 'N/A' || summaryText == 'NA') return;

    final pairs = summaryText.split(RegExp(r'[|,]'));
    for (final pair in pairs) {
      final parts = pair.split(':');
      if (parts.length == 2) {
        final k = parts[0].trim().toLowerCase();
        final rawVal = parts[1].trim().replaceAll(RegExp(r'[^\d\.]'), '');
        if (k.contains('wbc')) {
          _getCbcCtrl(testName, 'wbc').text = rawVal;
        } else if (k.contains('rbc')) {
          _getCbcCtrl(testName, 'rbc').text = rawVal;
        } else if (k.contains('hb') || k.contains('hgb')) {
          _getCbcCtrl(testName, 'hb').text = rawVal;
        } else if (k.contains('hct') || k.contains('pcv')) {
          _getCbcCtrl(testName, 'hct').text = rawVal;
        } else if (k.contains('mcv')) {
          _getCbcCtrl(testName, 'mcv').text = rawVal;
        } else if (k.contains('mchc')) {
          _getCbcCtrl(testName, 'mchc').text = rawVal;
        } else if (k.contains('mch')) {
          _getCbcCtrl(testName, 'mch').text = rawVal;
        } else if (k.contains('plt') || k.contains('platelet')) {
          _getCbcCtrl(testName, 'plt').text = rawVal;
        } else if (k.contains('neut')) {
          _getCbcCtrl(testName, 'neuts').text = rawVal;
        } else if (k.contains('lymp')) {
          _getCbcCtrl(testName, 'lymps').text = rawVal;
        } else if (k.contains('mono')) {
          _getCbcCtrl(testName, 'monos').text = rawVal;
        } else if (k.contains('eos')) {
          _getCbcCtrl(testName, 'eos').text = rawVal;
        } else if (k.contains('baso')) {
          _getCbcCtrl(testName, 'basos').text = rawVal;
        }
      }
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!isInitialized) {
      // Priority: constructor extra → GoRouter extra → Navigator RouteSettings → Get.arguments
      GoRouterState? routerState;
      try {
        routerState = GoRouterState.of(context);
      } catch (_) {}
      final routerExtra = routerState?.extra as Map<String, dynamic>?;
      final navArgs = ModalRoute.of(context)?.settings.arguments as Map<String, dynamic>?;
      final Map<String, dynamic> args =
          widget.extra ?? routerExtra ?? navArgs ?? (Get.arguments as Map<String, dynamic>? ?? {});

      final reqIdFromPath = widget.requestId ?? routerState?.pathParameters['requestId'];

      Patient? resolvedPatient = args['patient'] as Patient?;
      ClinicalService? resolvedEncounter = args['encounter'] as ClinicalService?;
      LabActionOrder? resolvedExistingRequest = args['existingRequest'] as LabActionOrder?;
      bool resolvedRequestingMode = args['isRequestingMode'] as bool? ?? (resolvedExistingRequest == null);

      if ((resolvedPatient == null || resolvedEncounter == null) && reqIdFromPath != null && reqIdFromPath != 'new') {
        final dashCtrl = Get.find<DashboardController>();
        final patientCtrl = Get.find<PatientController>();

        final foundReq = dashCtrl.allLabRequests.firstWhereOrNull((r) => r.id == reqIdFromPath);
        if (foundReq != null) {
          resolvedExistingRequest = foundReq;
          resolvedEncounter = dashCtrl.allEncounters.firstWhereOrNull((e) => e.id == foundReq.encounterId);
          resolvedPatient = patientCtrl.patients.firstWhereOrNull((p) => p.id == foundReq.patientId);
          resolvedRequestingMode = false;
        }
      }

      patient = resolvedPatient ??
          Patient(
            id: 'unknown',
            name: 'Unknown Patient',
            gender: Gender.other,
            dateOfBirth: DateTime.now(),
            nationalId: '',
            phoneNumbers: const [],
            createdAt: DateTime.now(),
            updatedAt: DateTime.now(),
          );

      encounter = resolvedEncounter ??
          ClinicalService(
            id: 'unknown',
            patientId: patient.id,
            type: ServiceType.opd,
            timestamp: DateTime.now(),
            createdBy: 'unknown',
          );

      existingRequest = resolvedExistingRequest;
      isRequestingMode = resolvedRequestingMode;

      if (existingRequest != null) {
        selectedTests.assignAll(existingRequest!.tests);
        resultSummaryCtrl.text = existingRequest!.result ?? '';
        techNotesCtrl.text = existingRequest!.technicianNotes ?? '';
        attachments = List<String>.from(existingRequest!.attachments);

        for (final test in existingRequest!.tests) {
          final isBloodGroupTest = test.toLowerCase().contains('blood group') ||
              test.toLowerCase().contains('blood type') ||
              test.toLowerCase().contains('abo');
          final isCbcTest = test.toLowerCase().contains('cbc') ||
              test.toLowerCase().contains('complete blood count') ||
              test.toLowerCase().contains('full blood count') ||
              test.toLowerCase().contains('fbc');
          final isLyteTest = _isElectrolyteTest(test);

          final existingVal = existingRequest!.testResults[test] ?? '';
          final initialVal = (existingVal.isEmpty && isBloodGroupTest && patient.bloodGroup != null)
              ? patient.bloodGroup!
              : existingVal;

          testValueCtrls[test] = TextEditingController(text: initialVal);

          if (isCbcTest && existingVal.isNotEmpty) {
            _loadCbcSubCtrls(test, existingVal);
          }
          if (isLyteTest && existingVal.isNotEmpty) {
            _loadElectrolyteSubCtrls(test, existingVal);
          }
        }
      }

      _loadCatalog();
      if (existingRequest != null) {
        _loadExistingResults(existingRequest!.id);
      }

      isInitialized = true;
    }
  }

  Future<void> _loadCatalog() async {
    try {
      final items = await ServiceProvider.to.db.getLabCatalog(activeOnly: true);
      final fallbackReason = ServiceProvider.to.db.labCatalogFallbackReason;
      if (mounted) {
        setState(() {
          _catalog = items;
          _isLoadingCatalog = false;
        });
        if (fallbackReason != null) {
          AppToast.warning(
            'Built-in test list',
            'This is the generic catalog, not this site\'s. $fallbackReason',
          );
        }
      }
    } catch (_) {
      if (mounted) {
        setState(() => _isLoadingCatalog = false);
      }
    }
  }

  /// Fills the blood count's and electrolytes' per-value fields from the
  /// latest entry's structured results. Each test's own field is filled from
  /// the request's values already. This used to add a field per component
  /// name and code as well, which the next save wrote into the request's
  /// values; it never ran, because no structured result had been saved.
  Future<void> _loadExistingResults(String actionId) async {
    try {
      final all = await ServiceProvider.to.db.getLabResultsForActionStream(actionId).first;
      final results = LabResult.latestFor(actionId, all);
      if (mounted && results.isNotEmpty) {
        setState(() {
          for (final res in results) {
            final code = res.componentCode.toLowerCase();
            for (final t in existingRequest?.tests ?? const ['CBC']) {
              final test = t.toLowerCase();
              if (_cbcCodes.contains(code) && test.contains('cbc')) {
                _getCbcCtrl(t, code).text = res.textValue;
              } else if (_lyteCodes.contains(code) &&
                  (test.contains('lyte') || test.contains('electrolyte'))) {
                _getLyteCtrl(t, code).text = res.textValue;
              }
            }
          }
        });
      }
    } catch (_) {}
  }

  static const _cbcCodes = {
    'wbc', 'rbc', 'hb', 'hct', 'mcv', 'mch', 'mchc', 'plt',
    'neuts', 'lymps', 'monos', 'eos', 'basos',
  };
  static const _lyteCodes = {'na', 'k', 'cl', 'hco3', 'ca', 'mg', 'po4'};

  @override
  void dispose() {
    customTestCtrl.dispose();
    resultSummaryCtrl.dispose();
    techNotesCtrl.dispose();
    for (final ctrl in testValueCtrls.values) {
      ctrl.dispose();
    }
    for (final ctrl in cbcCtrls.values) {
      ctrl.dispose();
    }
    for (final ctrl in lyteCtrls.values) {
      ctrl.dispose();
    }
    super.dispose();
  }

  Future<void> _submitForm() async {
    if (_isSaving) return;

    final patientCtrl = Get.find<PatientController>();

    if (isRequestingMode) {
      final customText = customTestCtrl.text.trim();
      final finalRequests = List<String>.from(selectedTests);
      if (customText.isNotEmpty) {
        finalRequests.add(customText);
      }
      if (finalRequests.isEmpty && attachments.isEmpty) {
        AppToast.snackbar('Input Required', 'Please select at least one test or attach a report.');
        return;
      }

      setState(() => _isSaving = true);
      try {
        final activeUser = Get.find<AuthController>().user.value;
        final newRequest = LabActionOrder(
          id: 'lab_${DateTime.now().millisecondsSinceEpoch}',
          patientId: encounter.patientId,
          encounterId: encounter.id,
          planId: '',
          requestedBy: activeUser?.name ?? 'Clinician',
          requestedById: activeUser?.uid,
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
          tests: finalRequests,
          attachments: attachments,
        );

        GoRouterState? routerState;
        try {
          routerState = GoRouterState.of(context);
        } catch (_) {}
        final routerExtra = routerState?.extra as Map<String, dynamic>?;
        final navArgs = ModalRoute.of(context)?.settings.arguments as Map<String, dynamic>?;
        final Map<String, dynamic> args = widget.extra ?? routerExtra ?? navArgs ?? (Get.arguments as Map<String, dynamic>? ?? {});

        if (args['returnStagedAction'] == true) {
          if (mounted) Navigator.of(context).pop(newRequest);
          return;
        }

        await patientCtrl.addLabRequest(newRequest);

        if (mounted) {
          Navigator.of(context).pop();
        }
      } finally {
        if (mounted) {
          setState(() => _isSaving = false);
        }
      }
    } else {
      // Submitting / Updating Lab Results
      final generalResults = resultSummaryCtrl.text.trim();
      final notes = techNotesCtrl.text.trim();

      final Map<String, String> resultsMap = {};
      String? detectedBloodGroup;

      testValueCtrls.forEach((test, ctrl) {
        final val = ctrl.text.trim();
        if (val.isNotEmpty) {
          resultsMap[test] = val;
          final isBloodGroupTest = test.toLowerCase().contains('blood group') ||
              test.toLowerCase().contains('blood type') ||
              test.toLowerCase().contains('abo');
          if (isBloodGroupTest && val != 'N/A' && val != 'NA') {
            detectedBloodGroup = val;
          }
        }
      });

      if (generalResults.isEmpty && resultsMap.isEmpty && attachments.isEmpty) {
        AppToast.snackbar('Input Required', 'Please enter at least one test result value, general findings, or attach a file.');
        return;
      }

      setState(() => _isSaving = true);
      try {
        // The reported group on the patient record, kept for continuity with
        // what this field has always meant. It is NOT what the blood bank
        // issues on: that is patient_blood_groups, where a group needs two
        // agreeing samples from separate draws (record_blood_group). Recording
        // one here confirms nothing.
        if (detectedBloodGroup != null && detectedBloodGroup != patient.bloodGroup) {
          final updatedPatient = patient.copyWith(bloodGroup: detectedBloodGroup);
          await patientCtrl.updatePatient(updatedPatient);
        }

        // Save to normalized lab_results table
        final List<LabResult> structuredResults = [];
        final saveTime = DateTime.now();

        for (final orderedTest in existingRequest!.tests) {
          final catalogMatch = _catalog.firstWhereOrNull(
            (c) =>
                c.code.toLowerCase() == orderedTest.toLowerCase() ||
                c.name.toLowerCase() == orderedTest.toLowerCase() ||
                orderedTest.toLowerCase().contains(c.code.toLowerCase()),
          );
          if (catalogMatch != null && catalogMatch.components.isNotEmpty) {
            for (final comp in catalogMatch.components) {
              final val = labComponentValue(
                catalogCode: catalogMatch.code,
                orderedTest: orderedTest,
                componentCode: comp.code,
                cbc: cbcCtrls,
                lytes: lyteCtrls,
                values: testValueCtrls,
              );
              if (val != null && val.isNotEmpty && val != 'N/A' && val != 'NA') {
                final numVal = double.tryParse(val);
                structuredResults.add(LabResult(
                  id: 'res_${saveTime.microsecondsSinceEpoch}_${comp.code}',
                  actionId: existingRequest!.id,
                  patientId: encounter.patientId,
                  encounterId: encounter.id,
                  componentId: comp.id,
                  componentCode: comp.code,
                  componentName: comp.name,
                  unit: comp.unit,
                  numericValue: numVal,
                  textValue: val,
                  refRangeLow: comp.refRangeLow,
                  refRangeHigh: comp.refRangeHigh,
                  refRangeText: comp.displayRefRange,
                  flag: comp.evaluateFlag(numVal, gender: patient.gender.name),
                  technicianNotes: notes.isNotEmpty ? notes : null,
                  reportedAt: saveTime,
                  createdAt: saveTime,
                ));
              }
            }
          } else {
            final val = testValueCtrls[orderedTest]?.text.trim() ?? '';
            if (val.isNotEmpty && val != 'N/A') {
              final numVal = double.tryParse(val);
              structuredResults.add(LabResult(
                id: 'res_${saveTime.microsecondsSinceEpoch}_${orderedTest.hashCode}',
                actionId: existingRequest!.id,
                patientId: encounter.patientId,
                encounterId: encounter.id,
                componentCode: orderedTest.toLowerCase().replaceAll(' ', '_'),
                componentName: orderedTest,
                numericValue: numVal,
                textValue: val,
                flag: LabResultFlag.normal,
                technicianNotes: notes.isNotEmpty ? notes : null,
                reportedAt: saveTime,
                createdAt: saveTime,
              ));
            }
          }
        }

        if (structuredResults.isNotEmpty) {
          try {
            await ServiceProvider.to.db.saveLabResults(
              actionId: existingRequest!.id,
              results: structuredResults,
              technicianNotes: notes.isNotEmpty ? notes : null,
            );
          } catch (e) {
            // The values still reach the order below, as text; what is lost
            // is each value on its own, with its flag. Say so: this used to
            // be swallowed, and no structured result was ever saved.
            AppToast.warning(
              'Results saved without their flags',
              'The values are on the request, but not as individual results, '
                  'so no value is flagged high or low. $e',
            );
          }
        }

        final updatedReq = LabActionOrder(
          id: existingRequest!.id,
          patientId: encounter.patientId,
          encounterId: encounter.id,
          planId: existingRequest!.planId,
          diagnosisId: existingRequest!.diagnosisId,
          requestedBy: existingRequest!.requestedBy,
          requestedById: existingRequest!.requestedById,
          createdAt: existingRequest!.createdAt,
          updatedAt: DateTime.now(),
          priority: existingRequest!.priority,
          status: 'completed',
          tests: existingRequest!.tests,
          specimenSource: existingRequest!.specimenSource,
          clinicalNotes: existingRequest!.clinicalNotes,
          result: generalResults.isNotEmpty ? generalResults : null,
          testResults: resultsMap,
          technicianNotes: notes.isNotEmpty ? notes : null,
          completedAt: DateTime.now(),
          attachments: attachments,
        );

        await patientCtrl.updateLabRequest(updatedReq);

        if (mounted) {
          Navigator.of(context).pop();
        }
      } finally {
        if (mounted) {
          setState(() => _isSaving = false);
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Scaffold(
      appBar: AppBar(
        title: Text(isRequestingMode ? 'Request Laboratory Tests' : 'Lab Order & Results'),
        centerTitle: false,
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 16.0),
            child: ElevatedButton.icon(
              onPressed: _isSaving ? null : _submitForm,
              icon: _isSaving
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                    )
                  : const Icon(LucideIcons.check, size: 16),
              label: Text(isRequestingMode ? 'Submit Order' : 'Save Results'),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF0D9488),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              ),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 850),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Header Patient Summary Card
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: const Color(0xFF0D9488).withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: const Color(0xFF0D9488).withValues(alpha: 0.25),
                      ),
                    ),
                    child: Row(
                      children: [
                        const CircleAvatar(
                          backgroundColor: Color(0xFF0D9488),
                          foregroundColor: Colors.white,
                          radius: 20,
                          child: Icon(LucideIcons.flaskConical, size: 20),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Text(
                                    patient.name,
                                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                                  ),
                                  if (patient.bloodGroup != null && patient.bloodGroup!.isNotEmpty) ...[
                                    const SizedBox(width: 8),
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFEF4444).withValues(alpha: 0.15),
                                        borderRadius: BorderRadius.circular(12),
                                        border: Border.all(color: const Color(0xFFEF4444).withValues(alpha: 0.3)),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          const Icon(LucideIcons.droplet, size: 11, color: Color(0xFFEF4444)),
                                          const SizedBox(width: 3),
                                          // Reported, not confirmed: this is a
                                          // free-text field parsed from one
                                          // result. The blood bank issues on
                                          // patient_blood_groups and the
                                          // two-sample rule, which this has
                                          // never been through, so it must not
                                          // read as though it settles anything.
                                          Text(
                                            'Reported group: ${patient.bloodGroup} · not confirmed',
                                            style: const TextStyle(
                                              color: Color(0xFFEF4444),
                                              fontSize: 11,
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'ICRC ID: ${encounter.icrcId ?? "N/A"}  •  ${encounter.type.name.toUpperCase()}',
                                style: const TextStyle(fontSize: 12, color: Colors.grey),
                              ),
                            ],
                          ),
                        ),
                        if (existingRequest != null)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(
                              color: existingRequest!.isCompleted ? const Color(0xFF10B981) : Colors.orange,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              existingRequest!.isCompleted ? 'COMPLETED' : 'PENDING',
                              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.white),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 24),

                  if (isRequestingMode) ...[
                    // Requesting Mode: Test Selection Card
                    Card(
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: BorderSide(
                          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
                        ),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Select Laboratory Tests to Order',
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.bold,
                                color: Color(0xFF0D9488),
                              ),
                            ),
                            const Divider(height: 24),
                            if (_isLoadingCatalog)
                              const Padding(
                                padding: EdgeInsets.all(16.0),
                                child: Center(
                                  child: SizedBox(
                                    width: 24,
                                    height: 24,
                                    child: CircularProgressIndicator(strokeWidth: 2),
                                  ),
                                ),
                              )
                            else if (_catalog.isNotEmpty)
                              ...() {
                                final grouped = <String, List<LabTest>>{};
                                for (final t in _catalog) {
                                  grouped.putIfAbsent(t.category, () => []).add(t);
                                }
                                return grouped.entries.map((entry) {
                                  final categoryName = entry.key;
                                  final tests = entry.value;

                                  return Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Padding(
                                        padding: const EdgeInsets.only(top: 12, bottom: 6),
                                        child: Text(
                                          categoryName,
                                          style: const TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.bold,
                                            color: Color(0xFF0D9488),
                                          ),
                                        ),
                                      ),
                                      Wrap(
                                        spacing: 8,
                                        runSpacing: 8,
                                        children: tests.map((test) {
                                          return Obx(() {
                                            final isChecked = selectedTests.contains(test.code) ||
                                                selectedTests.contains(test.name);
                                            return FilterChip(
                                              avatar: test.isSendOut
                                                  ? const Icon(LucideIcons.truck, size: 13, color: Color(0xFFD97706))
                                                  : null,
                                              label: Row(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  Text(test.name, style: const TextStyle(fontSize: 12)),
                                                  if (test.isSendOut) ...[
                                                    const SizedBox(width: 5),
                                                    Container(
                                                      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                                                      decoration: BoxDecoration(
                                                        color: const Color(0xFFD97706).withValues(alpha: 0.15),
                                                        borderRadius: BorderRadius.circular(4),
                                                        border: Border.all(
                                                          color: const Color(0xFFD97706).withValues(alpha: 0.4),
                                                        ),
                                                      ),
                                                      child: const Text(
                                                        'Send-Out',
                                                        style: TextStyle(
                                                          fontSize: 9,
                                                          fontWeight: FontWeight.bold,
                                                          color: Color(0xFFD97706),
                                                        ),
                                                      ),
                                                    ),
                                                  ],
                                                ],
                                              ),
                                              selected: isChecked,
                                              selectedColor: const Color(0xFF0D9488).withValues(alpha: 0.2),
                                              checkmarkColor: const Color(0xFF0D9488),
                                              onSelected: (val) {
                                                if (val) {
                                                  selectedTests.add(test.code);
                                                } else {
                                                  selectedTests.remove(test.code);
                                                  selectedTests.remove(test.name);
                                                }
                                              },
                                            );
                                          });
                                        }).toList(),
                                      ),
                                      const SizedBox(height: 8),
                                    ],
                                  );
                                });
                              }()
                            else
                              ...labCategories.entries.map((entry) {
                                final categoryName = entry.key;
                                final tests = entry.value;

                                return Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Padding(
                                      padding: const EdgeInsets.only(top: 12, bottom: 6),
                                      child: Text(
                                        categoryName,
                                        style: const TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.bold,
                                          color: Color(0xFF0D9488),
                                        ),
                                      ),
                                    ),
                                    Wrap(
                                      spacing: 8,
                                      runSpacing: 8,
                                      children: tests.map((test) {
                                        return Obx(() {
                                          final isChecked = selectedTests.contains(test);
                                          return FilterChip(
                                            label: Text(test, style: const TextStyle(fontSize: 12)),
                                            selected: isChecked,
                                            selectedColor: const Color(0xFF0D9488).withValues(alpha: 0.2),
                                            checkmarkColor: const Color(0xFF0D9488),
                                            onSelected: (val) {
                                              if (val) {
                                                selectedTests.add(test);
                                              } else {
                                                selectedTests.remove(test);
                                              }
                                            },
                                          );
                                        });
                                      }).toList(),
                                    ),
                                    const SizedBox(height: 8),
                                  ],
                                );
                              }),
                            const SizedBox(height: 16),
                            TextField(
                              controller: customTestCtrl,
                              decoration: const InputDecoration(
                                labelText: 'Other Laboratory Tests / Clinical Notes',
                                hintText: 'e.g. Thyroid Panel, Blood Type & Crossmatch',
                                border: OutlineInputBorder(),
                              ),
                              maxLines: 2,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ] else ...[
                    // Results Submission & View Card
                    Card(
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: BorderSide(
                          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
                        ),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                const Text(
                                  'Test Values & Structured Results',
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.bold,
                                    color: Color(0xFF0D9488),
                                  ),
                                ),
                                TextButton.icon(
                                  onPressed: () {
                                    setState(() {
                                      for (final test in existingRequest!.tests) {
                                        final ctrl = testValueCtrls[test];
                                        if (ctrl != null && ctrl.text.trim().isEmpty) {
                                          ctrl.text = 'N/A';
                                        }
                                      }
                                    });
                                  },
                                  icon: const Icon(LucideIcons.ban, size: 14),
                                  label: const Text('Mark Unset as N/A', style: TextStyle(fontSize: 12)),
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Requested: ${DateFormat('yyyy-MM-dd HH:mm').format(existingRequest!.timestamp)}',
                              style: const TextStyle(fontSize: 12, color: Colors.grey),
                            ),
                            const Divider(height: 24),

                            if (existingRequest!.tests.isNotEmpty) ...[
                              ...existingRequest!.tests.where((t) => !_isElectrolyteTest(t)).map((test) {
                                testValueCtrls.putIfAbsent(
                                  test,
                                  () => TextEditingController(text: existingRequest!.testResults[test] ?? ''),
                                );
                                final isBloodGroupTest = test.toLowerCase().contains('blood group') ||
                                    test.toLowerCase().contains('blood type') ||
                                    test.toLowerCase().contains('abo');
                                final isCbcTest = test.toLowerCase().contains('cbc') ||
                                    test.toLowerCase().contains('complete blood count') ||
                                    test.toLowerCase().contains('full blood count') ||
                                    test.toLowerCase().contains('fbc');

                                return Container(
                                  margin: const EdgeInsets.only(bottom: 16),
                                  padding: const EdgeInsets.all(14),
                                  decoration: BoxDecoration(
                                    color: isDark ? Colors.black12 : Colors.grey.shade50,
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(
                                      color: isDark ? Colors.white10 : Colors.grey.shade200,
                                    ),
                                  ),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                        children: [
                                          Text(
                                            test,
                                            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                                          ),
                                          OutlinedButton.icon(
                                            onPressed: () {
                                              setState(() {
                                                final ctrl = testValueCtrls[test];
                                                if (ctrl != null) {
                                                  if (ctrl.text == 'N/A' || ctrl.text == 'NA') {
                                                    ctrl.text = '';
                                                  } else {
                                                    ctrl.text = 'N/A';
                                                  }
                                                }
                                              });
                                            },
                                            icon: const Icon(LucideIcons.ban, size: 13),
                                            label: Text(
                                              (testValueCtrls[test]?.text == 'N/A' || testValueCtrls[test]?.text == 'NA')
                                                  ? 'Remove N/A'
                                                  : 'Tag N/A',
                                              style: const TextStyle(fontSize: 12),
                                            ),
                                            style: OutlinedButton.styleFrom(
                                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                              minimumSize: Size.zero,
                                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 8),
                                      if (isBloodGroupTest) ...[
                                        _buildBloodGroupSelector(test, isDark),
                                        const SizedBox(height: 8),
                                      ],
                                      if (isCbcTest) ...[
                                        _buildCbcDetailForm(test, isDark),
                                        const SizedBox(height: 8),
                                      ],
                                      TextField(
                                        controller: testValueCtrls[test],
                                        decoration: InputDecoration(
                                          labelText: 'Result / Summary for $test',
                                          hintText: isBloodGroupTest
                                              ? 'e.g. A, Rh +ve or O+'
                                              : (isCbcTest ? 'Auto-generated from fields above or custom text...' : 'Enter numerical value or findings...'),
                                          border: const OutlineInputBorder(),
                                          isDense: true,
                                        ),
                                      ),
                                    ],
                                  ),
                                );
                              }),

                              // Grouped Electrolytes Single Section Card
                              if (existingRequest!.tests.any(_isElectrolyteTest))
                                _buildGroupedElectrolytesSection(
                                  existingRequest!.tests.where(_isElectrolyteTest).toList(),
                                  isDark,
                                ),
                            ],
                            const SizedBox(height: 8),
                            TextField(
                              controller: resultSummaryCtrl,
                              maxLines: 3,
                              decoration: const InputDecoration(
                                labelText: 'General Clinical Findings / Summary',
                                hintText: 'Enter general laboratory findings or summary remarks...',
                                border: OutlineInputBorder(),
                              ),
                            ),
                            const SizedBox(height: 16),
                            TextField(
                              controller: techNotesCtrl,
                              maxLines: 2,
                              decoration: const InputDecoration(
                                labelText: 'Technician Notes (Optional)',
                                hintText: 'e.g. sample repeated, hemolyzed sample...',
                                border: OutlineInputBorder(),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 20),

                  // Attachments Card
                  Card(
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                      side: BorderSide(
                        color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
                      ),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: AttachmentSection(
                        attachments: attachments,
                        title: 'Lab PDF Reports & Scanned Documents',
                        onAttachmentsChanged: (urls) {
                          setState(() {
                            attachments = urls;
                          });
                        },
                      ),
                    ),
                  ),
                  const SizedBox(height: 32),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBloodGroupSelector(String testName, bool isDark) {
    final ctrl = testValueCtrls[testName];
    final currentText = ctrl?.text ?? '';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Blood Group & Rh Type Quick Selector:',
          style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF0D9488)),
        ),
        const SizedBox(height: 8),
        // ABO Group Choices
        Row(
          children: [
            const Text('ABO Group:', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.grey)),
            const SizedBox(width: 8),
            Wrap(
              spacing: 6,
              children: ['A', 'B', 'AB', 'O'].map((abo) {
                final isSelected = currentText.startsWith(abo) &&
                    (currentText.length == abo.length || currentText[abo.length] == ',' || currentText[abo.length] == ' ');
                return ChoiceChip(
                  label: Text(abo, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                  selected: isSelected,
                  selectedColor: const Color(0xFF0D9488).withValues(alpha: 0.2),
                  onSelected: (val) {
                    setState(() {
                      if (ctrl != null) {
                        String currentRh = '';
                        if (currentText.contains('Rh +ve')) {
                          currentRh = 'Rh +ve';
                        } else if (currentText.contains('Rh -ve')) {
                          currentRh = 'Rh -ve';
                        }

                        if (val) {
                          ctrl.text = currentRh.isNotEmpty ? '$abo, $currentRh' : abo;
                        } else {
                          ctrl.text = currentRh;
                        }
                      }
                    });
                  },
                );
              }).toList(),
            ),
          ],
        ),
        const SizedBox(height: 8),
        // Rh Factor Choices
        Row(
          children: [
            const Text('Rh Factor: ', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.grey)),
            const SizedBox(width: 8),
            Wrap(
              spacing: 6,
              children: ['Rh +ve', 'Rh -ve'].map((rh) {
                final isSelected = currentText.contains(rh);
                return ChoiceChip(
                  label: Text(rh, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                  selected: isSelected,
                  selectedColor: const Color(0xFF0D9488).withValues(alpha: 0.2),
                  onSelected: (val) {
                    setState(() {
                      if (ctrl != null) {
                        String currentAbo = '';
                        for (final a in ['AB', 'A', 'B', 'O']) {
                          if (currentText.startsWith(a) &&
                              (currentText.length == a.length || currentText[a.length] == ',' || currentText[a.length] == ' ')) {
                            currentAbo = a;
                            break;
                          }
                        }

                        if (val) {
                          ctrl.text = currentAbo.isNotEmpty ? '$currentAbo, $rh' : rh;
                        } else {
                          ctrl.text = currentAbo;
                        }
                      }
                    });
                  },
                );
              }).toList(),
            ),
          ],
        ),
        const SizedBox(height: 8),
        // Quick Presets
        Wrap(
          spacing: 6,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            const Text('Presets: ', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.grey)),
            ...['A+', 'A-', 'B+', 'B-', 'AB+', 'AB-', 'O+', 'O-', 'N/A'].map((preset) {
              final isSelected = currentText.trim() == preset ||
                  (preset == 'N/A' && (currentText.trim() == 'N/A' || currentText.trim() == 'NA'));
              return ActionChip(
                label: Text(preset, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                backgroundColor: isSelected ? const Color(0xFF0D9488).withValues(alpha: 0.2) : null,
                side: isSelected ? const BorderSide(color: Color(0xFF0D9488), width: 1.5) : null,
                onPressed: () {
                  setState(() {
                    if (ctrl != null) {
                      if (preset == 'N/A') {
                        ctrl.text = 'N/A';
                      } else {
                        final abo = preset.substring(0, preset.length - 1);
                        final sign = preset.endsWith('+') ? 'Rh +ve' : 'Rh -ve';
                        ctrl.text = '$abo, $sign';
                      }
                    }
                  });
                },
              );
            }),
          ],
        ),
      ],
    );
  }

  Widget _buildCbcDetailForm(String testName, bool isDark) {
    return Container(
      margin: const EdgeInsets.only(top: 8, bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.teal.shade50.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: const Color(0xFF0D9488).withValues(alpha: 0.3),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Row(
                children: [
                  Icon(LucideIcons.binary, size: 14, color: Color(0xFF0D9488)),
                  SizedBox(width: 6),
                  Text(
                    'Complete Blood Count (CBC) Detailed Parameters',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF0D9488),
                    ),
                  ),
                ],
              ),
              Wrap(
                spacing: 6,
                children: [
                  TextButton(
                    onPressed: () {
                      setState(() {
                        _getCbcCtrl(testName, 'wbc').text = '7.0';
                        _getCbcCtrl(testName, 'rbc').text = '4.8';
                        _getCbcCtrl(testName, 'hb').text = '14.0';
                        _getCbcCtrl(testName, 'hct').text = '42';
                        _getCbcCtrl(testName, 'mcv').text = '88';
                        _getCbcCtrl(testName, 'mch').text = '29';
                        _getCbcCtrl(testName, 'mchc').text = '33';
                        _getCbcCtrl(testName, 'plt').text = '250';
                        _getCbcCtrl(testName, 'neuts').text = '60';
                        _getCbcCtrl(testName, 'lymps').text = '30';
                        _getCbcCtrl(testName, 'monos').text = '6';
                        _getCbcCtrl(testName, 'eos').text = '3';
                        _getCbcCtrl(testName, 'basos').text = '1';
                        _syncCbcSummaryText(testName);
                      });
                    },
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: const Text('Preset Normal', style: TextStyle(fontSize: 11)),
                  ),
                  TextButton(
                    onPressed: () {
                      setState(() {
                        for (final k in ['wbc', 'rbc', 'hb', 'hct', 'mcv', 'mch', 'mchc', 'plt', 'neuts', 'lymps', 'monos', 'eos', 'basos']) {
                          _getCbcCtrl(testName, k).clear();
                        }
                        testValueCtrls[testName]?.clear();
                      });
                    },
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: const Text('Clear', style: TextStyle(fontSize: 11, color: Colors.grey)),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),
          // Main Indices Grid
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              _buildCbcInputField(testName, 'wbc', 'WBC', '10³/µL', 'Ref: 4.5-11.0'),
              _buildCbcInputField(testName, 'rbc', 'RBC', '10⁶/µL', 'Ref: 4.2-5.9'),
              _buildCbcInputField(testName, 'hb', 'Hb / Hgb', 'g/dL', 'Ref: 12.0-17.5'),
              _buildCbcInputField(testName, 'hct', 'HCT / PCV', '%', 'Ref: 37-52%'),
              _buildCbcInputField(testName, 'mcv', 'MCV', 'fL', 'Ref: 80-100'),
              _buildCbcInputField(testName, 'mch', 'MCH', 'pg', 'Ref: 27-34'),
              _buildCbcInputField(testName, 'mchc', 'MCHC', 'g/dL', 'Ref: 32-36'),
              _buildCbcInputField(testName, 'plt', 'Platelets (PLT)', '10³/µL', 'Ref: 150-450'),
            ],
          ),
          const SizedBox(height: 12),
          const Text(
            'WBC Differential Count (%):',
            style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.grey),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              _buildCbcInputField(testName, 'neuts', 'Neutrophils', '%', '40-75%'),
              _buildCbcInputField(testName, 'lymps', 'Lymphocytes', '%', '20-45%'),
              _buildCbcInputField(testName, 'monos', 'Monocytes', '%', '2-10%'),
              _buildCbcInputField(testName, 'eos', 'Eosinophils', '%', '1-6%'),
              _buildCbcInputField(testName, 'basos', 'Basophils', '%', '0-2%'),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildCbcInputField(
    String testName,
    String key,
    String label,
    String unit,
    String refRange,
  ) {
    return SizedBox(
      width: 140,
      child: TextField(
        controller: _getCbcCtrl(testName, key),
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        onChanged: (_) {
          setState(() {
            _syncCbcSummaryText(testName);
          });
        },
        decoration: InputDecoration(
          labelText: label,
          suffixText: unit,
          helperText: refRange,
          helperStyle: const TextStyle(fontSize: 9, color: Colors.grey),
          border: const OutlineInputBorder(),
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        ),
      ),
    );
  }

  Widget _buildGroupedElectrolytesSection(List<String> lyteTests, bool isDark) {
    final primaryLyteTest = lyteTests.first;
    for (final t in lyteTests) {
      testValueCtrls.putIfAbsent(
        t,
        () => TextEditingController(text: existingRequest!.testResults[t] ?? ''),
      );
    }
    final isAllNa = lyteTests.every((t) =>
        testValueCtrls[t]?.text == 'N/A' || testValueCtrls[t]?.text == 'NA');

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.amber.shade50.withValues(alpha: 0.3),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: Colors.amber.shade700.withValues(alpha: 0.4),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(LucideIcons.zap, size: 16, color: Colors.amber.shade800),
                        const SizedBox(width: 6),
                        const Text(
                          'Serum Electrolytes (Grouped Section)',
                          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Requested Analytes: ${lyteTests.join(", ")}',
                      style: const TextStyle(fontSize: 11, color: Colors.grey),
                    ),
                  ],
                ),
              ),
              OutlinedButton.icon(
                onPressed: () {
                  setState(() {
                    for (final t in lyteTests) {
                      final ctrl = testValueCtrls[t];
                      if (ctrl != null) {
                        if (isAllNa) {
                          ctrl.text = '';
                        } else {
                          ctrl.text = 'N/A';
                        }
                      }
                    }
                  });
                },
                icon: const Icon(LucideIcons.ban, size: 13),
                label: Text(
                  isAllNa ? 'Remove N/A' : 'Tag N/A',
                  style: const TextStyle(fontSize: 12),
                ),
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          _buildElectrolytesDetailForm(lyteTests, isDark),
          const SizedBox(height: 8),
          TextField(
            controller: testValueCtrls[primaryLyteTest],
            onChanged: (val) {
              for (final t in lyteTests) {
                testValueCtrls[t]?.text = val;
              }
            },
            decoration: const InputDecoration(
              labelText: 'Combined Result Summary for Serum Electrolytes',
              hintText: 'Auto-generated from electrolyte fields above or custom text...',
              border: OutlineInputBorder(),
              isDense: true,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildElectrolytesDetailForm(List<String> lyteTests, bool isDark) {
    final primaryKey = lyteTests.first;
    final combinedLower = lyteTests.map((t) => t.toLowerCase()).join(' ');
    final isFullPanel = combinedLower.contains('full') || combinedLower.contains('panel') || combinedLower.contains('electrolytes');

    final showNa = isFullPanel || combinedLower.contains('na') || combinedLower.contains('sodium');
    final showK = isFullPanel || combinedLower.contains('k') || combinedLower.contains('potassium');
    final showCl = isFullPanel || combinedLower.contains('cl') || combinedLower.contains('chloride');
    final showHco3 = isFullPanel || combinedLower.contains('hco3') || combinedLower.contains('bicarbonate');
    final showCa = isFullPanel || combinedLower.contains('ca') || combinedLower.contains('calcium');
    final showMg = isFullPanel || combinedLower.contains('mg') || combinedLower.contains('magnesium');
    final showPo4 = isFullPanel || combinedLower.contains('po4') || combinedLower.contains('phosphate');

    return Container(
      margin: const EdgeInsets.only(top: 8, bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.amber.shade50.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: Colors.amber.shade700.withValues(alpha: 0.4),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Icon(LucideIcons.zap, size: 14, color: Colors.amber.shade800),
                  const SizedBox(width: 6),
                  Text(
                    'Serum Electrolytes Grouped Form',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: Colors.amber.shade900,
                    ),
                  ),
                ],
              ),
              Wrap(
                spacing: 6,
                children: [
                  TextButton(
                    onPressed: () {
                      setState(() {
                        if (showNa) _getLyteCtrl(primaryKey, 'na').text = '140';
                        if (showK) _getLyteCtrl(primaryKey, 'k').text = '4.2';
                        if (showCl) _getLyteCtrl(primaryKey, 'cl').text = '102';
                        if (showHco3) _getLyteCtrl(primaryKey, 'hco3').text = '24';
                        if (showCa) _getLyteCtrl(primaryKey, 'ca').text = '9.5';
                        if (showMg) _getLyteCtrl(primaryKey, 'mg').text = '2.0';
                        if (showPo4) _getLyteCtrl(primaryKey, 'po4').text = '3.5';
                        _syncElectrolytesSummaryText(primaryKey);
                      });
                    },
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: const Text('Preset Normal', style: TextStyle(fontSize: 11)),
                  ),
                  TextButton(
                    onPressed: () {
                      setState(() {
                        for (final k in ['na', 'k', 'cl', 'hco3', 'ca', 'mg', 'po4']) {
                          _getLyteCtrl(primaryKey, k).clear();
                        }
                        for (final t in lyteTests) {
                          testValueCtrls[t]?.clear();
                        }
                      });
                    },
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: const Text('Clear', style: TextStyle(fontSize: 11, color: Colors.grey)),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              if (showNa) _buildLyteInputField(primaryKey, 'na', 'Sodium (Na+)', 'mmol/L', 'Ref: 135-145'),
              if (showK) _buildLyteInputField(primaryKey, 'k', 'Potassium (K+)', 'mmol/L', 'Ref: 3.5-5.0'),
              if (showCl) _buildLyteInputField(primaryKey, 'cl', 'Chloride (Cl-)', 'mmol/L', 'Ref: 98-107'),
              if (showHco3) _buildLyteInputField(primaryKey, 'hco3', 'Bicarbonate (HCO3)', 'mmol/L', 'Ref: 22-29'),
              if (showCa) _buildLyteInputField(primaryKey, 'ca', 'Calcium (Ca2+)', 'mg/dL', 'Ref: 8.5-10.5'),
              if (showMg) _buildLyteInputField(primaryKey, 'mg', 'Magnesium (Mg2+)', 'mg/dL', 'Ref: 1.7-2.2'),
              if (showPo4) _buildLyteInputField(primaryKey, 'po4', 'Phosphate (PO4)', 'mg/dL', 'Ref: 2.5-4.5'),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildLyteInputField(
    String testName,
    String key,
    String label,
    String unit,
    String refRange,
  ) {
    return SizedBox(
      width: 145,
      child: TextField(
        controller: _getLyteCtrl(testName, key),
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        onChanged: (_) {
          setState(() {
            _syncElectrolytesSummaryText(testName);
          });
        },
        decoration: InputDecoration(
          labelText: label,
          suffixText: unit,
          helperText: refRange,
          helperStyle: const TextStyle(fontSize: 9, color: Colors.grey),
          border: const OutlineInputBorder(),
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        ),
      ),
    );
  }
}
