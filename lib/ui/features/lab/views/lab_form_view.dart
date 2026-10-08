import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../app/routes/app_routes.dart';
import '../../dashboard/controllers/dashboard_controller.dart';
import '../../../../data/models/patient.dart';
import '../../../../data/models/blood_compatibility.dart';
import '../../../../data/models/blood_unit.dart';
import '../../../../data/models/clinical_service.dart';
import '../../../../data/models/clinical_action_models.dart';
import '../../../../data/models/lab_models.dart';
import '../../../../data/models/lab_worklist.dart';
import '../../../../data/services/database_service.dart';
import '../../../../data/services/service_provider.dart';
import '../../auth/controllers/auth_controller.dart';
import '../../patient/controllers/patient_controller.dart';
import '../../patient/widgets/order_reason_dialog.dart';
import '../../../widgets/attachment_section.dart';
import 'package:icrc_fieldhospital/ui/design_system/design_system.dart';
import '../../workspace/widgets/workspace_back.dart';
import '../../dashboard/widgets/lab_specimen_print.dart';

/// The value entered for [componentCode] of [orderedTest], from the field the
/// form keeps it in.
///
/// Every catalog test has a field per parameter, keyed `<test>_<code>`, or
/// under the catalog's own code when the test was ordered by another name
/// ("Full Blood Count" for CBC). One rule for every test: the blood count and
/// the electrolytes used to have their own maps, and the electrolytes were
/// missed, so potassium - the value most often critical - was never saved
/// with a flag.
@visibleForTesting
String? labComponentValue({
  required String catalogCode,
  required String orderedTest,
  required String componentCode,
  required Map<String, TextEditingController> values,
}) {
  final own = values['${orderedTest}_$componentCode']?.text.trim();
  if (own != null && own.isNotEmpty) return own;
  return values['${catalogCode}_$componentCode']?.text.trim();
}

/// "ALT: 42 U/L | AST: 38 U/L": the test's parameters as one line, for the
/// request's plain-text values. Empty when nothing has been entered.
@visibleForTesting
String labComponentSummary(LabTest test, Map<String, String> valuesByCode) =>
    test.summaryLine(valuesByCode);

/// Reads a summary line back into values by parameter code: the reverse of
/// [labComponentSummary], and lenient enough for the lines older versions
/// of the form wrote ("Hb: 9.2 g/dL", "Diff: Neut: 60%, Lymp: 30%").
///
/// A pair is matched to a parameter by its short name, its code, or its
/// full name, ignoring case; the value keeps only what a number needs, or
/// the whole text for a non-numeric parameter.
@visibleForTesting
Map<String, String> labParseSummary(LabTest test, String summary) =>
    test.parseSummaryLine(summary);

@visibleForTesting
String labShortName(String name) => LabTest.shortName(name);

/// Whether [test] answers the picker's query: by name, code, category, or
/// one of its parameters, so "potassium" finds the electrolytes panel.
@visibleForTesting
bool labTestMatchesQuery(LabTest test, String q) {
  if (test.name.toLowerCase().contains(q) ||
      test.code.toLowerCase().contains(q) ||
      test.category.toLowerCase().contains(q) ||
      (test.subcategory?.toLowerCase().contains(q) ?? false)) {
    return true;
  }
  return test.components.any(
    (c) => c.name.toLowerCase().contains(q) || c.code.toLowerCase() == q,
  );
}

/// The free-text orders as separate tests: one per line or comma, trimmed,
/// blanks dropped. "Vitamin D, ferritin" is two orders, not one.
@visibleForTesting
List<String> labSplitCustomTests(String text) => [
      for (final t in text.split(RegExp(r'[\n,;]')))
        if (t.trim().isNotEmpty) t.trim(),
    ];

/// The specimen the selected tests need, for the order: one type, or the
/// distinct types joined, so the person drawing knows which tubes.
@visibleForTesting
String? labSpecimenFor(Iterable<String> selected, Iterable<LabTest> catalog) {
  final types = <String>{};
  for (final s in selected) {
    final t = LabTest.forOrderedTest(s, catalog);
    if (t != null && t.specimenType.trim().isNotEmpty) types.add(t.specimenType.trim());
  }
  return types.isEmpty ? null : types.join('; ');
}

class LabFormView extends StatefulWidget {
  final Map<String, dynamic>? extra;
  final String? requestId;
  const LabFormView({super.key, this.extra, this.requestId});

  @override
  State<LabFormView> createState() => _LabFormViewState();
}

class _LabFormViewState extends State<LabFormView> {
  static const _accent = Color(0xFF0D9488);

  late final Patient patient;
  late final ClinicalService encounter;
  /// The order as the form last saw it. Not final: a draft save keeps the
  /// form open on the order it just updated.
  late LabActionOrder? existingRequest;
  late final bool isRequestingMode;

  final selectedTests = <String>[].obs;
  final customTestCtrl = TextEditingController();
  final clinicalNotesCtrl = TextEditingController();
  final specimenSourceCtrl = TextEditingController();
  final resultSummaryCtrl = TextEditingController();
  final techNotesCtrl = TextEditingController();

  /// Narrows the ordering chips: with sixty-odd tests the wall needs a search.
  final pickerQueryCtrl = TextEditingController();

  /// The test's own line, keyed by the ordered test, and one field per
  /// parameter keyed `<test>_<code>`; see [labComponentValue].
  final Map<String, TextEditingController> testValueCtrls = {};

  ActionPriority priority = ActionPriority.routine;
  bool _specimenEdited = false;

  List<LabTest> _catalog = [];
  bool _isLoadingCatalog = true;

  List<String> attachments = [];
  bool isInitialized = false;
  bool _isSaving = false;

  /// The request named in the URL, while the lists it is looked up in are
  /// still loading. Opened from the address bar, the form arrives with no
  /// patient or request in hand, only an id; it used to give up at once and
  /// show a blank ordering form for "Unknown Patient".
  String? _pendingRequestId;
  bool _lookupTimedOut = false;
  Timer? _lookupTimer;

  /// The registered database, or the provider's when nothing is registered.
  DatabaseService get _db =>
      Get.isRegistered<DatabaseService>() ? Get.find<DatabaseService>() : ServiceProvider.to.db;

  /// The patient's age on the day, for the reference range that applies.
  int get _ageDays => DateTime.now().difference(patient.dateOfBirth).inDays;

  String get _gender => patient.gender.name;

  /// The ordered tests the technician has marked preliminary.
  Set<String> _preliminary = {};

  /// The fields a saved draft filled when the form opened. The published
  /// values loaded after it must not overwrite them.
  Set<String> _draftKeys = {};

  /// Whether a save now closes the order: every ordered test has a value and
  /// none is preliminary. An order already complete stays complete when its
  /// results are amended.
  bool get _willComplete {
    final request = existingRequest;
    if (request == null) return false;
    if (request.isCompleted) return true;
    final tests = request.tests;
    if (tests.isEmpty) return false;
    return tests.every(_isResulted) &&
        !tests.any((t) => _preliminary.contains(t) && _hasValue(t));
  }

  /// Whether [test] has anything entered: its value, or for a panel its
  /// summary of the parameters entered so far.
  bool _hasValue(String test) => (testValueCtrls[test]?.text.trim() ?? '').isNotEmpty;

  /// The values entered for each parameter of [panel] on [test].
  Map<String, String> _panelValues(String test, LabTest panel) => {
        for (final c in panel.components) c.code: _componentCtrl(test, c.code).text,
      };

  /// The panel [test] is entered against, parameter by parameter; null when
  /// it takes one value.
  LabTest? _panelFor(String test) {
    final match = LabTest.forOrderedTest(test, _catalog);
    return _usesComponentForm(test, match) ? match : null;
  }

  /// The required parameters of [test] still to enter, when it is a panel
  /// begun and not finished. Marked N/A, a panel is finished.
  List<LabTestComponent> _missingFor(String test) {
    final panel = _panelFor(test);
    if (panel == null || _isNa(test)) return const [];
    final values = _panelValues(test, panel);
    return panel.isBegunNotFinished(values) ? panel.missingRequired(values) : const [];
  }

  bool _isNa(String test) {
    final v = testValueCtrls[test]?.text.trim() ?? '';
    return v == 'N/A' || v == 'NA';
  }

  /// Whether [test] has a result: a value, and for a panel every required
  /// parameter. One parameter of an LFT summarises to a line of text, and
  /// that line used to count as the result - the order completed with two
  /// thirds of the panel never entered.
  bool _isResulted(String test) => _hasValue(test) && _missingFor(test).isEmpty;

  /// A refused specimen has nothing to result until it is drawn again, and a
  /// cancelled or stopped request has nothing to result at all: the form
  /// opened from a link onto one used to file values the server then
  /// refused half-way.
  bool get _isRejectedRequest =>
      !isRequestingMode &&
      ((existingRequest?.isRejected ?? false) || (existingRequest?.isWithdrawn ?? false));

  /// Marks [tests] not run, once the bench has said why; the reason goes in
  /// the laboratory's note. One tap used to set every empty test to N/A,
  /// which counts as a result, and so closed the order with nothing in it.
  Future<void> _markNotRun(List<String> tests) async {
    if (tests.isEmpty) return;
    final reason = await showDialog<String>(
      context: context,
      builder: (_) => OrderReasonDialog.notRun(tests: tests),
    );
    if (reason == null || !mounted) return;
    setState(() {
      for (final test in tests) {
        _testCtrl(test).text = 'N/A';
      }
      final note = 'Not run: ${tests.join(', ')} - $reason.';
      final notes = techNotesCtrl.text.trim();
      techNotesCtrl.text = notes.isEmpty ? note : '$notes\n$note';
    });
  }

  /// The field for [componentCode] of [orderedTest], as [labComponentValue]
  /// reads it back.
  TextEditingController _componentCtrl(String orderedTest, String componentCode) =>
      testValueCtrls.putIfAbsent('${orderedTest}_$componentCode', () => TextEditingController());

  TextEditingController _testCtrl(String orderedTest) => testValueCtrls.putIfAbsent(
        orderedTest,
        () => TextEditingController(text: existingRequest?.testResults[orderedTest] ?? ''),
      );

  /// Writes the test's summary line from its parameters, so the request's
  /// plain-text values read the same way whichever test it is.
  void _syncComponentSummary(String orderedTest, LabTest test) {
    final summary = labComponentSummary(
      test,
      {for (final c in test.components) c.code: _componentCtrl(orderedTest, c.code).text},
    );
    if (summary.isNotEmpty) _testCtrl(orderedTest).text = summary;
  }

  /// Whether [orderedTest] gets one field per catalog parameter. A blood
  /// group keeps its selector, because the blood bank reads that text.
  bool _usesComponentForm(String orderedTest, LabTest? match) =>
      match != null && match.components.isNotEmpty && !_isBloodGroupTest(orderedTest);

  static bool _isBloodGroupTest(String test) => LabTest.isBloodGroupTest(test);

  /// The specimen a grouping on this order came from: the order, and which
  /// draw of it, as a rejected specimen is redrawn on the same order.
  String get _groupingSpecimen {
    final draw = existingRequest!.rejectionHistory.length + 1;
    return 'Lab order ${existingRequest!.id}${draw > 1 ? ' (draw $draw)' : ''}';
  }

  /// Records [grouping] against this order's specimen, or says why not.
  ///
  /// Saving the same result again - an amendment to another test on the
  /// order - finds it already recorded and carries on. A different group
  /// from the same specimen is refused: a determination is never changed,
  /// and a correction is a regroup on a new draw.
  Future<bool> _recordGrouping(({AboGroup abo, RhD rh}) grouping) async {
    final specimen = _groupingSpecimen;
    final groups = await _db.getBloodGroupsStream().first;
    final already = groups.firstWhereOrNull((g) =>
        g.patientId == patient.id &&
        g.specimenId.trim().toLowerCase() == specimen.toLowerCase());
    if (already != null) {
      if (already.abo == grouping.abo && already.rh == grouping.rh) return true;
      AppToast.snackbar(
        'Blood group already recorded',
        'This specimen was grouped ${ReportedBloodGroup.label(already.abo, already.rh)}. '
            'A different group needs a new sample: regroup on a fresh draw.',
      );
      return false;
    }
    try {
      await _db.recordBloodGroup(
        patientId: patient.id,
        abo: grouping.abo,
        rh: grouping.rh,
        specimenId: specimen,
      );
      return true;
    } catch (e) {
      AppToast.snackbar('Blood group not recorded', '$e');
      return false;
    }
  }

  Map<String, dynamic> _args() {
    GoRouterState? routerState;
    try {
      routerState = GoRouterState.of(context);
    } catch (_) {}
    final routerExtra = routerState?.extra as Map<String, dynamic>?;
    final navArgs = ModalRoute.of(context)?.settings.arguments as Map<String, dynamic>?;
    return widget.extra ?? routerExtra ?? navArgs ?? (Get.arguments as Map<String, dynamic>? ?? {});
  }

  String? _requestIdFromPath() {
    GoRouterState? routerState;
    try {
      routerState = GoRouterState.of(context);
    } catch (_) {}
    final id = widget.requestId ?? routerState?.pathParameters['requestId'];
    return id == null || id.isEmpty || id == 'new' ? null : id;
  }

  /// The request [id] names, with its encounter and patient, from what the
  /// controllers hold so far; null until all three have arrived.
  ({LabActionOrder request, ClinicalService encounter, Patient patient})? _lookup(String id) {
    if (!Get.isRegistered<DashboardController>() || !Get.isRegistered<PatientController>()) {
      return null;
    }
    final dashCtrl = Get.find<DashboardController>();
    final patientCtrl = Get.find<PatientController>();
    final request = dashCtrl.allLabRequests.firstWhereOrNull((r) => r.id == id);
    if (request == null) return null;
    // The encounter and patient the app holds, else what the worklist read
    // with the order: an order on an encounter outside the working set, or
    // a patient past the patient list, still opens.
    final encounter = dashCtrl.allEncounters.firstWhereOrNull((e) => e.id == request.encounterId) ??
        LabWorklist.placeholderEncounter(request);
    final patient = labPatientFor(
      request,
      patientCtrl.patients.firstWhereOrNull((p) => p.id == request.patientId),
    );
    if (patient == null) return null;
    return (request: request, encounter: encounter, patient: patient);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (isInitialized || _pendingRequestId != null) return;

    final args = _args();
    final argPatient = args['patient'] as Patient?;
    final argEncounter = args['encounter'] as ClinicalService?;
    final argRequest = args['existingRequest'] as LabActionOrder?;
    final requestId = _requestIdFromPath();

    if ((argPatient == null || argEncounter == null) && requestId != null) {
      final found = _lookup(requestId);
      if (found != null) {
        _initialise(
          patient: found.patient,
          encounter: found.encounter,
          request: found.request,
          requesting: false,
        );
        return;
      }
      // Wait for the lists rather than open a form for nobody. The build
      // watches them; the timer says when to stop hoping.
      _pendingRequestId = requestId;
      _lookupTimer = Timer(const Duration(seconds: 8), () {
        if (mounted && !isInitialized) setState(() => _lookupTimedOut = true);
      });
      return;
    }

    _initialise(
      patient: argPatient,
      encounter: argEncounter,
      request: argRequest,
      requesting: args['isRequestingMode'] as bool? ?? (argRequest == null),
    );
  }

  void _initialise({
    required Patient? patient,
    required ClinicalService? encounter,
    required LabActionOrder? request,
    required bool requesting,
  }) {
    this.patient = patient ??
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

    this.encounter = encounter ??
        ClinicalService(
          id: 'unknown',
          patientId: this.patient.id,
          type: ServiceType.opd,
          timestamp: DateTime.now(),
          createdBy: 'unknown',
        );

    existingRequest = request;
    isRequestingMode = requesting;
    _preliminary = {...?request?.preliminaryTests};

    if (existingRequest != null) {
      selectedTests.assignAll(existingRequest!.tests);
      resultSummaryCtrl.text = existingRequest!.result ?? '';
      techNotesCtrl.text = existingRequest!.technicianNotes ?? '';
      attachments = List<String>.from(existingRequest!.attachments);

      // Nothing is filled in for the bench. A grouping used to start from
      // the group already on the patient's record, so saving it unread
      // filed that group as this specimen's determination - and two such
      // saves "confirmed" a group nobody had tested.
      for (final test in existingRequest!.tests) {
        testValueCtrls[test] = TextEditingController(text: existingRequest!.testResults[test] ?? '');
      }

      // The bench's unpublished work goes over what is published: it is
      // newer, and it is what the technician left the form holding.
      final draft = existingRequest!.draft;
      if (draft != null) {
        for (final e in draft.values.entries) {
          testValueCtrls.putIfAbsent(e.key, () => TextEditingController()).text = e.value;
        }
        _draftKeys = draft.values.keys.toSet();
        resultSummaryCtrl.text = draft.generalResults ?? '';
        techNotesCtrl.text = draft.technicianNotes ?? '';
        attachments = List<String>.from(draft.attachments);
        _preliminary = {...draft.preliminaryTests};
      }
    }

    _pendingRequestId = null;
    _lookupTimer?.cancel();
    isInitialized = true;
    _loadCatalog();
    if (existingRequest != null) {
      _loadExistingResults(existingRequest!.id);
    }
  }

  /// While the request named in the URL is being looked up: a spinner, and
  /// after a while a plain "not found" with a way back. Never an ordering
  /// form for an unknown patient.
  Widget _buildLookup() {
    final id = _pendingRequestId!;
    return Scaffold(
      appBar: AppBar(title: const Text('Lab Result'), centerTitle: false),
      body: Obx(() {
        final found = _lookup(id);
        if (found != null) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted || isInitialized) return;
            setState(() => _initialise(
                  patient: found.patient,
                  encounter: found.encounter,
                  request: found.request,
                  requesting: false,
                ));
          });
        }
        if (_lookupTimedOut) {
          return Center(
            key: const Key('lab-request-not-found'),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(LucideIcons.searchX, size: 40, color: Colors.grey),
                const SizedBox(height: 12),
                const Text('This laboratory request could not be found.',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
                const SizedBox(height: 4),
                Text('Request $id', style: const TextStyle(fontSize: 12, color: Colors.grey)),
                const SizedBox(height: 16),
                OutlinedButton.icon(
                  onPressed: () => context.go(Routes.LAB_PORTAL),
                  icon: const Icon(LucideIcons.arrowLeft, size: 14),
                  label: const Text('Back to the laboratory portal'),
                ),
              ],
            ),
          );
        }
        return const Center(
          key: Key('lab-request-loading'),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(width: 28, height: 28, child: CircularProgressIndicator(strokeWidth: 2)),
              SizedBox(height: 12),
              Text('Opening the request…', style: TextStyle(color: Colors.grey)),
            ],
          ),
        );
      }),
    );
  }

  Future<void> _loadCatalog() async {
    try {
      final items = await _db.getLabCatalog(activeOnly: true);
      final fallbackReason = _db.labCatalogFallbackReason;
      if (mounted) {
        setState(() {
          _catalog = items;
          _isLoadingCatalog = false;
          _loadLegacySummaries();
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

  /// Fills the parameter fields from the request's plain-text lines, for
  /// results entered before each value was kept on its own. A field that
  /// already holds a structured result is left alone.
  void _loadLegacySummaries() {
    for (final test in existingRequest?.tests ?? const <String>[]) {
      final match = LabTest.forOrderedTest(test, _catalog);
      if (!_usesComponentForm(test, match)) continue;
      final parsed = labParseSummary(match!, existingRequest!.testResults[test] ?? '');
      for (final e in parsed.entries) {
        if (_draftKeys.contains('${test}_${e.key}')) continue;
        final ctrl = _componentCtrl(test, e.key);
        if (ctrl.text.isEmpty) ctrl.text = e.value;
      }
    }
  }

  /// Fills each test's parameter fields from the latest structured results.
  Future<void> _loadExistingResults(String actionId) async {
    try {
      final all = await _db.getLabResultsForActionStream(actionId).first;
      final results = LabResult.latestFor(actionId, all);
      if (mounted && results.isNotEmpty) {
        setState(() {
          for (final res in results) {
            final code = res.componentCode.toLowerCase();
            for (final t in existingRequest?.tests ?? const <String>[]) {
              final match = LabTest.forOrderedTest(t, _catalog);
              if (_usesComponentForm(t, match) &&
                  match!.components.any((c) => c.code.toLowerCase() == code) &&
                  !_draftKeys.contains('${t}_$code')) {
                _componentCtrl(t, code).text = res.textValue;
              }
            }
          }
        });
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _lookupTimer?.cancel();
    pickerQueryCtrl.dispose();
    customTestCtrl.dispose();
    clinicalNotesCtrl.dispose();
    specimenSourceCtrl.dispose();
    resultSummaryCtrl.dispose();
    techNotesCtrl.dispose();
    for (final ctrl in testValueCtrls.values) {
      ctrl.dispose();
    }
    super.dispose();
  }

  Color _specimenColor(String? specimen) {
    final s = (specimen ?? '').toLowerCase();
    if (s.contains('edta') || s.contains('whole blood') || s.contains('lavender') || s.contains('purple')) {
      return const Color(0xFF8B5CF6);
    }
    if (s.contains('citrate') || s.contains('coag') || s.contains('blue')) {
      return const Color(0xFF0284C7);
    }
    if (s.contains('serum') || s.contains('sst') || s.contains('gold') || s.contains('clot') || s.contains('red')) {
      return const Color(0xFFD97706);
    }
    if (s.contains('heparin') || s.contains('green')) {
      return const Color(0xFF10B981);
    }
    if (s.contains('urine') || s.contains('stool') || s.contains('fluid')) {
      return const Color(0xFFEAB308);
    }
    return _accent;
  }

  String _elapsedTat(DateTime timestamp) {
    final diff = DateTime.now().difference(timestamp);
    if (diff.inMinutes < 60) {
      return '${diff.inMinutes}m elapsed';
    }
    final hours = diff.inHours;
    final mins = diff.inMinutes % 60;
    return '${hours}h ${mins}m elapsed';
  }

  bool get _hasCriticalValue {
    if (existingRequest == null) return false;
    for (final test in existingRequest!.tests) {
      final match = LabTest.forOrderedTest(test, _catalog);
      if (match != null && match.components.isNotEmpty) {
        for (final comp in match.components) {
          final val = labComponentValue(
            catalogCode: match.code,
            orderedTest: test,
            componentCode: comp.code,
            values: testValueCtrls,
          );
          if (val != null && val.isNotEmpty && !LabNumber.isNotRun(val) &&
              comp.flagFor(val, gender: _gender, ageDays: _ageDays).isCritical) {
            return true;
          }
        }
      }
    }
    return false;
  }

  /// Leaves the form: back to where it was opened from, or to the
  /// laboratory portal when it is the only page - opened in its own tab or
  /// from a link. A bare pop there removed the last page and left nothing.
  void _leave([Object? result]) {
    if (!mounted) return;
    // The form's own navigator, whichever way it was opened: pushed by the
    // portal through the router, or by a plan form with Navigator.push to
    // hand the staged request back.
    final navigator = Navigator.of(context);
    if (navigator.canPop()) {
      navigator.pop(result);
    } else if (GoRouter.maybeOf(context) != null) {
      // Back to the tab it was opened from (the lab portal, where it was
      // left), else the portal itself.
      context.goBack(fallback: Routes.LAB_PORTAL);
    }
  }

  /// Keeps what the form holds as a draft on the order, and stays.
  ///
  /// A draft publishes nothing: no value reaches the chart or lab_results, no
  /// flag or critical alert is raised, and the order's stage, progress and
  /// completion are untouched. It used to run the ordinary save with every
  /// value marked preliminary, which put the values on the chart and raised
  /// their alerts while the technician was still at the bench.
  Future<void> _saveDraft() async {
    if (_isSaving || existingRequest == null) return;
    for (final test in existingRequest!.tests) {
      final match = LabTest.forOrderedTest(test, _catalog);
      if (_usesComponentForm(test, match)) _syncComponentSummary(test, match!);
    }
    final draft = LabResultDraft(
      values: {for (final e in testValueCtrls.entries) e.key: e.value.text},
      generalResults: resultSummaryCtrl.text.trim().isEmpty ? null : resultSummaryCtrl.text.trim(),
      technicianNotes: techNotesCtrl.text.trim().isEmpty ? null : techNotesCtrl.text.trim(),
      attachments: List<String>.from(attachments),
      preliminaryTests: [for (final t in existingRequest!.tests) if (_preliminary.contains(t)) t],
      savedAt: DateTime.now(),
      savedBy: Get.isRegistered<AuthController>() ? Get.find<AuthController>().user.value?.name : null,
    );
    final updated = existingRequest!.copyWith(draft: draft);
    setState(() => _isSaving = true);
    try {
      await Get.find<PatientController>().updateLabRequest(updated);
      if (!mounted) return;
      setState(() {
        existingRequest = updated;
        _draftKeys = draft.values.keys.toSet();
      });
      AppToast.success(
        'Draft saved',
        'Kept for the bench only. Nothing is on the chart until results are saved.',
      );
    } catch (e) {
      AppToast.snackbar('Draft not saved', '$e');
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Future<void> _submitForm() async {
    if (_isSaving) return;

    final patientCtrl = Get.find<PatientController>();

    if (isRequestingMode) {
      final finalRequests = [
        ...selectedTests,
        ...labSplitCustomTests(customTestCtrl.text),
      ];
      if (finalRequests.isEmpty && attachments.isEmpty) {
        AppToast.snackbar('Input Required', 'Please select at least one test or attach a report.');
        return;
      }

      setState(() => _isSaving = true);
      try {
        final activeUser = Get.find<AuthController>().user.value;
        final notes = clinicalNotesCtrl.text.trim();
        final specimen = specimenSourceCtrl.text.trim();
        final newRequest = LabActionOrder(
          id: 'lab_${DateTime.now().millisecondsSinceEpoch}',
          patientId: encounter.patientId,
          encounterId: encounter.id,
          planId: '',
          requestedBy: activeUser?.name ?? 'Clinician',
          requestedById: activeUser?.uid,
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
          priority: priority,
          tests: finalRequests,
          specimenSource: specimen.isEmpty ? labSpecimenFor(finalRequests, _catalog) : specimen,
          clinicalNotes: notes.isEmpty ? null : notes,
          attachments: attachments,
        );

        if (_args()['returnStagedAction'] == true) {
          _leave(newRequest);
          return;
        }

        await patientCtrl.addLabRequest(newRequest);

        _leave();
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

      // A parameter's field is keyed "<test>_<code>" beside the test's own;
      // only the test's own line belongs on the request.
      for (final test in existingRequest!.tests) {
        final match = LabTest.forOrderedTest(test, _catalog);
        if (_usesComponentForm(test, match)) _syncComponentSummary(test, match!);
        final val = testValueCtrls[test]?.text.trim() ?? '';
        if (val.isNotEmpty) {
          resultsMap[test] = val;
          if (_isBloodGroupTest(test) && val != 'N/A' && val != 'NA') {
            detectedBloodGroup = val;
          }
        }
      }

      if (generalResults.isEmpty && resultsMap.isEmpty && attachments.isEmpty) {
        AppToast.snackbar('Input Required', 'Please enter at least one test result value, general findings, or attach a file.');
        return;
      }

      // Every test N/A is nothing run: a request to cancel, with its reason,
      // not a result (record_lab_results refuses it, 20261221200009).
      if (existingRequest!.tests.isNotEmpty &&
          existingRequest!.tests.every((t) => LabNumber.isNotRun(resultsMap[t] ?? ''))) {
        AppToast.error(
          'Nothing was run',
          'Every test is marked N/A. Cancel the request instead, with the reason, '
              'from the patient\'s orders.',
        );
        return;
      }

      // Results are judged against the site's own catalog. The built-in one
      // stands in when that cannot be read, and its components are not the
      // database's: a critical value entered against it was filed with no
      // component to judge it, and raised no alert.
      final fallback = _db.labCatalogFallbackReason;
      if (fallback != null) {
        AppToast.error(
          'Results cannot be entered',
          'The site\'s laboratory catalog is not available ($fallback). Results are '
              'judged against it, so they wait until it is back.',
        );
        return;
      }

      // A number field holds a number: "6.8 H" or "4..5" used to be filed
      // with no number, and so with no flag.
      for (final test in existingRequest!.tests) {
        final match = LabTest.forOrderedTest(test, _catalog);
        if (match == null) continue;
        for (final comp in match.components) {
          if (comp.resultType != LabResultTypes.numeric) continue;
          final val = labComponentValue(
                catalogCode: match.code,
                orderedTest: test,
                componentCode: comp.code,
                values: testValueCtrls,
              ) ??
              '';
          if (!LabNumber.accepts(val)) {
            AppToast.error('Not a number', LabNumber.refusal(comp.name, val));
            return;
          }
        }
      }

      // Read the grouping before anything is saved: one the blood bank cannot
      // hold is refused here, rather than half a save later.
      final grouping =
          detectedBloodGroup == null ? null : ReportedBloodGroup.parse(detectedBloodGroup);
      if (detectedBloodGroup != null && grouping == null) {
        AppToast.snackbar(
          'Blood group incomplete',
          'Give both the ABO group and RhD, for example A+ or O-. '
              '"$detectedBloodGroup" cannot be recorded as a grouping.',
        );
        return;
      }

      // Preliminary only where there is a value to qualify, and never on an
      // order already complete: amending a final result does not reopen it.
      final preliminary = existingRequest!.isCompleted
          ? <String>[]
          : [
              for (final t in existingRequest!.tests)
                if (_preliminary.contains(t) && resultsMap.containsKey(t)) t,
            ];

      // A changed value on a released order is a correction, and says why.
      String? correctionReason;
      final released = existingRequest!.testResults;
      if (existingRequest!.isCompleted &&
          (resultsMap.length != released.length ||
              resultsMap.entries.any((e) => released[e.key] != e.value))) {
        correctionReason = await showDialog<String>(
          context: context,
          builder: (_) => OrderReasonDialog.correctResult(orderTitle: existingRequest!.title),
        );
        if (correctionReason == null || !mounted) return;
      }

      setState(() => _isSaving = true);
      try {
        // A grouping is a determination from this order's specimen, recorded
        // where the blood bank reads it: patient_blood_groups, through
        // record_blood_group, which also keeps the reported group on the
        // patient record (20261031100000). It used to be written straight onto
        // patients.blood_group, which a technician may not update; the write
        // was refused without an error while the form said it had saved.
        if (grouping != null && !await _recordGrouping(grouping)) return;

        // Save to normalized lab_results table
        final List<LabResult> structuredResults = [];
        final saveTime = DateTime.now();

        for (final orderedTest in existingRequest!.tests) {
          final catalogMatch = LabTest.forOrderedTest(orderedTest, _catalog);
          if (catalogMatch != null && catalogMatch.components.isNotEmpty) {
            for (final comp in catalogMatch.components) {
              final val = labComponentValue(
                catalogCode: catalogMatch.code,
                orderedTest: orderedTest,
                componentCode: comp.code,
                values: testValueCtrls,
              );
              if (val != null && val.isNotEmpty && !LabNumber.isNotRun(val)) {
                final numVal = comp.resultType == LabResultTypes.numeric ? LabNumber.parse(val) : null;
                // The range that applies to this patient: an age band's,
                // the sex's, or the adult one. The server works the flag
                // out again the same way and keeps its own.
                final range = comp.rangeFor(gender: _gender, ageDays: _ageDays);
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
                  refRangeLow: range.low,
                  refRangeHigh: range.high,
                  refRangeText: range.label == null
                      ? comp.displayRefRange
                      : '${range.label}: ${range.displayRange}',
                  flag: comp.flagFor(val, gender: _gender, ageDays: _ageDays),
                  status: preliminary.contains(orderedTest) ? LabResult.preliminary : LabResult.finalStatus,
                  technicianNotes: notes.isNotEmpty ? notes : null,
                  reportedAt: saveTime,
                  createdAt: saveTime,
                ));
              }
            }
          } else {
            final val = testValueCtrls[orderedTest]?.text.trim() ?? '';
            if (val.isNotEmpty && !LabNumber.isNotRun(val)) {
              final numVal = LabNumber.parse(val);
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
                status: preliminary.contains(orderedTest) ? LabResult.preliminary : LabResult.finalStatus,
                technicianNotes: notes.isNotEmpty ? notes : null,
                reportedAt: saveTime,
                createdAt: saveTime,
              ));
            }
          }
        }

        // The values and the order's record of them, together or not at all
        // (record_lab_results). They used to be two writes, and a failed
        // first one still closed the order: its values were on the chart as
        // text, unflagged, and a critical one raised no alert.
        //
        // Only the result keys go: the specimen, call-back, sign-off and
        // rejection stamps stay as the database has them, and the server
        // closes the order once every test has a final value.
        final entered = existingRequest!.copyWith(
          result: generalResults,
          testResults: resultsMap,
          technicianNotes: notes,
          attachments: attachments,
          preliminaryTests: preliminary,
          incompleteTests: [
            for (final t in existingRequest!.tests)
              if (_missingFor(t).isNotEmpty) t,
          ],
        );
        final bool completed;
        try {
          completed = await _db.recordLabResults(
            order: entered,
            results: structuredResults,
            basedOn: existingRequest!.testResults,
            correctionReason: correctionReason,
          );
        } catch (e) {
          AppToast.error('Results not saved', '$e'.replaceFirst('Bad state: ', ''));
          return;
        }

        if (correctionReason != null) {
          AppToast.success(
            'Result corrected',
            'The orderer is told, and the correction waits for a second check in the laboratory.',
          );
        } else if (completed) {
          AppToast.success('Results Finalized', 'All test results saved and order completed.');
        } else {
          AppToast.info('Partial Results Saved', 'Results saved. Order remains open for remaining tests.');
        }

        _leave();
      } finally {
        if (mounted) {
          setState(() => _isSaving = false);
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!isInitialized) return _buildLookup();
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Scaffold(
      appBar: AppBar(
        title: Text(isRequestingMode ? 'Request Laboratory Tests' : 'Lab Result'),
        centerTitle: false,
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 16.0),
            child: isRequestingMode
                ? ElevatedButton.icon(
                    key: const Key('lab-form-submit'),
                    onPressed: _isSaving ? null : _submitForm,
                    icon: _isSaving
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                          )
                        : const Icon(LucideIcons.check, size: 16),
                    label: const Text('Submit Order'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _accent,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                    ),
                  )
                : Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      OutlinedButton.icon(
                        key: const Key('lab-form-draft-save'),
                        onPressed: _isSaving || _isRejectedRequest ? null : _saveDraft,
                        icon: const Icon(LucideIcons.fileClock, size: 15),
                        label: const Text('Save Draft'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFF6366F1),
                          side: const BorderSide(color: Color(0xFF818CF8)),
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                        ),
                      ),
                      const SizedBox(width: 8),
                      ElevatedButton.icon(
                        key: const Key('lab-form-submit'),
                        onPressed: _isSaving || _isRejectedRequest ? null : _submitForm,
                        icon: _isSaving
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                              )
                            : Icon(_willComplete ? LucideIcons.checkCheck : LucideIcons.check, size: 16),
                        label: Text(_willComplete ? 'Save Results' : 'Save partial results'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: _willComplete ? const Color(0xFF059669) : _accent,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                        ),
                      ),
                    ],
                  ),
          ),
        ],
      ),
      bottomNavigationBar: isRequestingMode || !isInitialized ? null : _buildBottomActionBar(isDark),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 850),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildPatientHeader(),
                  const SizedBox(height: 24),
                  if (isRequestingMode) _buildRequestCard(isDark) else _buildResultsCard(isDark),
                  const SizedBox(height: 20),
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

  Widget _buildBottomActionBar(bool isDark) {
    final tests = existingRequest!.tests;
    final resulted = tests.where(_isResulted).length;
    final total = tests.length;
    final hasCrit = _hasCriticalValue;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        border: Border(
          top: BorderSide(
            color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
            width: 1,
          ),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.3 : 0.05),
            offset: const Offset(0, -2),
            blurRadius: 6,
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: Row(
          children: [
            Expanded(
              child: Row(
                children: [
                  Icon(
                    hasCrit ? LucideIcons.alertTriangle : LucideIcons.activity,
                    size: 16,
                    color: hasCrit ? const Color(0xFFDC2626) : _accent,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '$resulted of $total tests resulted',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: isDark ? Colors.white70 : const Color(0xFF475569),
                    ),
                  ),
                  if (hasCrit) ...[
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: const Color(0xFFDC2626).withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: const Text(
                        'CRITICAL ALERT',
                        style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Color(0xFFDC2626)),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            OutlinedButton.icon(
              key: const Key('lab-form-bottom-draft-save'),
              onPressed: _isSaving || _isRejectedRequest ? null : _saveDraft,
              icon: const Icon(LucideIcons.fileClock, size: 15),
              label: const Text('Save Draft'),
              style: OutlinedButton.styleFrom(
                foregroundColor: const Color(0xFF6366F1),
                side: const BorderSide(color: Color(0xFF818CF8)),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              ),
            ),
            const SizedBox(width: 10),
            ElevatedButton.icon(
              key: const Key('lab-form-bottom-final-save'),
              onPressed: _isSaving || _isRejectedRequest ? null : _submitForm,
              icon: Icon(_willComplete ? LucideIcons.checkCheck : LucideIcons.check, size: 16),
              label: Text(_willComplete ? 'Finalize Order' : 'Save Partial'),
              style: ElevatedButton.styleFrom(
                backgroundColor: _willComplete ? const Color(0xFF059669) : _accent,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPatientHeader() {
    final ageLabel = patient.id == 'unknown'
        ? null
        : (_ageDays < 365 ? '${(_ageDays / 30).floor()} m' : '${(_ageDays / 365).floor()} y');
    final req = existingRequest;
    final specimenType = req?.specimenSource ?? (isRequestingMode ? null : labSpecimenFor(req?.tests ?? [], _catalog));
    final tubeColor = _specimenColor(specimenType);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: _accent.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _accent.withValues(alpha: 0.22)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                backgroundColor: _accent,
                foregroundColor: Colors.white,
                radius: 22,
                child: Icon(isRequestingMode ? LucideIcons.clipboardPlus : LucideIcons.flaskConical, size: 22),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          patient.name,
                          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                        ),
                        if (ageLabel != null)
                          Text(
                            '$ageLabel · ${patient.gender.name}',
                            style: const TextStyle(fontSize: 12, color: Colors.grey),
                          ),
                        if (patient.bloodGroup != null && patient.bloodGroup!.isNotEmpty)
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
                    ),
                    const SizedBox(height: 3),
                    Wrap(
                      spacing: 12,
                      runSpacing: 4,
                      children: [
                        // The specimen's number and a second identifier, to
                        // match the tube to the patient before a value goes in.
                        if (req?.accessionNumber != null)
                          Text(
                            req!.accessionNumber!,
                            key: const Key('lab-form-accession'),
                            style: context.text.bodySmall.copyWith(fontWeight: FontWeight.w700),
                          ),
                        Text(
                          'ICRC ID: ${encounter.icrcId ?? "N/A"}',
                          style: const TextStyle(fontSize: 12, color: Colors.grey),
                        ),
                        Text(
                          labPatientIdentifier(patient),
                          key: const Key('lab-form-identifier'),
                          style: context.text.bodySmall,
                        ),
                        Text(
                          '•  ${encounter.type.name.toUpperCase()}',
                          style: const TextStyle(fontSize: 12, color: Colors.grey),
                        ),
                        if (req?.requestedBy != null)
                          Text(
                            '•  Dr. ${req!.requestedBy}',
                            style: const TextStyle(fontSize: 12, color: Colors.grey),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              if (req != null) ...[
                if (req.isRejected)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: const Color(0xFFDC2626),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Text(
                      'REJECTED',
                      style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.white),
                    ),
                  )
                else
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: req.isCompleted ? const Color(0xFF10B981) : Colors.orange,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      req.isCompleted ? 'COMPLETED' : 'PENDING',
                      style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.white),
                    ),
                  ),
              ],
            ],
          ),
          if (req != null && !isRequestingMode) ...[
            const SizedBox(height: 12),
            const Divider(height: 1),
            const SizedBox(height: 10),
            Wrap(
              spacing: 12,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (specimenType != null && specimenType.isNotEmpty)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                    decoration: BoxDecoration(
                      color: tubeColor.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: tubeColor.withValues(alpha: 0.35)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            color: tubeColor,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          'Specimen: $specimenType',
                          style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: tubeColor),
                        ),
                      ],
                    ),
                  ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: Colors.grey.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(LucideIcons.clock, size: 12, color: Colors.grey),
                      const SizedBox(width: 4),
                      Text(
                        _elapsedTat(req.timestamp),
                        style: const TextStyle(fontSize: 11, color: Colors.grey, fontWeight: FontWeight.w500),
                      ),
                    ],
                  ),
                ),
                if (req.priority != ActionPriority.routine)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: req.priority.color.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: req.priority.color.withValues(alpha: 0.4)),
                    ),
                    child: Text(
                      req.priority.displayName.toUpperCase(),
                      style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: req.priority.color),
                    ),
                  ),
                Text(
                  'Order #${req.id.replaceAll('lab_', '')}',
                  style: const TextStyle(fontSize: 11, color: Colors.grey),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Requesting
  // ---------------------------------------------------------------------------

  Widget _buildRequestCard(bool isDark) {
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Select Laboratory Tests to Order',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: _accent),
            ),
            const Divider(height: 24),
            if (!_isLoadingCatalog && _catalog.isNotEmpty) ...[
              TextField(
                key: const Key('lab-picker-search'),
                controller: pickerQueryCtrl,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  prefixIcon: const Icon(LucideIcons.search, size: 16),
                  hintText: 'Find a test or parameter (LFT, potassium, malaria…)',
                  isDense: true,
                  border: const OutlineInputBorder(),
                  suffixIcon: pickerQueryCtrl.text.isEmpty
                      ? null
                      : IconButton(
                          icon: const Icon(LucideIcons.x, size: 14),
                          onPressed: () => setState(pickerQueryCtrl.clear),
                        ),
                ),
              ),
              Obx(() {
                if (selectedTests.isEmpty) return const SizedBox(height: 8);
                return Padding(
                  padding: const EdgeInsets.only(top: 10, bottom: 4),
                  child: Text(
                    'Selected: ${selectedTests.map((t) => LabTest.labelFor(t, _catalog)).join(', ')}',
                    style: const TextStyle(fontSize: 12, color: _accent),
                  ),
                );
              }),
            ],
            if (_isLoadingCatalog)
              const Padding(
                padding: EdgeInsets.all(16.0),
                child: Center(
                  child: SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2)),
                ),
              )
            else if (_catalog.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: Text(
                  'No tests are in the catalog. Order what is needed as free text below; '
                  'the laboratory maintains the catalog from its portal.',
                  style: TextStyle(color: Colors.grey, fontSize: 13),
                ),
              )
            else
              ..._buildPickerGroups(),
            const SizedBox(height: 16),
            _buildPriorityRow(),
            const SizedBox(height: 14),
            Obx(() {
              // The specimen follows the tests until it is edited by hand.
              final suggested = labSpecimenFor(selectedTests, _catalog);
              if (!_specimenEdited && suggested != null && specimenSourceCtrl.text != suggested) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted && !_specimenEdited) specimenSourceCtrl.text = suggested;
                });
              }
              return TextField(
                key: const Key('lab-specimen-source'),
                controller: specimenSourceCtrl,
                onChanged: (_) => _specimenEdited = true,
                decoration: const InputDecoration(
                  labelText: 'Specimen',
                  hintText: 'Filled from the selected tests; change it if the sample differs',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              );
            }),
            const SizedBox(height: 14),
            TextField(
              key: const Key('lab-custom-tests'),
              controller: customTestCtrl,
              decoration: const InputDecoration(
                labelText: 'Other tests not in the catalog',
                hintText: 'One per line or comma, e.g. Ferritin, Vitamin D',
                border: OutlineInputBorder(),
                isDense: true,
              ),
              maxLines: 2,
            ),
            const SizedBox(height: 14),
            TextField(
              key: const Key('lab-clinical-notes'),
              controller: clinicalNotesCtrl,
              decoration: const InputDecoration(
                labelText: 'Clinical notes for the laboratory',
                hintText: 'e.g. on warfarin; suspected malaria, day 3 of fever',
                border: OutlineInputBorder(),
                isDense: true,
              ),
              maxLines: 2,
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _buildPickerGroups() {
    final grouped = <String, List<LabTest>>{};
    final q = pickerQueryCtrl.text.trim().toLowerCase();
    for (final t in _catalog) {
      if (q.isNotEmpty && !labTestMatchesQuery(t, q)) continue;
      grouped.putIfAbsent(t.category, () => []).add(t);
    }
    if (grouped.isEmpty) {
      return [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: Text(
            'No test matches "$q". Order it as free text below.',
            style: const TextStyle(color: Colors.grey, fontSize: 13),
          ),
        ),
      ];
    }
    return [
      for (final entry in grouped.entries)
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 12, bottom: 6),
              child: Text(
                entry.key,
                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: _accent),
              ),
            ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [for (final test in entry.value) _buildTestChip(test)],
            ),
            const SizedBox(height: 8),
          ],
        ),
    ];
  }

  Widget _buildTestChip(LabTest test) {
    return Obx(() {
      final isChecked = selectedTests.contains(test.code) || selectedTests.contains(test.name);
      return FilterChip(
        avatar: test.isSendOut ? const Icon(LucideIcons.truck, size: 13, color: Color(0xFFD97706)) : null,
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
                  border: Border.all(color: const Color(0xFFD97706).withValues(alpha: 0.4)),
                ),
                child: const Text(
                  'Send-Out',
                  style: TextStyle(fontSize: 9, fontWeight: FontWeight.bold, color: Color(0xFFD97706)),
                ),
              ),
            ],
          ],
        ),
        selected: isChecked,
        color: AppChip.fill(context, selected: _accent.withValues(alpha: 0.2)),
        checkmarkColor: _accent,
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
  }

  /// How soon the bench should get to it: the worklist leads with STAT and
  /// emergency orders, so the priority is chosen here, where the order is.
  Widget _buildPriorityRow() {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        const Text('Priority:', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.grey)),
        const SizedBox(width: 10),
        Expanded(
          child: Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final p in ActionPriority.values)
                ChoiceChip(
                  key: Key('lab-priority-${p.name}'),
                  label: Text(p.displayName, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                  selected: priority == p,
                  color: AppChip.fill(context, selected: p.color.withValues(alpha: 0.2)),
                  side: BorderSide(color: priority == p ? p.color : Colors.grey.shade300),
                  labelStyle: TextStyle(color: priority == p ? p.color : null),
                  onSelected: (_) => setState(() => priority = p),
                ),
            ],
          ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Results
  // ---------------------------------------------------------------------------

  Widget _buildResultsCard(bool isDark) {
    final request = existingRequest!;
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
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
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: _accent),
                ),
                TextButton.icon(
                  key: const Key('lab-mark-not-run'),
                  onPressed: () => _markNotRun([
                    for (final test in request.tests)
                      if ((testValueCtrls[test]?.text.trim() ?? '').isEmpty) test,
                  ]),
                  icon: const Icon(LucideIcons.ban, size: 14),
                  label: const Text('Mark Unset as N/A', style: TextStyle(fontSize: 12)),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Wrap(
              spacing: 16,
              runSpacing: 4,
              children: [
                Text(
                  'Requested: ${DateFormat('yyyy-MM-dd HH:mm').format(request.timestamp)}',
                  style: const TextStyle(fontSize: 12, color: Colors.grey),
                ),
                if (request.priority != ActionPriority.routine)
                  Text(
                    request.priority.displayName.toUpperCase(),
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: request.priority.color),
                  ),
                if (request.specimenSource != null && request.specimenSource!.isNotEmpty)
                  Text('Specimen: ${request.specimenSource}', style: const TextStyle(fontSize: 12, color: Colors.grey)),
              ],
            ),
            if (request.draft != null) _buildDraftNote(request.draft!),
            if (!request.isCompleted && !request.isRejected) _buildCompletionNote(request),
            if (request.isRejected) ...[
              const SizedBox(height: 8),
              Container(
                key: const Key('lab-request-rejected'),
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFFDC2626).withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0xFFDC2626).withValues(alpha: 0.4)),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(LucideIcons.ban, size: 16, color: Color(0xFFDC2626)),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Specimen rejected: ${LabRejectionReason.labelOf(request.rejectionReason)}'
                        '${request.rejectionNotes == null || request.rejectionNotes!.isEmpty ? '' : ' — ${request.rejectionNotes}'}'
                        '. No result can be entered until it is marked redrawn from the portal.',
                        style: const TextStyle(fontSize: 12, color: Color(0xFF991B1B), fontWeight: FontWeight.w600),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            if (request.clinicalNotes != null && request.clinicalNotes!.isNotEmpty) ...[
              const SizedBox(height: 8),
              Container(
                key: const Key('lab-request-clinical-notes'),
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFFF59E0B).withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0xFFF59E0B).withValues(alpha: 0.3)),
                ),
                child: Text(
                  'Clinician: ${request.clinicalNotes}',
                  style: const TextStyle(fontSize: 12),
                ),
              ),
            ],
            if (_hasCriticalValue) ...[
              const SizedBox(height: 8),
              Container(
                key: const Key('lab-critical-alert-banner'),
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFDC2626).withValues(alpha: 0.09),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFDC2626).withValues(alpha: 0.5), width: 1.5),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(LucideIcons.alertTriangle, size: 18, color: Color(0xFFDC2626)),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: const [
                          Text(
                            'CRITICAL VALUE DETECTED — IMMEDIATE NOTIFICATION REQUIRED',
                            style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF991B1B)),
                          ),
                          SizedBox(height: 2),
                          Text(
                            'One or more entered values breach panic/critical thresholds. Ensure prompt verbal notification to the clinician.',
                            style: TextStyle(fontSize: 11, color: Color(0xFF7F1D1D)),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const Divider(height: 24),
            for (final test in request.tests) _buildTestEntry(test, isDark),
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
    );
  }

  /// What a save will do to the order: close it, or leave it open with
  /// what is in so far, and why.
  /// Says the form holds a draft, so nobody takes it for what is published.
  Widget _buildDraftNote(LabResultDraft draft) {
    const color = Color(0xFF6366F1);
    final by = draft.savedBy == null ? '' : ' by ${draft.savedBy}';
    return Container(
      key: const Key('lab-draft-note'),
      width: double.infinity,
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Text(
        'Draft saved$by at ${DateFormat('dd MMM HH:mm').format(draft.savedAt)}. '
        'It is not on the chart until the results are saved.',
        style: const TextStyle(fontSize: 12, color: color, fontWeight: FontWeight.w600),
      ),
    );
  }

  Widget _buildCompletionNote(LabActionOrder request) {
    final tests = request.tests;
    final resulted = tests.where(_isResulted).length;
    final prelim = [for (final t in tests) if (_preliminary.contains(t) && _hasValue(t)) t];
    final unfinished = {
      for (final t in tests)
        if (_missingFor(t).isNotEmpty) t: _missingFor(t),
    };
    final complete = _willComplete;
    final color = complete ? const Color(0xFF059669) : const Color(0xFF7C3AED);
    final why = [
      if (resulted < tests.length) '$resulted of ${tests.length} tests have a value',
      for (final e in unfinished.entries)
        '${LabTest.labelFor(e.key, _catalog)} still needs '
            '${e.value.map((c) => c.name).join(', ')}',
      if (prelim.isNotEmpty)
        '${prelim.map((t) => LabTest.labelFor(t, _catalog)).join(', ')} '
            '${prelim.length == 1 ? 'is' : 'are'} preliminary',
    ].join('; ');
    final text = complete
        ? 'Every test has a final value. Saving completes the order.'
        : '$why. Saving shows what is in on the chart now and keeps the order open '
            'until every test has a final value or is marked N/A.';
    return Container(
      key: const Key('lab-completion-status'),
      width: double.infinity,
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Text(text, style: TextStyle(fontSize: 12, color: color, fontWeight: FontWeight.w600)),
    );
  }

  Widget _buildTestEntry(String test, bool isDark) {
    final ctrl = _testCtrl(test);
    final isBloodGroupTest = _isBloodGroupTest(test);
    final match = LabTest.forOrderedTest(test, _catalog);
    final usesComponents = _usesComponentForm(test, match);
    final isNa = ctrl.text == 'N/A' || ctrl.text == 'NA';

    return Container(
      key: Key('lab-test-entry-$test'),
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: isDark ? Colors.black12 : Colors.grey.shade50,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: isDark ? Colors.white10 : Colors.grey.shade200),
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
                    Text(
                      match?.name ?? test,
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                    ),
                    if (match != null)
                      Text(
                        [
                          match.code,
                          match.specimenType,
                          if (match.isSendOut)
                            'send-out${match.sendOutFacility == null || match.sendOutFacility!.isEmpty ? '' : ' to ${match.sendOutFacility}'}',
                        ].join(' · '),
                        style: const TextStyle(fontSize: 11, color: Colors.grey),
                      ),
                  ],
                ),
              ),
              if (!existingRequest!.isCompleted) ...[
                FilterChip(
                  key: Key('lab-preliminary-$test'),
                  label: const Text('Preliminary', style: TextStyle(fontSize: 11)),
                  tooltip: 'The value may still change, such as a culture before identification',
                  selected: _preliminary.contains(test),
                  showCheckmark: true,
                  visualDensity: VisualDensity.compact,
                  color: AppChip.fill(context, selected: const Color(0xFF7C3AED).withValues(alpha: 0.15)),
                  checkmarkColor: const Color(0xFF7C3AED),
                  onSelected: (on) => setState(() => on ? _preliminary.add(test) : _preliminary.remove(test)),
                ),
                const SizedBox(width: 6),
              ],
              OutlinedButton.icon(
                onPressed: () => isNa ? setState(() => ctrl.text = '') : _markNotRun([test]),
                icon: const Icon(LucideIcons.ban, size: 13),
                label: Text(isNa ? 'Remove N/A' : 'Tag N/A', style: const TextStyle(fontSize: 12)),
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
          if (usesComponents) ...[
            _buildComponentForm(test, match!, isDark),
            const SizedBox(height: 8),
          ],
          TextField(
            controller: ctrl,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              labelText: 'Result / Summary for ${match?.name ?? test}',
              hintText: isBloodGroupTest
                  ? 'e.g. A, Rh +ve or O+'
                  : (usesComponents ? 'Auto-generated from fields above or custom text...' : 'Enter numerical value or findings...'),
              border: const OutlineInputBorder(),
              isDense: true,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBloodGroupSelector(String testName, bool isDark) {
    final ctrl = testValueCtrls[testName];
    final currentText = ctrl?.text ?? '';

    final onRecord = patient.bloodGroup?.trim() ?? '';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (onRecord.isNotEmpty) ...[
          Text(
            'On the patient\'s record: $onRecord. That is not this specimen\'s result - '
            'group it here, as the bench reads it.',
            key: const Key('lab-blood-group-on-record'),
            style: context.text.bodySmall,
          ),
          const SizedBox(height: AppSpacing.sm),
        ],
        const Text(
          'Blood Group & Rh Type Quick Selector:',
          style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: _accent),
        ),
        const SizedBox(height: 8),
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
                  color: AppChip.fill(context, selected: _accent.withValues(alpha: 0.2)),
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
                  color: AppChip.fill(context, selected: _accent.withValues(alpha: 0.2)),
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
                backgroundColor: isSelected ? _accent.withValues(alpha: 0.2) : null,
                side: isSelected ? const BorderSide(color: _accent, width: 1.5) : null,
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

  /// One field per catalog parameter: a number with its unit and the range
  /// that applies to this patient, a choice from the parameter's options, or
  /// free text.
  Widget _buildComponentForm(String testName, LabTest test, bool isDark) {
    return Container(
      key: Key('lab-components-$testName'),
      margin: const EdgeInsets.only(top: 8, bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.teal.shade50.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: _accent.withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  const Icon(LucideIcons.binary, size: 14, color: _accent),
                  const SizedBox(width: 6),
                  Text(
                    '${test.components.length} parameter${test.components.length == 1 ? '' : 's'}',
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: _accent),
                  ),
                ],
              ),
              TextButton(
                onPressed: () {
                  setState(() {
                    for (final c in test.components) {
                      _componentCtrl(testName, c.code).clear();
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
          const SizedBox(height: 12),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              for (final c in test.components) _buildComponentField(testName, test, c),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildComponentField(String testName, LabTest test, LabTestComponent c) {
    final ctrl = _componentCtrl(testName, c.code);
    final key = Key('lab-component-${testName}_${c.code}');
    void changed() => setState(() => _syncComponentSummary(testName, test));

    if (c.resultType == LabResultTypes.select && c.options.isNotEmpty) {
      final current = c.options.contains(ctrl.text) ? ctrl.text : null;
      return SizedBox(
        width: 220,
        child: DropdownButtonFormField<String>(
          key: key,
          isExpanded: true,
          initialValue: current,
          decoration: InputDecoration(
            labelText: c.name,
            helperText: c.refRangeText == null ? null : 'Expected: ${c.refRangeText}',
            helperStyle: const TextStyle(fontSize: 9, color: Colors.grey),
            border: const OutlineInputBorder(),
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
          ),
          items: [
            const DropdownMenuItem<String>(value: null, child: Text('—', style: TextStyle(color: Colors.grey))),
            for (final o in c.options) DropdownMenuItem(value: o, child: Text(o, overflow: TextOverflow.ellipsis)),
          ],
          onChanged: (v) {
            ctrl.text = v ?? '';
            changed();
          },
        ),
      );
    }

    final numeric = c.resultType == LabResultTypes.numeric;
    final String? helper;
    Widget? flagBadge;
    if (numeric) {
      final range = c.rangeFor(gender: _gender, ageDays: _ageDays);
      helper = range.label == null
          ? 'Ref: ${c.refRangeText != null && c.refRangeText!.isNotEmpty ? c.refRangeText : range.displayRange}'
          : 'Ref (${range.label}): ${range.displayRange}';

      final val = ctrl.text.trim();
      final numVal = LabNumber.parse(val);
      if (numVal != null && val.isNotEmpty && !LabNumber.isNotRun(val)) {
        final flag = c.evaluateFlag(numVal, gender: _gender, ageDays: _ageDays);
        if (flag == LabResultFlag.criticalHigh || flag == LabResultFlag.criticalLow) {
          flagBadge = Container(
            margin: const EdgeInsets.only(right: 6),
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
            decoration: BoxDecoration(
              color: const Color(0xFFDC2626).withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(4),
              border: Border.all(color: const Color(0xFFDC2626)),
            ),
            child: Text(
              flag == LabResultFlag.criticalHigh ? 'CRIT ▲' : 'CRIT ▼',
              style: const TextStyle(fontSize: 9, fontWeight: FontWeight.bold, color: Color(0xFFDC2626)),
            ),
          );
        } else if (flag == LabResultFlag.high) {
          flagBadge = Container(
            margin: const EdgeInsets.only(right: 6),
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
            decoration: BoxDecoration(
              color: const Color(0xFFD97706).withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(4),
              border: Border.all(color: const Color(0xFFD97706)),
            ),
            child: const Text(
              'HIGH ▲',
              style: TextStyle(fontSize: 9, fontWeight: FontWeight.bold, color: Color(0xFFD97706)),
            ),
          );
        } else if (flag == LabResultFlag.low) {
          flagBadge = Container(
            margin: const EdgeInsets.only(right: 6),
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
            decoration: BoxDecoration(
              color: const Color(0xFFD97706).withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(4),
              border: Border.all(color: const Color(0xFFD97706)),
            ),
            child: const Text(
              'LOW ▼',
              style: TextStyle(fontSize: 9, fontWeight: FontWeight.bold, color: Color(0xFFD97706)),
            ),
          );
        } else {
          flagBadge = Container(
            margin: const EdgeInsets.only(right: 6),
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
            decoration: BoxDecoration(
              color: const Color(0xFF059669).withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(4),
            ),
            child: const Text(
              'NORMAL',
              style: TextStyle(fontSize: 8, fontWeight: FontWeight.bold, color: Color(0xFF059669)),
            ),
          );
        }
      }
    } else {
      helper = c.refRangeText == null ? null : 'Expected: ${c.refRangeText}';
    }
    return SizedBox(
      width: numeric ? 210 : 300,
      child: TextField(
        key: key,
        controller: ctrl,
        keyboardType: numeric
            ? const TextInputType.numberWithOptions(decimal: true, signed: true)
            : TextInputType.text,
        onChanged: (_) => changed(),
        decoration: InputDecoration(
          labelText: c.name,
          suffix: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              ?flagBadge,
              if (c.unit != null && c.unit!.isNotEmpty) Text(c.unit!, style: const TextStyle(fontSize: 11, color: Colors.grey)),
            ],
          ),
          helperText: helper,
          helperStyle: const TextStyle(fontSize: 9, color: Colors.grey),
          border: const OutlineInputBorder(),
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        ),
      ),
    );
  }
}
