import '../../patient/widgets/blood_group_order_check.dart';
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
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
import 'package:fieldhospital/ui/design_system/design_system.dart';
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

  /// Watch the lists a pending request is looked up in, and open the form
  /// once it is found. Workers, not the build: a builder only reads.
  List<Worker> _lookupWorkers = const [];

  /// Fills the specimen from the selected tests until it is edited by hand.
  late final Worker _specimenWorker;

  @override
  void initState() {
    super.initState();
    _specimenWorker = ever<List<String>>(selectedTests, (_) => _suggestSpecimen());
  }

  /// The specimen follows the tests until it is edited by hand.
  void _suggestSpecimen() {
    if (!mounted || !isInitialized || !isRequestingMode || _specimenEdited) return;
    final suggested = labSpecimenFor(selectedTests, _catalog);
    if (suggested != null && specimenSourceCtrl.text != suggested) {
      specimenSourceCtrl.text = suggested;
    }
  }

  /// Opens the form on the pending request once the lists hold it.
  void _resolvePendingRequest() {
    final id = _pendingRequestId;
    if (id == null || isInitialized || !mounted) return;
    final found = _lookup(id);
    if (found == null) return;
    _disposeLookupWorkers();
    void open() {
      if (!mounted || isInitialized) return;
      setState(() => _initialise(
            patient: found.patient,
            encounter: found.encounter,
            request: found.request,
            requesting: false,
          ));
    }

    // A list may change while a frame is being built; open after it.
    if (SchedulerBinding.instance.schedulerPhase == SchedulerPhase.persistentCallbacks) {
      WidgetsBinding.instance.addPostFrameCallback((_) => open());
    } else {
      open();
    }
  }

  void _watchPendingRequest() {
    if (!Get.isRegistered<DashboardController>() || !Get.isRegistered<PatientController>()) {
      return;
    }
    final dashCtrl = Get.find<DashboardController>();
    final patientCtrl = Get.find<PatientController>();
    void changed(_) => _resolvePendingRequest();
    _lookupWorkers = [
      ever(dashCtrl.allLabRequests, changed),
      ever(dashCtrl.allEncounters, changed),
      ever(patientCtrl.patients, changed),
    ];
  }

  void _disposeLookupWorkers() {
    for (final w in _lookupWorkers) {
      w.dispose();
    }
    _lookupWorkers = const [];
  }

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
      // Wait for the lists rather than open a form for nobody. Workers
      // watch them; the timer says when to stop hoping.
      _pendingRequestId = requestId;
      _watchPendingRequest();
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
    _disposeLookupWorkers();
    isInitialized = true;
    _suggestSpecimen();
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
      body: _lookupTimedOut
          ? SingleChildScrollView(
              child: AppEmptyState(
                key: const Key('lab-request-not-found'),
                icon: LucideIcons.searchX,
                title: 'This laboratory request could not be found.',
                message: 'Request $id',
                action: OutlinedButton.icon(
                  onPressed: () => context.go(Routes.LAB_PORTAL),
                  icon: const Icon(LucideIcons.arrowLeft, size: AppDimensions.iconXs),
                  label: const Text('Back to the laboratory portal'),
                ),
              ),
            )
          : const AppLoadingState(
              key: Key('lab-request-loading'),
              message: 'Opening the request…',
            ),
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
        _suggestSpecimen();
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
    _disposeLookupWorkers();
    _specimenWorker.dispose();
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

  /// The colour of the tube [specimen] is drawn into: a meaning hue, the
  /// cap the person drawing reaches for.
  Color _specimenColor(String? specimen) {
    final s = (specimen ?? '').toLowerCase();
    if (s.contains('edta') || s.contains('whole blood') || s.contains('lavender') || s.contains('purple')) {
      return AppPalette.violet500;
    }
    if (s.contains('citrate') || s.contains('coag') || s.contains('blue')) {
      return AppPalette.sky600;
    }
    if (s.contains('serum') || s.contains('sst') || s.contains('gold') || s.contains('clot') || s.contains('red')) {
      return AppPalette.amber600;
    }
    if (s.contains('heparin') || s.contains('green')) {
      return AppPalette.emerald500;
    }
    if (s.contains('urine') || s.contains('stool') || s.contains('fluid')) {
      // Yellow-500: a urine or stool pot's lid. No palette shade is this hue.
      return const Color(0xFFEAB308);
    }
    return context.colors.accent;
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
    } on Object {
      // The controller said why ("Failed to update lab request"); the
      // values stay on the bench form, not marked as kept.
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
      // A grouping for a patient whose group is on record: asked, not refused.
      if (!await confirmGroupingOrders(context, patientId: encounter.patientId, tests: finalRequests) ||
          !mounted) {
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
      } on Object {
        // The controller said why; the order stays on the form to place
        // again, not left as if it were placed.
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
    final width = MediaQuery.sizeOf(context).width;
    // Large text makes the bar as good as narrower: two labelled buttons no
    // longer fit beside the title on a phone.
    final narrow = width / AppDimensions.textFactor(context) < AppBreakpoints.compact;

    return Scaffold(
      appBar: AppBar(
        title: Text(isRequestingMode ? 'Request Laboratory Tests' : 'Lab Result'),
        centerTitle: false,
        toolbarHeight: AppDimensions.forText(context, kToolbarHeight),
        actions: [
          // A narrow order form submits from the bottom bar instead.
          if (!isRequestingMode || !narrow)
            Padding(
              padding: const EdgeInsets.only(right: AppSpacing.lg),
              child: _buildAppBarActions(narrow: narrow),
            ),
        ],
      ),
      bottomNavigationBar: isRequestingMode
          ? (narrow ? _buildBottomBar(SizedBox(width: double.infinity, child: _submitOrderButton())) : null)
          : _buildBottomActionBar(),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: AppInsets.pageFor(width),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: AppDimensions.formMaxWidth),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildPatientHeader(),
                  const SizedBox(height: AppSpacing.section),
                  if (isRequestingMode) _buildRequestCard() else _buildResultsCard(),
                  const SizedBox(height: AppSpacing.lgPlus),
                  SizedBox(
                    width: double.infinity,
                    child: AppCard(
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
                  const SizedBox(height: AppSpacing.xxl),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Whether a save can be started now: not while one runs, and never on a
  /// refused specimen or a withdrawn request.
  bool get _saveLocked => _isSaving || _isRejectedRequest;

  /// The hue of the button that saves the results: success when the save
  /// completes the order, the accent otherwise.
  Color get _saveHue => _willComplete ? context.colors.successStrong : context.colors.accent;

  Widget _savingIndicator() => SizedBox(
        width: AppDimensions.iconSm,
        height: AppDimensions.iconSm,
        child: CircularProgressIndicator(strokeWidth: 2, color: context.colors.onAccent),
      );

  ButtonStyle _draftButtonStyle() => OutlinedButton.styleFrom(
        foregroundColor: context.colors.info,
        side: BorderSide(color: context.colors.info),
        padding: AppInsets.buttonDense,
      );

  ButtonStyle _saveButtonStyle(Color hue) => ElevatedButton.styleFrom(
        backgroundColor: hue,
        foregroundColor: context.colors.onAccent,
        padding: AppInsets.button,
      );

  Widget _submitOrderButton() => ElevatedButton.icon(
        key: const Key('lab-form-submit'),
        onPressed: _isSaving ? null : _submitForm,
        icon: _isSaving ? _savingIndicator() : const Icon(LucideIcons.check, size: AppDimensions.iconSm),
        label: const Text('Submit Order'),
        style: _saveButtonStyle(context.colors.accent),
      );

  /// The app bar's actions. Ordering: the one Submit button (in the bottom
  /// bar when the bar is narrow). Results: Save Draft beside Save; on a
  /// narrow bar (a phone, or large text) the two collapse into a menu, as
  /// the bottom bar carries them in full.
  Widget _buildAppBarActions({required bool narrow}) {
    if (isRequestingMode) return _submitOrderButton();
    final saveLabel = _willComplete ? 'Save Results' : 'Save partial results';
    if (narrow) {
      return PopupMenuButton<VoidCallback>(
        key: const Key('lab-form-actions-menu'),
        tooltip: 'Save',
        enabled: !_saveLocked,
        icon: const Icon(LucideIcons.ellipsisVertical),
        onSelected: (action) => action(),
        itemBuilder: (_) => [
          PopupMenuItem(value: _saveDraft, child: const Text('Save Draft')),
          PopupMenuItem(value: _submitForm, child: Text(saveLabel)),
        ],
      );
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        OutlinedButton.icon(
          key: const Key('lab-form-draft-save'),
          onPressed: _saveLocked ? null : _saveDraft,
          icon: const Icon(LucideIcons.fileClock, size: AppDimensions.iconSm),
          label: const Text('Save Draft'),
          style: _draftButtonStyle(),
        ),
        const SizedBox(width: AppSpacing.sm),
        ElevatedButton.icon(
          key: const Key('lab-form-submit'),
          onPressed: _saveLocked ? null : _submitForm,
          icon: _isSaving
              ? _savingIndicator()
              : Icon(_willComplete ? LucideIcons.checkCheck : LucideIcons.check, size: AppDimensions.iconSm),
          label: Text(saveLabel),
          style: _saveButtonStyle(_saveHue),
        ),
      ],
    );
  }

  Widget _buildBottomActionBar() {
    final colors = context.colors;
    final tests = existingRequest!.tests;
    final resulted = tests.where(_isResulted).length;
    final total = tests.length;
    final hasCrit = _hasCriticalValue;

    final status = Wrap(
      spacing: AppSpacing.sm,
      runSpacing: AppSpacing.xs,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Icon(
          hasCrit ? LucideIcons.alertTriangle : LucideIcons.activity,
          size: AppDimensions.iconSm,
          color: hasCrit ? colors.dangerStrong : colors.accent,
        ),
        Text(
          '$resulted of $total tests resulted',
          style: context.text.label.copyWith(color: colors.textSecondary),
        ),
        if (hasCrit) AppBadge(label: 'Critical alert', color: colors.dangerStrong, uppercase: true),
      ],
    );

    final actions = Wrap(
      spacing: AppSpacing.smPlus,
      runSpacing: AppSpacing.sm,
      children: [
        OutlinedButton.icon(
          key: const Key('lab-form-bottom-draft-save'),
          onPressed: _saveLocked ? null : _saveDraft,
          icon: const Icon(LucideIcons.fileClock, size: AppDimensions.iconSm),
          label: const Text('Save Draft'),
          style: _draftButtonStyle(),
        ),
        ElevatedButton.icon(
          key: const Key('lab-form-bottom-final-save'),
          onPressed: _saveLocked ? null : _submitForm,
          icon: Icon(_willComplete ? LucideIcons.checkCheck : LucideIcons.check, size: AppDimensions.iconSm),
          label: Text(_willComplete ? 'Finalize Order' : 'Save Partial'),
          style: _saveButtonStyle(_saveHue),
        ),
      ],
    );

    return _buildBottomBar(
      SizedBox(
        width: double.infinity,
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: AppSpacing.md,
          runSpacing: AppSpacing.sm,
          children: [status, actions],
        ),
      ),
    );
  }

  /// The bar along the bottom of the form, on the card surface.
  Widget _buildBottomBar(Widget child) {
    final colors = context.colors;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.card,
        border: Border(top: BorderSide(color: colors.border)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lgPlus, vertical: AppSpacing.md),
          child: child,
        ),
      ),
    );
  }

  Widget _buildPatientHeader() {
    final colors = context.colors;
    final meta = context.text.bodySmall.copyWith(color: colors.textMuted);
    final ageLabel = patient.id == 'unknown'
        ? null
        : (_ageDays < 365 ? '${(_ageDays / 30).floor()} m' : '${(_ageDays / 365).floor()} y');
    final req = existingRequest;
    final specimenType = req?.specimenSource ?? (isRequestingMode ? null : labSpecimenFor(req?.tests ?? [], _catalog));
    final tubeColor = _specimenColor(specimenType);

    final Widget? statusBadge = req == null
        ? null
        : req.isRejected
            ? AppBadge(label: 'Rejected', color: colors.dangerStrong, uppercase: true)
            : AppBadge(
                label: req.isCompleted ? 'Completed' : 'Pending',
                color: req.isCompleted ? colors.successStrong : colors.warningStrong,
                uppercase: true,
              );

    return SizedBox(
      width: double.infinity,
      child: AppCard(
        borderColor: AppColors.tintBorder(colors.accent),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AppIconTile(
                  icon: isRequestingMode ? LucideIcons.clipboardPlus : LucideIcons.flaskConical,
                  size: AppIconTileSize.large,
                  circle: true,
                ),
                const SizedBox(width: AppSpacing.mdPlus),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: AppSpacing.sm,
                        runSpacing: AppSpacing.xs,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(patient.name, style: context.text.sectionTitle),
                          if (ageLabel != null) Text('$ageLabel · ${patient.gender.name}', style: meta),
                          if (patient.bloodGroup != null && patient.bloodGroup!.isNotEmpty)
                            AppBadge(
                              label: patient.bloodGroupDisputed
                                  ? 'Group on record: ${patient.bloodGroup} · disputed'
                                  : 'Group on record: ${patient.bloodGroup}',
                              color: colors.danger,
                              icon: LucideIcons.droplet,
                              outlined: true,
                            ),
                          ?statusBadge,
                        ],
                      ),
                      const SizedBox(height: AppSpacing.xxs),
                      Wrap(
                        spacing: AppSpacing.md,
                        runSpacing: AppSpacing.xs,
                        children: [
                          // The specimen's number and a second identifier, to
                          // match the tube to the patient before a value goes in.
                          if (req?.accessionNumber != null)
                            Text(
                              req!.accessionNumber!,
                              key: const Key('lab-form-accession'),
                              style: context.text.bodySmall.copyWith(fontWeight: FontWeight.w700),
                            ),
                          Text('Visit ID: ${encounter.visitId ?? "N/A"}', style: meta),
                          Text(
                            labPatientIdentifier(patient),
                            key: const Key('lab-form-identifier'),
                            style: context.text.bodySmall,
                          ),
                          Text('•  ${encounter.type.name.toUpperCase()}', style: meta),
                          if (req != null) Text('•  Requested by ${orderRequesterName(req)}', style: meta),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (req != null && !isRequestingMode) ...[
              const SizedBox(height: AppSpacing.md),
              const Divider(height: 1),
              const SizedBox(height: AppSpacing.smPlus),
              Wrap(
                spacing: AppSpacing.md,
                runSpacing: AppSpacing.xsPlus,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (specimenType != null && specimenType.isNotEmpty)
                    AppBadge(
                      label: 'Specimen: $specimenType',
                      color: tubeColor,
                      icon: LucideIcons.testTube,
                      outlined: true,
                    ),
                  AppBadge.neutral(context, _elapsedTat(req.timestamp), icon: LucideIcons.clock),
                  if (req.priority != ActionPriority.routine)
                    AppBadge(
                      label: req.priority.displayName,
                      color: req.priority.color,
                      uppercase: true,
                      outlined: true,
                    ),
                  Text('Order #${req.id.replaceAll('lab_', '')}', style: context.text.caption),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// A tinted note under the results card's header: a draft, what a save
  /// will do, a refused specimen, the clinician's note, a critical value.
  Widget _banner({
    required Key key,
    required Color hue,
    IconData? icon,
    double iconSize = AppDimensions.iconSm,
    required Widget child,
  }) {
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.sm),
      child: SizedBox(
        width: double.infinity,
        child: AppCard(
          key: key,
          color: AppColors.tint(hue),
          borderColor: AppColors.tintBorder(hue),
          radius: AppRadius.inset,
          padding: AppInsets.cardDense,
          child: icon == null
              ? child
              : Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(icon, size: iconSize, color: hue),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(child: child),
                  ],
                ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Requesting
  // ---------------------------------------------------------------------------

  Widget _buildRequestCard() {
    final colors = context.colors;
    return SizedBox(
      width: double.infinity,
      child: AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const AppSectionHeader(title: 'Select Laboratory Tests to Order'),
            const Divider(height: AppSpacing.xl),
            if (!_isLoadingCatalog && _catalog.isNotEmpty) ...[
              TextField(
                key: const Key('lab-picker-search'),
                controller: pickerQueryCtrl,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  prefixIcon: const Icon(LucideIcons.search, size: AppDimensions.iconSm),
                  hintText: 'Find a test or parameter (LFT, potassium, malaria…)',
                  isDense: true,
                  suffixIcon: pickerQueryCtrl.text.isEmpty
                      ? null
                      : IconButton(
                          icon: const Icon(LucideIcons.x, size: AppDimensions.iconXs),
                          onPressed: () => setState(pickerQueryCtrl.clear),
                        ),
                ),
              ),
              Obx(() {
                if (selectedTests.isEmpty) return const SizedBox(height: AppSpacing.sm);
                return Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.smPlus, bottom: AppSpacing.xs),
                  child: Text(
                    'Selected: ${selectedTests.map((t) => LabTest.labelFor(t, _catalog)).join(', ')}',
                    style: context.text.bodySmall.copyWith(color: colors.accent),
                  ),
                );
              }),
            ],
            if (_isLoadingCatalog)
              const AppLoadingState()
            else if (_catalog.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.lg),
                child: Text(
                  'No tests are in the catalog. Order what is needed as free text below; '
                  'the laboratory maintains the catalog from its portal.',
                  style: context.text.body.copyWith(color: colors.textMuted),
                ),
              )
            else
              ..._buildPickerGroups(),
            const SizedBox(height: AppSpacing.lg),
            _buildPriorityRow(),
            const SizedBox(height: AppSpacing.mdPlus),
            // The specimen follows the tests until it is edited by hand
            // (_suggestSpecimen, run by a worker on the selection).
            TextField(
              key: const Key('lab-specimen-source'),
              controller: specimenSourceCtrl,
              onChanged: (_) => _specimenEdited = true,
              decoration: const InputDecoration(
                labelText: 'Specimen',
                hintText: 'Filled from the selected tests; change it if the sample differs',
                isDense: true,
              ),
            ),
            const SizedBox(height: AppSpacing.mdPlus),
            TextField(
              key: const Key('lab-custom-tests'),
              controller: customTestCtrl,
              decoration: const InputDecoration(
                labelText: 'Other tests not in the catalog',
                hintText: 'One per line or comma, e.g. Ferritin, Vitamin D',
                isDense: true,
              ),
              maxLines: 2,
            ),
            const SizedBox(height: AppSpacing.mdPlus),
            TextField(
              key: const Key('lab-clinical-notes'),
              controller: clinicalNotesCtrl,
              decoration: const InputDecoration(
                labelText: 'Clinical notes for the laboratory',
                hintText: 'e.g. on warfarin; suspected malaria, day 3 of fever',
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
    final colors = context.colors;
    final grouped = <String, List<LabTest>>{};
    final q = pickerQueryCtrl.text.trim().toLowerCase();
    for (final t in _catalog) {
      if (q.isNotEmpty && !labTestMatchesQuery(t, q)) continue;
      grouped.putIfAbsent(t.category, () => []).add(t);
    }
    if (grouped.isEmpty) {
      return [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.lg),
          child: Text(
            'No test matches "$q". Order it as free text below.',
            style: context.text.body.copyWith(color: colors.textMuted),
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
              padding: const EdgeInsets.only(top: AppSpacing.md, bottom: AppSpacing.xsPlus),
              child: Text(
                entry.key,
                style: context.text.cardTitle.copyWith(color: colors.accent),
              ),
            ),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [for (final test in entry.value) _buildTestChip(test)],
            ),
            const SizedBox(height: AppSpacing.sm),
          ],
        ),
    ];
  }

  Widget _buildTestChip(LabTest test) {
    final colors = context.colors;
    return Obx(() {
      final isChecked = selectedTests.contains(test.code) || selectedTests.contains(test.name);
      return FilterChip(
        avatar: test.isSendOut
            ? Icon(LucideIcons.truck, size: AppDimensions.iconXs, color: colors.warningStrong)
            : null,
        label: Wrap(
          spacing: AppSpacing.xsPlus,
          runSpacing: AppSpacing.xxs,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(test.name, style: AppTypography.bodySmall),
            if (test.isSendOut) AppBadge(label: 'Send-Out', color: colors.warningStrong, outlined: true),
          ],
        ),
        selected: isChecked,
        color: AppChip.fill(context, selected: colors.selected),
        checkmarkColor: colors.accent,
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
    final colors = context.colors;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Text('Priority:', style: context.text.label),
        const SizedBox(width: AppSpacing.smPlus),
        Expanded(
          child: Wrap(
            spacing: AppSpacing.xsPlus,
            runSpacing: AppSpacing.xsPlus,
            children: [
              for (final p in ActionPriority.values)
                ChoiceChip(
                  key: Key('lab-priority-${p.name}'),
                  label: Text(p.displayName),
                  selected: priority == p,
                  color: AppChip.fill(
                    context,
                    selected: AppColors.tint(p.color, alpha: AppOpacity.tintStrong),
                  ),
                  side: BorderSide(color: priority == p ? p.color : colors.borderStrong),
                  labelStyle: AppTypography.label.copyWith(
                    fontWeight: FontWeight.bold,
                    color: priority == p ? p.color : null,
                  ),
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

  Widget _buildResultsCard() {
    final colors = context.colors;
    final meta = context.text.bodySmall.copyWith(color: colors.textMuted);
    final request = existingRequest!;
    return SizedBox(
      width: double.infinity,
      child: AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: double.infinity,
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.xs,
                children: [
                  Text(
                    'Test Values & Structured Results',
                    style: context.text.sectionTitle.copyWith(color: colors.accent),
                  ),
                  TextButton.icon(
                    key: const Key('lab-mark-not-run'),
                    onPressed: () => _markNotRun([
                      for (final test in request.tests)
                        if ((testValueCtrls[test]?.text.trim() ?? '').isEmpty) test,
                    ]),
                    icon: const Icon(LucideIcons.ban, size: AppDimensions.iconXs),
                    label: const Text('Mark Unset as N/A', style: AppTypography.bodySmall),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
            Wrap(
              spacing: AppSpacing.lg,
              runSpacing: AppSpacing.xs,
              children: [
                Text(
                  'Requested: ${DateFormat('yyyy-MM-dd HH:mm').format(request.timestamp)}',
                  style: meta,
                ),
                if (request.priority != ActionPriority.routine)
                  Text(
                    request.priority.displayName.toUpperCase(),
                    style: context.text.label.copyWith(
                      fontWeight: FontWeight.bold,
                      color: request.priority.color,
                    ),
                  ),
                if (request.specimenSource != null && request.specimenSource!.isNotEmpty)
                  Text('Specimen: ${request.specimenSource}', style: meta),
              ],
            ),
            if (request.draft != null) _buildDraftNote(request.draft!),
            if (!request.isCompleted && !request.isRejected) _buildCompletionNote(request),
            if (request.isRejected)
              _banner(
                key: const Key('lab-request-rejected'),
                hue: colors.dangerStrong,
                icon: LucideIcons.ban,
                child: Text(
                  'Specimen rejected: ${LabRejectionReason.labelOf(request.rejectionReason)}'
                  '${request.rejectionNotes == null || request.rejectionNotes!.isEmpty ? '' : ' — ${request.rejectionNotes}'}'
                  '. No result can be entered until it is marked redrawn from the portal.',
                  style: context.text.bodySmall.copyWith(
                    color: colors.dangerStrong,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            if (request.clinicalNotes != null && request.clinicalNotes!.isNotEmpty)
              _banner(
                key: const Key('lab-request-clinical-notes'),
                hue: colors.warning,
                child: Text(
                  'Clinician: ${request.clinicalNotes}',
                  style: context.text.bodySmall.copyWith(color: colors.textBody),
                ),
              ),
            if (_hasCriticalValue)
              _banner(
                key: const Key('lab-critical-alert-banner'),
                hue: colors.dangerStrong,
                icon: LucideIcons.alertTriangle,
                iconSize: AppDimensions.iconMd,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'CRITICAL VALUE DETECTED — IMMEDIATE NOTIFICATION REQUIRED',
                      style: context.text.label.copyWith(
                        fontWeight: FontWeight.bold,
                        color: colors.dangerStrong,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xxs),
                    Text(
                      'One or more entered values breach panic/critical thresholds. Ensure prompt verbal notification to the clinician.',
                      style: context.text.caption.copyWith(color: colors.dangerStrong),
                    ),
                  ],
                ),
              ),
            const Divider(height: AppSpacing.xl),
            for (final test in request.tests) _buildTestEntry(test),
            const SizedBox(height: AppSpacing.sm),
            TextField(
              controller: resultSummaryCtrl,
              maxLines: 3,
              decoration: const InputDecoration(
                labelText: 'General Clinical Findings / Summary',
                hintText: 'Enter general laboratory findings or summary remarks...',
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            TextField(
              controller: techNotesCtrl,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'Technician Notes (Optional)',
                hintText: 'e.g. sample repeated, hemolyzed sample...',
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Says the form holds a draft, so nobody takes it for what is published.
  Widget _buildDraftNote(LabResultDraft draft) {
    final colors = context.colors;
    final by = draft.savedBy == null ? '' : ' by ${draft.savedBy}';
    return _banner(
      key: const Key('lab-draft-note'),
      hue: colors.info,
      child: Text(
        'Draft saved$by at ${DateFormat('dd MMM HH:mm').format(draft.savedAt)}. '
        'It is not on the chart until the results are saved.',
        style: context.text.bodySmall.copyWith(color: colors.infoStrong, fontWeight: FontWeight.w600),
      ),
    );
  }

  /// What a save will do to the order: close it, or leave it open with
  /// what is in so far, and why.
  Widget _buildCompletionNote(LabActionOrder request) {
    final colors = context.colors;
    final tests = request.tests;
    final resulted = tests.where(_isResulted).length;
    final prelim = [for (final t in tests) if (_preliminary.contains(t) && _hasValue(t)) t];
    final unfinished = {
      for (final t in tests)
        if (_missingFor(t).isNotEmpty) t: _missingFor(t),
    };
    final complete = _willComplete;
    final color = complete ? colors.successStrong : colors.warningStrong;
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
    return _banner(
      key: const Key('lab-completion-status'),
      hue: color,
      child: Text(
        text,
        style: context.text.bodySmall.copyWith(color: color, fontWeight: FontWeight.w600),
      ),
    );
  }

  Widget _buildTestEntry(String test) {
    final colors = context.colors;
    final ctrl = _testCtrl(test);
    final isBloodGroupTest = _isBloodGroupTest(test);
    final match = LabTest.forOrderedTest(test, _catalog);
    final usesComponents = _usesComponentForm(test, match);
    final isNa = ctrl.text == 'N/A' || ctrl.text == 'NA';

    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.lg),
      child: AppInset(
        key: Key('lab-test-entry-$test'),
        padding: const EdgeInsets.all(AppSpacing.mdPlus),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: double.infinity,
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.xs,
                children: [
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(match?.name ?? test, style: context.text.cardTitle),
                      if (match != null)
                        Text(
                          [
                            match.code,
                            match.specimenType,
                            if (match.isSendOut)
                              'send-out${match.sendOutFacility == null || match.sendOutFacility!.isEmpty ? '' : ' to ${match.sendOutFacility}'}',
                          ].join(' · '),
                          style: context.text.caption,
                        ),
                    ],
                  ),
                  Wrap(
                    spacing: AppSpacing.xsPlus,
                    runSpacing: AppSpacing.xs,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (!existingRequest!.isCompleted)
                        FilterChip(
                          key: Key('lab-preliminary-$test'),
                          label: const Text('Preliminary', style: AppTypography.caption),
                          tooltip: 'The value may still change, such as a culture before identification',
                          selected: _preliminary.contains(test),
                          showCheckmark: true,
                          visualDensity: VisualDensity.compact,
                          color: AppChip.fill(
                            context,
                            selected: AppColors.tint(colors.warningStrong, alpha: AppOpacity.tintStrong),
                          ),
                          checkmarkColor: colors.warningStrong,
                          onSelected: (on) => setState(() => on ? _preliminary.add(test) : _preliminary.remove(test)),
                        ),
                      OutlinedButton.icon(
                        onPressed: () => isNa ? setState(() => ctrl.text = '') : _markNotRun([test]),
                        icon: const Icon(LucideIcons.ban, size: AppDimensions.iconXs),
                        label: Text(isNa ? 'Remove N/A' : 'Tag N/A', style: AppTypography.bodySmall),
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.smPlus, vertical: AppSpacing.xs),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            if (isBloodGroupTest) ...[
              _buildBloodGroupSelector(test),
              const SizedBox(height: AppSpacing.sm),
            ],
            if (usesComponents) ...[
              _buildComponentForm(test, match!),
              const SizedBox(height: AppSpacing.sm),
            ],
            TextField(
              controller: ctrl,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                labelText: 'Result / Summary for ${match?.name ?? test}',
                hintText: isBloodGroupTest
                    ? 'e.g. A, Rh +ve or O+'
                    : (usesComponents ? 'Auto-generated from fields above or custom text...' : 'Enter numerical value or findings...'),
                isDense: true,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBloodGroupSelector(String testName) {
    final colors = context.colors;
    final ctrl = testValueCtrls[testName];
    final currentText = ctrl?.text ?? '';
    final chipLabel = AppTypography.label.copyWith(fontWeight: FontWeight.bold);
    final rowLabel = context.text.label.copyWith(fontWeight: FontWeight.bold);

    final onRecord = patient.bloodGroup?.trim() ?? '';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (onRecord.isNotEmpty) ...[
          Text(
            'On the patient\'s record: $onRecord. That is not this specimen\'s result - '
            'group it here, as the bench reads it. It is kept as another sample: '
            'one that agrees confirms the group, one that disagrees disputes it, '
            'and neither changes it.',
            key: const Key('lab-blood-group-on-record'),
            style: context.text.bodySmall,
          ),
          const SizedBox(height: AppSpacing.sm),
        ],
        Text(
          'Blood Group & Rh Type Quick Selector:',
          style: rowLabel.copyWith(color: colors.accent),
        ),
        const SizedBox(height: AppSpacing.sm),
        Wrap(
          spacing: AppSpacing.xsPlus,
          runSpacing: AppSpacing.xsPlus,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Padding(
              padding: const EdgeInsets.only(right: AppSpacing.xxs),
              child: Text('ABO Group:', style: rowLabel),
            ),
            ...['A', 'B', 'AB', 'O'].map((abo) {
              final isSelected = currentText.startsWith(abo) &&
                  (currentText.length == abo.length || currentText[abo.length] == ',' || currentText[abo.length] == ' ');
              return ChoiceChip(
                label: Text(abo, style: chipLabel),
                selected: isSelected,
                color: AppChip.fill(context, selected: colors.selected),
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
            }),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        Wrap(
          spacing: AppSpacing.xsPlus,
          runSpacing: AppSpacing.xsPlus,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Padding(
              padding: const EdgeInsets.only(right: AppSpacing.xxs),
              child: Text('Rh Factor:', style: rowLabel),
            ),
            ...['Rh +ve', 'Rh -ve'].map((rh) {
              final isSelected = currentText.contains(rh);
              return ChoiceChip(
                label: Text(rh, style: chipLabel),
                selected: isSelected,
                color: AppChip.fill(context, selected: colors.selected),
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
            }),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        Wrap(
          spacing: AppSpacing.xsPlus,
          runSpacing: AppSpacing.xsPlus,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text('Presets:', style: context.text.caption.copyWith(fontWeight: FontWeight.bold)),
            ...['A+', 'A-', 'B+', 'B-', 'AB+', 'AB-', 'O+', 'O-', 'N/A'].map((preset) {
              final isSelected = currentText.trim() == preset ||
                  (preset == 'N/A' && (currentText.trim() == 'N/A' || currentText.trim() == 'NA'));
              return ActionChip(
                label: Text(preset, style: AppTypography.badge),
                color: AppChip.fill(context, unselected: isSelected ? colors.selected : null),
                side: isSelected ? BorderSide(color: colors.accent, width: 1.5) : null,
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

  /// The width a parameter's field asks for at 100% text, grown with the
  /// user's text size and never wider than the box it sits in: a number with
  /// its unit, a choice, or a line of text.
  static const double _numberFieldWidth = 210;
  static const double _choiceFieldWidth = 220;
  static const double _textFieldWidth = 300;

  /// One field per catalog parameter: a number with its unit and the range
  /// that applies to this patient, a choice from the parameter's options, or
  /// free text.
  Widget _buildComponentForm(String testName, LabTest test) {
    final colors = context.colors;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
      child: SizedBox(
        width: double.infinity,
        child: AppCard(
          key: Key('lab-components-$testName'),
          borderColor: AppColors.tintBorder(colors.accent),
          radius: AppRadius.inset,
          padding: AppInsets.cardDense,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(LucideIcons.binary, size: AppDimensions.iconXs, color: colors.accent),
                  const SizedBox(width: AppSpacing.xsPlus),
                  Expanded(
                    child: Text(
                      '${test.components.length} parameter${test.components.length == 1 ? '' : 's'}',
                      style: context.text.label.copyWith(fontWeight: FontWeight.bold, color: colors.accent),
                    ),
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
                      foregroundColor: colors.textMuted,
                      textStyle: AppTypography.caption,
                      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm, vertical: AppSpacing.xxs),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: const Text('Clear'),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
              LayoutBuilder(
                builder: (context, constraints) => Wrap(
                  spacing: AppSpacing.md,
                  runSpacing: AppSpacing.md,
                  children: [
                    for (final c in test.components) _buildComponentField(testName, test, c, constraints.maxWidth),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// The flag beside a number as it is typed: its hue is the flag's own.
  Widget _flagBadge(LabResultFlag flag) {
    final label = switch (flag) {
      LabResultFlag.criticalHigh => 'CRIT ▲',
      LabResultFlag.criticalLow => 'CRIT ▼',
      LabResultFlag.high => 'HIGH ▲',
      LabResultFlag.low => 'LOW ▼',
      _ => 'NORMAL',
    };
    final shown = label == 'NORMAL' ? LabResultFlag.normal : flag;
    return AppBadge(label: label, color: shown.color, outlined: shown != LabResultFlag.normal);
  }

  Widget _buildComponentField(String testName, LabTest test, LabTestComponent c, double maxWidth) {
    final colors = context.colors;
    final ctrl = _componentCtrl(testName, c.code);
    final key = Key('lab-component-${testName}_${c.code}');
    void changed() => setState(() => _syncComponentSummary(testName, test));
    double widthFor(double logical) => math.min(maxWidth, AppDimensions.scaled(context, logical));

    if (c.resultType == LabResultTypes.select && c.options.isNotEmpty) {
      final current = c.options.contains(ctrl.text) ? ctrl.text : null;
      return SizedBox(
        width: widthFor(_choiceFieldWidth),
        child: DropdownButtonFormField<String>(
          key: key,
          isExpanded: true,
          // Options wrap rather than lose their ending; each item takes the
          // height its text needs.
          itemHeight: null,
          initialValue: current,
          decoration: InputDecoration(
            labelText: c.name,
            helperText: c.refRangeText == null ? null : 'Expected: ${c.refRangeText}',
            helperStyle: context.text.clinicalMeta,
            helperMaxLines: 3,
            isDense: true,
            contentPadding: AppInsets.field,
          ),
          items: [
            DropdownMenuItem<String>(value: null, child: Text('—', style: TextStyle(color: colors.textFaint))),
            for (final o in c.options) DropdownMenuItem(value: o, child: Text(o)),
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
        flagBadge = _flagBadge(c.evaluateFlag(numVal, gender: _gender, ageDays: _ageDays));
      }
    } else {
      helper = c.refRangeText == null ? null : 'Expected: ${c.refRangeText}';
    }
    final unit = c.unit != null && c.unit!.isNotEmpty ? c.unit : null;
    return SizedBox(
      width: widthFor(numeric ? _numberFieldWidth : _textFieldWidth),
      child: TextField(
        key: key,
        controller: ctrl,
        keyboardType: numeric
            ? const TextInputType.numberWithOptions(decimal: true, signed: true)
            : TextInputType.text,
        onChanged: (_) => changed(),
        decoration: InputDecoration(
          labelText: c.name,
          // The unit stays in the field; the flag sits under it, beside the
          // range, so neither squeezes the value at a large text size.
          suffixText: unit,
          suffixStyle: context.text.clinicalMeta,
          counter: flagBadge,
          helperText: helper,
          helperStyle: context.text.clinicalMeta,
          helperMaxLines: 3,
          isDense: true,
          contentPadding: AppInsets.field,
        ),
      ),
    );
  }
}
