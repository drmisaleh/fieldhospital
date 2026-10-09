import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:go_router/go_router.dart';
import 'package:icrc_fieldhospital/app/theme/app_theme.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/app_permissions.dart';
import 'package:icrc_fieldhospital/data/models/role_definition.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_step.dart';
import 'package:icrc_fieldhospital/data/models/clinical_plan_model.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/lab_models.dart';
import 'package:icrc_fieldhospital/data/models/order_history.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/data/models/standing_order_schedule.dart';
import 'package:icrc_fieldhospital/data/models/user_profile.dart';
import 'package:icrc_fieldhospital/data/repositories/auth_repository.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/data/services/device_settings.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/ui/features/common/widgets/app_toast.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/clinical_action_center_widget.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/clinical_plan_card.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/order_row.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/verbal_order_dialog.dart';
import 'package:icrc_fieldhospital/ui/design_system/app_dialog.dart';
import 'package:icrc_fieldhospital/ui/design_system/app_states.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:intl/intl.dart';

/// Stands in for the chart and its database. It holds the encounter's plans
/// and orders as the chart's streams do - [pushPlans] is a new plan arriving
/// over realtime - and records every live query the action centre or its
/// cards open for themselves.
class _EncounterDb extends MockDatabaseService {
  _EncounterDb({
    List<ClinicalPlan>? plans = const [],
    List<ClinicalAction>? orders = const [],
    this.labResults = const [],
    this.standingChecks = const [],
    this.lastVitalsAt,
  }) : chart = ValueNotifier((plans, orders));

  /// Each time a standing order was carried out, and when vitals were last
  /// taken, as the chart hands them on.
  final List<StandingOrderCheck> standingChecks;
  final DateTime? lastVitalsAt;

  /// Standing orders recorded as done from the tab.
  final recordedChecks = <String>[];

  /// Orders acknowledged from the tab, one call at a time.
  final acknowledged = <List<String>>[];

  /// Orders discontinued from the tab, and why.
  final discontinued = <(String id, String reason)>[];

  @override
  Future<void> discontinueOrder(String actionId, String reason) async =>
      discontinued.add((actionId, reason));

  /// Orders cancelled from the tab, and why.
  final cancelled = <(String id, String reason)>[];

  @override
  Future<void> cancelOrder(String actionId, String reason) async =>
      cancelled.add((actionId, reason));

  /// What action_events holds, by order.
  final events = <ActionEvent>[];

  /// Orders added to a plan from the tab (Repeat), and standing orders
  /// replaced (Modify), with the reason.
  final added = <(String planId, ClinicalAction order)>[];
  final replaced = <(String id, String reason, ClinicalAction replacement)>[];

  @override
  Future<String> addToClinicalPlan({
    required ClinicalPlan plan,
    required List<ClinicalAction> actions,
  }) async {
    for (final a in actions) {
      added.add((plan.id, a));
    }
    return plan.id;
  }

  /// Orders placed outside any plan from the tab (Repeat).
  final placed = <ClinicalAction>[];

  @override
  Future<String> placeOrders({
    required String patientId,
    required String encounterId,
    required List<ClinicalAction> actions,
  }) async {
    placed.addAll(actions);
    return 'list';
  }

  /// Held orders released from the tab, one call at a time.
  final released = <List<String>>[];

  @override
  Stream<List<LabResult>> getLabResultsForPatientStream(String patientId) =>
      Stream.value(labResults);

  /// Verbal orders entered from the tab, and orders cosigned.
  final verbalOrders = <(ClinicalAction order, String mode, String doctorId)>[];
  final cosigned = <String>[];

  @override
  Future<String> enterVerbalOrder({
    required String encounterId,
    required ClinicalAction order,
    required String mode,
    required String orderedById,
  }) async {
    verbalOrders.add((order, mode, orderedById));
    return 'new';
  }

  /// Why each order was cosigned, when it was cosigned for another doctor.
  final cosignReasons = <String, String?>{};

  @override
  Future<void> cosignOrder(String actionId, {String? reason}) async {
    cosigned.add(actionId);
    cosignReasons[actionId] = reason;
  }

  @override
  Future<int> releaseOrders(List<String> actionIds) async {
    released.add(actionIds);
    return actionIds.length;
  }

  @override
  Future<String> replaceOrder(String actionId, String reason, ClinicalAction replacement) async {
    replaced.add((actionId, reason, replacement));
    return 'new';
  }

  @override
  Future<List<ActionEvent>> getActionEvents(String actionId) async =>
      [for (final e in events) if (e.actionId == actionId) e];

  @override
  Future<int> acknowledgeOrders(List<String> actionIds) async {
    acknowledged.add(actionIds);
    return actionIds.length;
  }

  @override
  Future<void> recordStandingOrderCheck(String actionId, {String? note}) async =>
      recordedChecks.add(actionId);

  /// The encounter's structured lab results, as the chart hands them on.
  final List<LabResult> labResults;

  final ValueNotifier<(List<ClinicalPlan>?, List<ClinicalAction>?)> chart;
  final opened = <String>[];
  final signedOff = <String>[];
  final statusUpdates = <(String id, String status)>[];

  /// Orders the server refuses to update, and in what words.
  final refused = <String, String>{};

  @override
  Future<void> updateActionStatus({
    required String collectionName,
    required String actionId,
    required String newStatus,
    String? notes,
    DateTime? scheduledAt,
  }) async {
    if (refused[actionId] case final why?) throw StateError(why);
    statusUpdates.add((actionId, newStatus));
    if (scheduledAt != null) scheduledFor[actionId] = scheduledAt;
  }

  /// When each study was scheduled for.
  final scheduledFor = <String, DateTime>{};

  /// What each sign-off said was done about a critical result.
  final criticalResponses = <String, String?>{};

  @override
  Future<void> reviewResult(String actionId, {String? criticalResponse}) async {
    signedOff.add(actionId);
    criticalResponses[actionId] = criticalResponse;
  }

  void pushPlans(List<ClinicalPlan> next) => chart.value = (next, chart.value.$2);

  @override
  Stream<List<ClinicalPlan>> getPlansForEncounterStream(String encounterId) {
    opened.add('plans of the encounter');
    return Stream.value(chart.value.$1 ?? const []);
  }

  @override
  Stream<List<ClinicalAction>> getActionsForEncounterStream(String encounterId) {
    opened.add('orders of the encounter');
    return super.getActionsForEncounterStream(encounterId);
  }

  @override
  Stream<List<ClinicalAction>> getActionsForPlanStream(String planId) {
    opened.add('orders of $planId');
    return super.getActionsForPlanStream(planId);
  }

  @override
  Stream<List<MedicationOrderActionLog>> getMedicationOrderActionsForPlanStream(
    String planId,
  ) {
    opened.add('medication log of $planId');
    return super.getMedicationOrderActionsForPlanStream(planId);
  }
}

final _patient = Patient(
  id: 'p1',
  name: 'Test Patient',
  dateOfBirth: DateTime(1990, 1, 1),
  nationalId: 'p1',
  gender: Gender.female,
  phoneNumbers: const [],
  createdAt: DateTime(2026, 1, 1),
  updatedAt: DateTime(2026, 1, 1),
);

final _encounter = ClinicalService(
  id: 'e1',
  patientId: 'p1',
  type: ServiceType.admission,
  timestamp: DateTime(2026, 9, 29),
);

/// An order in [planId], as a row brings it back, placed [ago] before now.
ClinicalAction order(
  String id,
  String planId,
  ActionCategory category, {
  String? status,
  ActionPriority? priority,
  Duration ago = const Duration(hours: 1),
  Map<String, dynamic> fields = const {},
}) {
  final at = DateTime.now().subtract(ago).toUtc().toIso8601String();
  return parseClinicalActionFromMap({
    'id': id,
    'patientId': 'p1',
    'encounterId': 'e1',
    'planId': planId,
    'actionCategory': category.name,
    'createdAt': at,
    'updatedAt': at,
    'requestedBy': 'Dr. Haddad',
    'priority': ?priority?.name,
    'status': ?status,
    ...fields,
  });
}

ClinicalAction surgery(String id, {String planId = 'plan1', String? status}) =>
    order(id, planId, ActionCategory.surgery,
        status: status, fields: {'procedureName': 'Laparotomy'});

ClinicalAction procedure(String id, String planId, String name,
        {String? status, ActionPriority? priority, Duration ago = const Duration(hours: 1)}) =>
    order(id, planId, ActionCategory.procedure,
        status: status, priority: priority, ago: ago, fields: {'procedureName': name});

ClinicalAction lab(String id, String planId, String test,
        {String status = 'requested',
        Map<String, String>? results,
        Map<String, dynamic> extra = const {}}) =>
    order(id, planId, ActionCategory.laboratory, status: status, fields: {
      'tests': [test],
      'testResults': ?results,
      ...extra,
    });

/// A lab with its result entered an hour ago.
ClinicalAction resultedLab(String id, {Map<String, dynamic> review = const {}}) => lab(
      id,
      'plan1',
      'FBC',
      status: 'completed',
      results: {'Hb': '9.2 g/dL'},
      extra: {'completedAt': '2026-09-29T10:00:00.000Z', ...review},
    );

/// A sign-off of the result entered at 10:00, [ago] before now.
Map<String, dynamic> signedOffBy(String name, Duration ago, {bool backfilled = false}) => {
      'resultReviewedAt': DateTime.now().subtract(ago).toUtc().toIso8601String(),
      'resultReviewedBy': name,
      'resultReviewedFor': '2026-09-29T10:00:00.000Z',
      if (backfilled) 'resultReviewBackfilled': true,
    };

/// Nursing's acknowledgement in an order's map, as acknowledge_orders
/// writes it.
final seenByNursing = {
  'acknowledgedAt': DateTime.now().subtract(const Duration(hours: 2)).toUtc().toIso8601String(),
  'acknowledgedById': 'n1',
  'acknowledgedBy': 'Nurse Amal',
};

ClinicalPlan plan(String id, String title, {PlanStatus status = PlanStatus.active}) =>
    ClinicalPlan(
      id: id,
      patientId: 'p1',
      encounterId: 'e1',
      title: title,
      planType: PlanType.wardRoundPlan,
      createdAt: DateTime(2026, 9, 29, 8),
      updatedAt: DateTime(2026, 9, 29, 8),
      status: status,
    );

void main() {
  tearDown(Get.reset);
  tearDown(AppToast.toasts.clear);

  Future<void> pumpCentre(
    WidgetTester tester, {
    required String role,
    required _EncounterDb db,
    bool settle = true,
    double width = 1400,
    double height = 2400,
    double textScale = 1,
    ThemeData? theme,
    Object? ordersError,
    Object? labResultsError,
  }) async {
    Get.put<DatabaseService>(db);
    final auth = Get.put(AuthController(AuthRepository(MockAuthService())));
    auth.user.value = UserProfile(
      uid: 'u1',
      name: 'Test Clinician',
      email: 't@x.org',
      role: role,
    );
    // The role matrix loads asynchronously from onInit.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(auth.permissionsReady, isTrue, reason: 'roles did not load');

    tester.view.physicalSize = Size(width, height);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          // The tab scrolls itself, building its rows as they come into view.
          builder: (_, _) => Scaffold(
            body: ValueListenableBuilder(
              valueListenable: db.chart,
              builder: (_, chart, _) => ClinicalActionCenterWidget(
                encounterId: 'e1',
                patient: _patient,
                encounter: _encounter,
                plans: chart.$1,
                actions: chart.$2,
                labResults: db.labResults,
                standingChecks: db.standingChecks,
                lastVitalsAt: db.lastVitalsAt,
                ordersError: ordersError,
                labResultsError: labResultsError,
              ),
            ),
          ),
        ),
        GoRoute(
          path: '/dossier/:id',
          builder: (_, state) => Text('dossier ${state.pathParameters['id']}'),
        ),
        GoRoute(
          path: '/lab-portal/:id',
          builder: (_, state) => Text('lab record ${state.pathParameters['id']}'),
        ),
        GoRoute(
          path: '/encounters/:id/plan',
          builder: (_, state) => Text('plan form ${state.uri.queryParameters['section']}'),
        ),
        GoRoute(
          path: '/encounters/:id/order',
          builder: (_, state) => Text('order form ${state.uri.queryParameters['section']}'),
        ),
        GoRoute(
          path: '/encounters/:id/:tab',
          builder: (_, state) => Text('chart ${state.pathParameters['tab']}'),
        ),
      ],
    );
    await tester.pumpWidget(MaterialApp.router(
      routerConfig: router,
      theme: theme,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
    ));
    // A spinner never settles.
    settle ? await tester.pumpAndSettle() : await tester.pump();
  }

  Future<void> chooseFilter(WidgetTester tester, String label) async {
    await tester.tap(find.widgetWithText(ChoiceChip, label));
    await tester.pumpAndSettle();
  }

  Future<void> chooseView(WidgetTester tester, String label) async {
    await tester.tap(find.text(label));
    await tester.pumpAndSettle();
  }

  /// Full or Compact: icons, found by their tooltips.
  Future<void> chooseDensity(WidgetTester tester, String tooltip) async {
    await tester.tap(find.byTooltip(tooltip));
    await tester.pumpAndSettle();
  }

  Finder row(String id) => find.byKey(Key('order-row-$id'));

  /// A lab opens its result; its history is a step on from there.
  Future<void> openHistory(WidgetTester tester, String id) async {
    await tester.tap(row(id));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(Key('result-history-$id')));
    await tester.pumpAndSettle();
  }
  double top(WidgetTester tester, String id) => tester.getTopLeft(row(id)).dy;

  testWidgets('By plan puts the plan with the most pressing order first', (tester) async {
    await pumpCentre(
      tester,
      role: 'doctor',
      db: _EncounterDb(
        // Newest first, as they arrive.
        plans: [plan('plan2', 'Ward round'), plan('plan1', 'Admission plan')],
        orders: [
          procedure('proc2', 'plan2', 'Dressing change'),
          procedure('proc1', 'plan1', 'Chest drain', priority: ActionPriority.stat),
        ],
      ),
    );
    await chooseView(tester, 'By plan');

    expect(
      tester.getTopLeft(find.text('Admission plan')).dy,
      lessThan(tester.getTopLeft(find.text('Ward round')).dy),
    );
  });

  group('it takes its neutral colours from the theme', () {
    // The header is an AppCard, which draws its shell with a DecoratedBox
    // (as a Container with a decoration does).
    Iterable<Color?> cardColours(WidgetTester tester) => tester
        .widgetList<DecoratedBox>(find.ancestor(
          of: find.text('Orders & Plan'),
          matching: find.byType(DecoratedBox),
        ))
        .map((d) => (d.decoration as BoxDecoration?)?.color);

    testWidgets('the theme\'s, when it has them', (tester) async {
      const marked = Color(0xFF123456);
      await pumpCentre(
        tester,
        role: 'doctor',
        db: _EncounterDb(orders: [lab('lab1', 'plan1', 'FBC')]),
        theme: ThemeData(extensions: [AppSurfaces.light.copyWith(card: marked)]),
      );
      expect(cardColours(tester), contains(marked));
    });

    testWidgets('the dark set on a dark theme without them', (tester) async {
      await pumpCentre(
        tester,
        role: 'doctor',
        db: _EncounterDb(),
        theme: ThemeData(brightness: Brightness.dark),
      );
      expect(cardColours(tester), contains(AppSurfaces.dark.card));
    });

    test('the app\'s themes carry the set for their brightness', () {
      expect(AppTheme.lightTheme.extension<AppSurfaces>(), same(AppSurfaces.light));
      expect(AppTheme.darkTheme.extension<AppSurfaces>(), same(AppSurfaces.dark));
    });
  });

  testWidgets('New plan opens the plan form, with no menu of sections', (tester) async {
    await pumpCentre(tester, role: 'doctor', db: _EncounterDb());
    expect(find.byKey(const Key('new-plan-menu')), findsNothing,
        reason: 'the form has its own section tabs');

    await tester.tap(find.byKey(const Key('new-plan-button')));
    await tester.pumpAndSettle();
    expect(find.text('plan form laboratory'), findsOneWidget);
  });

  group('it opens as a worklist', () {
    testWidgets('under its own name', (tester) async {
      await pumpCentre(tester, role: 'doctor', db: _EncounterDb());
      expect(find.text('Orders & Plan'), findsOneWidget);
      expect(find.text('Clinical Plan & Action Center'), findsNothing);
    });

    testWidgets('on what is still to do: most urgent first, then longest waiting', (
      tester,
    ) async {
      await pumpCentre(
        tester,
        role: 'doctor',
        db: _EncounterDb(
          plans: [plan('plan1', 'Admission plan')],
          orders: [
            procedure('newer', 'plan1', 'Dressing change', ago: const Duration(hours: 1)),
            procedure('older', 'plan1', 'Wound wash', ago: const Duration(hours: 6)),
            procedure('stat', 'plan1', 'Chest drain',
                priority: ActionPriority.emergency, ago: const Duration(minutes: 10)),
            procedure('done', 'plan1', 'Suture removal', status: 'performed'),
          ],
        ),
      );

      expect(row('done'), findsNothing, reason: 'Pending is where it opens');
      expect(top(tester, 'stat'), lessThan(top(tester, 'older')));
      expect(top(tester, 'older'), lessThan(top(tester, 'newer')));
    });

    testWidgets('each row says who ordered it and how long ago', (tester) async {
      await pumpCentre(
        tester,
        role: 'doctor',
        db: _EncounterDb(
          orders: [
            procedure('proc1', 'plan1', 'Wound wash',
                ago: const Duration(hours: 3, minutes: 5)),
          ],
        ),
      );
      expect(find.text('Ordered 3h ago by Dr. Haddad'), findsOneWidget);
    });

    testWidgets('a status reads as words, not a code', (tester) async {
      await pumpCentre(
        tester,
        role: 'doctor',
        db: _EncounterDb(orders: [lab('lab1', 'plan1', 'FBC', status: 'collected')]),
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('status-badge-lab1')),
          matching: find.text('Drawn'),
        ),
        findsOneWidget,
      );
      expect(find.text('COLLECTED'), findsNothing);
    });

    testWidgets('a result shows on its own row, still to do until it is read', (
      tester,
    ) async {
      await pumpCentre(
        tester,
        role: 'doctor',
        db: _EncounterDb(
          orders: [
            resultedLab('lab1'),
            order('rad1', 'plan1', ActionCategory.radiology, status: 'completed', fields: {
              'modality': 'X-ray',
              'bodySite': 'Chest',
              'reportSummary': 'No pneumothorax.',
              'completedAt': '2026-09-29T10:00:00.000Z',
            }),
          ],
        ),
      );

      // Pending, where the list opens: nobody has read them yet.
      expect(
        find.descendant(
          of: find.byKey(const Key('order-result-lab1')),
          matching: find.text('Hb 9.2 g/dL'),
        ),
        findsOneWidget,
      );
      expect(find.text('No pneumothorax.'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const Key('status-badge-lab1')),
          matching: find.text('New result'),
        ),
        findsOneWidget,
      );
    });
  });

  group('a lab\'s values carry their flags', () {
    LabResult value(
      String code,
      String name,
      String text,
      String unit,
      LabResultFlag flag, {
      DateTime? reportedAt,
    }) {
      final at = reportedAt ?? DateTime.utc(2026, 9, 29, 10);
      return LabResult(
        id: '$code-${at.millisecondsSinceEpoch}',
        actionId: 'lab1',
        patientId: 'p1',
        encounterId: 'e1',
        componentCode: code,
        componentName: name,
        unit: unit,
        textValue: text,
        flag: flag,
        reportedAt: at,
        createdAt: at,
      );
    }

    Finder valueOf(String code) => find.byKey(Key('lab-value-lab1-$code'));
    String textOf(WidgetTester tester, String code) => tester
        .widget<Text>(find.descendant(of: valueOf(code), matching: find.byType(Text)))
        .textSpan!
        .toPlainText();

    testWidgets('in words and an arrow, not colour alone', (tester) async {
      await pumpCentre(
        tester,
        role: 'doctor',
        db: _EncounterDb(
          orders: [resultedLab('lab1')],
          labResults: [
            value('hb', 'Hemoglobin', '9.2', 'g/dL', LabResultFlag.low),
            value('k', 'Potassium', '6.8', 'mmol/L', LabResultFlag.criticalHigh),
            value('na', 'Sodium', '139', 'mmol/L', LabResultFlag.normal),
          ],
        ),
      );

      expect(textOf(tester, 'hb'), 'Hemoglobin 9.2 g/dL ↓ Low');
      expect(textOf(tester, 'k'), 'Potassium 6.8 mmol/L ↑ Critical High');
      expect(textOf(tester, 'na'), 'Sodium 139 mmol/L', reason: 'a normal value is not flagged');
      expect(find.text('Critical result'), findsOneWidget);
      // The structured values replace the order's own text.
      expect(find.text('Hb 9.2 g/dL'), findsNothing);
    });

    testWidgets('from the latest entry only', (tester) async {
      await pumpCentre(
        tester,
        role: 'doctor',
        db: _EncounterDb(
          orders: [resultedLab('lab1')],
          labResults: [
            value('k', 'Potassium', '6.8', 'mmol/L', LabResultFlag.criticalHigh,
                reportedAt: DateTime.utc(2026, 9, 29, 8)),
            value('k', 'Potassium', '4.9', 'mmol/L', LabResultFlag.normal,
                reportedAt: DateTime.utc(2026, 9, 29, 10)),
          ],
        ),
      );
      expect(textOf(tester, 'k'), 'Potassium 4.9 mmol/L');
      expect(find.text('Critical result'), findsNothing);
    });

    testWidgets('a critical one nobody has read goes to the top', (tester) async {
      await pumpCentre(
        tester,
        role: 'doctor',
        db: _EncounterDb(
          orders: [
            procedure('stat', 'plan1', 'Chest drain',
                priority: ActionPriority.emergency, ago: const Duration(minutes: 10)),
            resultedLab('lab1'),
          ],
          labResults: [value('k', 'Potassium', '6.8', 'mmol/L', LabResultFlag.criticalHigh)],
        ),
      );
      // A routine lab, ordered an hour ago, above an emergency ordered since.
      expect(top(tester, 'lab1'), lessThan(top(tester, 'stat')));
    });

    testWidgets('and a result saved before them still shows as text', (tester) async {
      await pumpCentre(tester, role: 'doctor', db: _EncounterDb(orders: [resultedLab('lab1')]));
      expect(find.text('Hb 9.2 g/dL'), findsOneWidget);
      expect(valueOf('hb'), findsNothing);
    });
  });

  group('a critical result is signed off with what was done about it', () {
    final potassium = LabResult(
      id: 'k1',
      actionId: 'lab1',
      patientId: 'p1',
      encounterId: 'e1',
      componentCode: 'k',
      componentName: 'Potassium',
      unit: 'mmol/L',
      textValue: '6.8',
      flag: LabResultFlag.criticalHigh,
      reportedAt: DateTime.utc(2026, 9, 29, 10),
      createdAt: DateTime.utc(2026, 9, 29, 10),
    );
    Finder signOff() => find.byKey(const Key('confirm-critical-review'));
    bool enabled(WidgetTester tester) => tester.widget<FilledButton>(signOff()).onPressed != null;

    testWidgets('asked before it is signed off, and not signed off without it', (tester) async {
      final db = _EncounterDb(orders: [resultedLab('lab1')], labResults: [potassium]);
      await pumpCentre(tester, role: 'doctor', db: db);

      await tester.tap(find.byKey(const Key('action-step-lab1')));
      await tester.pumpAndSettle();
      expect(find.text('Sign off a critical result'), findsOneWidget);
      expect(enabled(tester), isFalse, reason: 'nothing said yet');
      await tester.enterText(find.byKey(const Key('critical-response-field')), '   ');
      await tester.pump();
      expect(enabled(tester), isFalse, reason: 'blank is not an answer');

      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(db.signedOff, isEmpty);
    });

    testWidgets('and signed off with the answer', (tester) async {
      final db = _EncounterDb(orders: [resultedLab('lab1')], labResults: [potassium]);
      await pumpCentre(tester, role: 'doctor', db: db);

      await tester.tap(find.byKey(const Key('action-step-lab1')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('critical-response-field')),
        '  Repeat K+ sent, calcium gluconate given  ',
      );
      await tester.pump();
      await tester.tap(signOff());
      await tester.pumpAndSettle();
      expect(db.signedOff, ['lab1']);
      expect(db.criticalResponses['lab1'], 'Repeat K+ sent, calcium gluconate given');
    });

    testWidgets('a result that is not critical is signed off without asking', (tester) async {
      final db = _EncounterDb(orders: [resultedLab('lab1')]);
      await pumpCentre(tester, role: 'doctor', db: db);
      await tester.tap(find.byKey(const Key('action-step-lab1')));
      await tester.pumpAndSettle();
      expect(signOff(), findsNothing);
      expect(db.signedOff, ['lab1']);
      expect(db.criticalResponses['lab1'], isNull);
    });

    testWidgets('and the row says what was done', (tester) async {
      await pumpCentre(
        tester,
        role: 'doctor',
        db: _EncounterDb(orders: [
          resultedLab('lab1', review: {
            ...signedOffBy('Dr. Haddad', const Duration(minutes: 5)),
            'resultReviewCriticalResponse': 'Calcium gluconate given',
          }),
        ], labResults: [potassium]),
      );
      await chooseFilter(tester, 'Completed');
      expect(find.text('Reviewed by Dr. Haddad, 5m ago'), findsOneWidget);
      expect(find.text('Acted on: Calcium gluconate given'), findsOneWidget);
    });
  });

  group('a clinician signs a result off', () {
    testWidgets('from the row', (tester) async {
      final db = _EncounterDb(orders: [resultedLab('lab1')]);
      await pumpCentre(tester, role: 'doctor', db: db);

      final step = find.byKey(const Key('action-step-lab1'));
      expect(find.descendant(of: step, matching: find.text('Mark reviewed')), findsOneWidget);
      await tester.tap(step);
      await tester.pumpAndSettle();
      expect(db.signedOff, ['lab1']);
    });

    testWidgets('which the ward and the laboratory are not offered', (tester) async {
      for (final role in ['nurse', 'labTech']) {
        await pumpCentre(tester, role: role, db: _EncounterDb(orders: [resultedLab('lab1')]));
        expect(find.byKey(const Key('action-step-lab1')), findsNothing, reason: role);
        expect(find.text('New result'), findsOneWidget, reason: '$role still sees it waiting');
        Get.reset();
      }
    });

    testWidgets('and then it is done, and says who read it', (tester) async {
      await pumpCentre(
        tester,
        role: 'doctor',
        db: _EncounterDb(orders: [
          resultedLab('lab1', review: signedOffBy('Dr. Haddad', const Duration(minutes: 65))),
        ]),
      );
      expect(row('lab1'), findsNothing, reason: 'no longer pending');

      await chooseFilter(tester, 'Completed');
      expect(find.text('Reviewed by Dr. Haddad, 1h ago'), findsOneWidget);
      expect(find.byKey(const Key('action-step-lab1')), findsNothing);
    });

    testWidgets('a result from before sign-off began is not asked about', (tester) async {
      await pumpCentre(
        tester,
        role: 'doctor',
        db: _EncounterDb(orders: [
          resultedLab('lab1', review: signedOffBy('', const Duration(days: 1), backfilled: true)),
        ]),
      );
      await chooseFilter(tester, 'Completed');
      expect(find.text('Entered before results were signed off'), findsOneWidget);
      expect(find.text('New result'), findsNothing);
    });
  });

  group('a row opens its order where it is worked on', () {
    testWidgets('a surgery, its dossier', (tester) async {
      await pumpCentre(tester, role: 'doctor', db: _EncounterDb(orders: [surgery('surg1')]));
      expect(find.text('Manage'), findsNothing);

      await tester.tap(row('surg1'));
      await tester.pumpAndSettle();
      expect(find.text('dossier surg1'), findsOneWidget);
    });

    testWidgets('but only for someone the dossier would let in', (tester) async {
      await pumpCentre(tester, role: 'labTech', db: _EncounterDb(orders: [surgery('surg1')]));
      expect(find.byKey(const Key('action-step-surg1')), findsNothing);

      await tester.tap(row('surg1'));
      await tester.pumpAndSettle();
      expect(find.text('dossier surg1'), findsNothing);
    });

    testWidgets('a lab, its result; the record page one step on, for the laboratory',
        (tester) async {
      await pumpCentre(
        tester,
        role: 'labTech',
        db: _EncounterDb(orders: [lab('lab1', 'plan1', 'FBC', status: 'received')]),
      );
      await tester.tap(row('lab1'));
      await tester.pumpAndSettle();
      // The result first - here, that there is none yet - not the entry form.
      expect(find.text('lab record lab1'), findsNothing);
      expect(find.byKey(const Key('lab-result-sheet-lab1')), findsOneWidget);
      expect(find.byKey(const Key('lab-result-none-lab1')), findsOneWidget);

      await tester.tap(find.byKey(const Key('result-enter-lab1')));
      await tester.pumpAndSettle();
      expect(find.text('lab record lab1'), findsOneWidget);
    });

    testWidgets('not that page for a clinician, whom it would turn away', (tester) async {
      await pumpCentre(
        tester,
        role: 'doctor',
        db: _EncounterDb(orders: [lab('lab1', 'plan1', 'FBC', status: 'received')]),
      );
      await tester.tap(row('lab1'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('lab-result-sheet-lab1')), findsOneWidget);
      expect(find.byKey(const Key('result-enter-lab1')), findsNothing);
      expect(find.text('lab record lab1'), findsNothing);
    });

    testWidgets('a disposition order, the chart\'s Disposition tab', (tester) async {
      await pumpCentre(
        tester,
        role: 'doctor',
        db: _EncounterDb(orders: [order('disp1', 'plan1', ActionCategory.disposition)]),
      );
      await tester.tap(row('disp1'));
      await tester.pumpAndSettle();
      expect(find.text('chart disposition'), findsOneWidget);
    });
  });

  group('a lab opens its result', () {
    LabResult value(String code, String name, String text, LabResultFlag flag,
            {DateTime? at, double? low, double? high}) =>
        LabResult(
          id: '$code-${(at ?? DateTime.utc(2026, 9, 29, 10)).millisecondsSinceEpoch}',
          actionId: 'lab1',
          patientId: 'p1',
          encounterId: 'e1',
          componentCode: code,
          componentName: name,
          unit: 'mmol/L',
          textValue: text,
          refRangeLow: low,
          refRangeHigh: high,
          flag: flag,
          reportedBy: 'Lab Tech Sami',
          reportedAt: at ?? DateTime.utc(2026, 9, 29, 10),
          createdAt: at ?? DateTime.utc(2026, 9, 29, 10),
        );

    String plain(WidgetTester tester, Finder f) => tester
        .widgetList<Text>(find.descendant(of: f, matching: find.byType(Text)))
        .map((t) => t.textSpan?.toPlainText() ?? t.data ?? '')
        .join(' | ');

    testWidgets('each value with its range and flag in words, and that it waits for review',
        (tester) async {
      final db = _EncounterDb(orders: [resultedLab('lab1')], labResults: [
        value('k', 'Potassium', '5.9', LabResultFlag.high,
            at: DateTime.utc(2026, 9, 29, 9), low: 3.5, high: 5.1),
        // Corrected a little later.
        value('k', 'Potassium', '5.6', LabResultFlag.high, low: 3.5, high: 5.1),
        value('na', 'Sodium', '139', LabResultFlag.normal, low: 135, high: 145),
      ]);
      await pumpCentre(tester, role: 'doctor', db: db);
      await tester.tap(row('lab1'));
      await tester.pumpAndSettle();

      final k = plain(tester, find.byKey(const Key('lab-result-value-lab1-k')));
      expect(k, contains('Potassium'));
      expect(k, contains('Ref 3.5–5.1 · amended, was 5.9'));
      expect(k, contains('5.6 mmol/L\n↑ High'));
      final na = plain(tester, find.byKey(const Key('lab-result-value-lab1-na')));
      expect(na, contains('139 mmol/L'));
      expect(na, isNot(contains('Normal')), reason: 'a normal value is not flagged');
      expect(find.textContaining('by Lab Tech Sami'), findsOneWidget);
      expect(find.text('Not yet signed off by a clinician.'), findsOneWidget);

      // Signed off from the sheet, as from the row.
      await tester.tap(find.byKey(const Key('result-review-lab1')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('lab-result-sheet-lab1')), findsNothing);
      expect(db.signedOff, ['lab1']);
    });

    testWidgets('once signed off, by whom and what was done about a critical value',
        (tester) async {
      await pumpCentre(
        tester,
        role: 'doctor',
        db: _EncounterDb(orders: [
          resultedLab('lab1', review: {
            ...signedOffBy('Dr. Haddad', const Duration(minutes: 65)),
            'resultReviewCriticalResponse': 'Calcium gluconate given',
          }),
        ]),
      );
      await chooseFilter(tester, 'Completed');
      await tester.tap(row('lab1'));
      await tester.pumpAndSettle();

      final sheet = find.byKey(const Key('lab-result-sheet-lab1'));
      expect(find.text('Signed off by Dr. Haddad, 1h ago.'), findsOneWidget);
      expect(
        find.descendant(of: sheet, matching: find.text('Acted on: Calcium gluconate given')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('result-review-lab1')), findsNothing);
      // Results entered before they were saved one by one: the order's text.
      expect(find.text('9.2 g/dL'), findsOneWidget);
    });

    testWidgets('the ward reads it, and is offered neither sign-off nor entry', (tester) async {
      await pumpCentre(tester, role: 'nurse', db: _EncounterDb(orders: [resultedLab('lab1')]));
      await chooseFilter(tester, 'All');
      await tester.tap(row('lab1'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('lab-result-sheet-lab1')), findsOneWidget);
      expect(find.byKey(const Key('result-review-lab1')), findsNothing);
      expect(find.byKey(const Key('result-enter-lab1')), findsNothing);
      expect(find.byKey(const Key('result-history-lab1')), findsOneWidget);
    });

    testWidgets('fits a phone at twice the text size', (tester) async {
      await pumpCentre(
        tester,
        role: 'doctor',
        width: 360,
        height: 1600,
        textScale: 2,
        db: _EncounterDb(orders: [resultedLab('lab1')], labResults: [
          value('k', 'Potassium', '6.8', LabResultFlag.criticalHigh, low: 3.5, high: 5.1),
        ]),
      );
      // By its title: lower down, the row's values open their trends.
      await tester.tapAt(tester.getTopLeft(row('lab1')) + const Offset(40, 16));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('lab-result-value-lab1-k')), findsOneWidget);
    });
  });

  group('an imaging study opens its report', () {
    ClinicalAction xray({String status = 'completed', Map<String, dynamic> extra = const {}}) =>
        order('rad1', 'plan1', ActionCategory.radiology, status: status, fields: {
          'modality': 'X-ray',
          'bodySite': 'Chest',
          'contrast': false,
          'clinicalIndication': 'Penetrating chest wound',
          if (status == 'completed') ...{
            'reportSummary': 'Small left pneumothorax, about 15%. No mediastinal shift.',
            'technicianNotes': 'Supine AP only: patient could not sit up.',
            'completedAt': '2026-09-29T10:00:00.000Z',
          },
          ...extra,
        });

    testWidgets('the study, the report in full, and that it waits for review', (tester) async {
      final db = _EncounterDb(orders: [xray()]);
      await pumpCentre(tester, role: 'doctor', db: db);
      await tester.tap(row('rad1'));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('imaging-report-sheet-rad1')), findsOneWidget);
      expect(find.text('X-ray · Chest'), findsOneWidget);
      expect(find.text('Indication: Penetrating chest wound'), findsOneWidget);
      expect(
        tester.widget<Text>(find.byKey(const Key('imaging-report-text-rad1'))).data,
        'Small left pneumothorax, about 15%. No mediastinal shift.',
      );
      expect(find.text('Radiographer note: Supine AP only: patient could not sit up.'),
          findsOneWidget);
      expect(find.text('Not yet signed off by a clinician.'), findsOneWidget);
      expect(find.byKey(const Key('result-enter-rad1')), findsNothing,
          reason: 'a clinician does not write the report');

      await tester.tap(find.byKey(const Key('result-review-rad1')));
      await tester.pumpAndSettle();
      expect(db.signedOff, ['rad1']);
    });

    testWidgets('signed off, it says by whom', (tester) async {
      await pumpCentre(
        tester,
        role: 'doctor',
        db: _EncounterDb(orders: [
          xray(extra: signedOffBy('Dr. Haddad', const Duration(minutes: 65))),
        ]),
      );
      await chooseFilter(tester, 'Completed');
      await tester.tap(row('rad1'));
      await tester.pumpAndSettle();
      expect(find.text('Signed off by Dr. Haddad, 1h ago.'), findsOneWidget);
      expect(find.byKey(const Key('result-review-rad1')), findsNothing);
    });

    testWidgets('not yet reported: says so, and the radiographer may add the report',
        (tester) async {
      await pumpCentre(tester, role: 'xrayTech', db: _EncounterDb(orders: [xray(status: 'requested')]));
      await chooseFilter(tester, 'All');
      await tester.tap(row('rad1'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('imaging-report-none-rad1')), findsOneWidget);
      expect(find.text('Review'), findsNothing, reason: 'nothing to sign off yet');

      await tester.tap(find.byKey(const Key('result-enter-rad1')));
      await tester.pumpAndSettle();
      expect(find.text('Add report'), findsNothing);
      expect(find.byKey(const Key('imaging-report-sheet-rad1')), findsNothing);
    });

    testWidgets('fits a phone at twice the text size', (tester) async {
      await pumpCentre(
        tester,
        role: 'doctor',
        width: 360,
        height: 1600,
        textScale: 2,
        db: _EncounterDb(orders: [xray()]),
      );
      await tester.tapAt(tester.getTopLeft(row('rad1')) + const Offset(40, 16));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('imaging-report-text-rad1')), findsOneWidget);
    });
  });

  group('an imaging critical finding is signed off with what was done about it', () {
    ClinicalAction chestFilm({Map<String, dynamic> extra = const {}}) =>
        order('rad1', 'plan1', ActionCategory.radiology, status: 'completed', fields: {
          'modality': 'X-ray',
          'bodySite': 'Chest',
          'reportSummary': 'Large left pneumothorax with mediastinal shift.',
          'criticalFinding': 'Left tension pneumothorax',
          'completedAt': '2026-09-29T10:00:00.000Z',
          ...extra,
        });

    test('the finding is kept with the report, and a blank one is none', () {
      final film = chestFilm() as RadiologyActionOrder;
      expect(film.criticalFinding, 'Left tension pneumothorax');
      expect(film.toMap()['criticalFinding'], 'Left tension pneumothorax');
      expect(film.copyWith(status: 'completed').criticalFinding, 'Left tension pneumothorax',
          reason: 'a save that rewrites the order keeps it');
      final blank = chestFilm(extra: {'criticalFinding': '  '}) as RadiologyActionOrder;
      expect(blank.criticalFinding, isNull);
      expect(hasCriticalResult(film, const []), isTrue);
      expect(hasCriticalResult(blank, const []), isFalse);
    });

    testWidgets('it needs attention, flagged, and its report says what is critical',
        (tester) async {
      await pumpCentre(
        tester,
        role: 'doctor',
        db: _EncounterDb(orders: [
          chestFilm(),
          procedure('proc1', 'plan1', 'Chest drain', priority: ActionPriority.stat),
        ]),
      );
      expect(find.text('Needs Attention'), findsOneWidget);
      expect(find.byKey(const Key('critical-finding-rad1')), findsOneWidget);
      // Above even a STAT order: a critical result nobody has read comes first.
      expect(top(tester, 'rad1'), lessThan(top(tester, 'proc1')));

      await tester.tapAt(tester.getTopLeft(row('rad1')) + const Offset(40, 16));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('imaging-critical-rad1')), findsOneWidget);
      expect(find.text('Critical finding: Left tension pneumothorax'), findsOneWidget);
    });

    testWidgets('signed off only with the answer, from the row or the sheet', (tester) async {
      final db = _EncounterDb(orders: [chestFilm()]);
      await pumpCentre(tester, role: 'doctor', db: db);

      await tester.tap(find.byKey(const Key('action-step-rad1')));
      await tester.pumpAndSettle();
      expect(find.text('Sign off a critical result'), findsOneWidget);
      expect(find.byKey(const Key('critical-response-finding')), findsOneWidget);
      expect(
        tester.widget<FilledButton>(find.byKey(const Key('confirm-critical-review'))).onPressed,
        isNull,
        reason: 'nothing said yet',
      );
      await tester.enterText(
        find.byKey(const Key('critical-response-field')),
        'Needle decompression, chest drain placed',
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('confirm-critical-review')));
      await tester.pumpAndSettle();
      expect(db.signedOff, ['rad1']);
      expect(db.criticalResponses['rad1'], 'Needle decompression, chest drain placed');
    });

    testWidgets('once signed off, the report says what was done', (tester) async {
      await pumpCentre(
        tester,
        role: 'doctor',
        db: _EncounterDb(orders: [
          chestFilm(extra: {
            ...signedOffBy('Dr. Haddad', const Duration(minutes: 30)),
            'resultReviewCriticalResponse': 'Needle decompression, chest drain placed',
          }),
        ]),
      );
      expect(find.text('Needs Attention'), findsNothing, reason: 'signed off: not pending');
      await chooseFilter(tester, 'Completed');
      await tester.tapAt(tester.getTopLeft(row('rad1')) + const Offset(40, 16));
      await tester.pumpAndSettle();
      final sheet = find.byKey(const Key('imaging-report-sheet-rad1'));
      expect(
        find.descendant(
            of: sheet, matching: find.text('Acted on: Needle decompression, chest drain placed')),
        findsOneWidget,
      );
    });
  });

  group('it is usable on a ward tablet', () {
    testWidgets('a step is at least a 48dp target', (tester) async {
      await pumpCentre(
        tester,
        role: 'doctor',
        db: _EncounterDb(orders: [lab('lab1', 'plan1', 'FBC')]),
      );
      final size = tester.getSize(find.byKey(const Key('action-step-lab1')));
      expect(size.height, greaterThanOrEqualTo(48));
      expect(size.width, greaterThanOrEqualTo(48));
    });

    testWidgets('nothing runs off a phone-width screen', (tester) async {
      await pumpCentre(
        tester,
        role: 'doctor',
        width: 400,
        db: _EncounterDb(
          plans: [plan('plan1', 'Admission plan')],
          orders: [
            lab('lab1', 'plan1', 'Full blood count'),
            procedure('proc1', 'plan1', 'Wound wash'),
          ],
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.text('Orders & Plan'), findsOneWidget);

      await chooseView(tester, 'By plan');
      expect(tester.takeException(), isNull);
    });

    testWidgets('nothing runs off a phone at twice the text size, full or compact',
        (tester) async {
      await pumpCentre(
        tester,
        role: 'doctor',
        width: 360,
        height: 8000,
        textScale: 2,
        db: _EncounterDb(
          plans: [plan('plan1', 'Admission plan')],
          orders: [
            resultedLab('lab1'),
            procedure('proc1', 'plan1', 'Chest drain', priority: ActionPriority.stat),
            procedure('proc2', 'plan1', 'Wound wash'),
          ],
        ),
      );
      // An overflow fails the test of itself, header and toolbar included.
      await chooseFilter(tester, 'All');
      expect(find.text('Needs Attention'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await chooseDensity(tester, 'Compact list');
      expect(tester.takeException(), isNull);
      await chooseView(tester, 'By plan');
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('a status filter keeps its colour and icon under the pointer', (tester) async {
    await pumpCentre(tester, role: 'doctor', db: _EncounterDb(orders: [procedure('p1', 'plan1', 'Wash')]));
    final chosen = tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Pending'));
    final other = tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Ongoing'));
    final hue = chosen.side!.color;
    // It used to lose its fill when hovered: white text on a white card.
    expect(chosen.color!.resolve({WidgetState.selected, WidgetState.hovered}), hue);
    expect(chosen.color!.resolve({WidgetState.selected}), hue);
    expect(chosen.showCheckmark, isFalse, reason: 'its own icon, not a checkmark');
    // One not chosen tints in its own hue, and is plain otherwise.
    expect(other.color!.resolve({WidgetState.hovered}), isNotNull);
    expect(other.color!.resolve(<WidgetState>{}), isNull);
  });

  testWidgets('each order type counts what the status filter shows', (tester) async {
    await pumpCentre(
      tester,
      role: 'doctor',
      db: _EncounterDb(orders: [
        lab('lab1', 'plan1', 'FBC'),
        lab('lab2', 'plan1', 'U&E'),
        procedure('proc1', 'plan1', 'Wound wash', status: 'performed'),
      ]),
    );
    String shown() => tester.widget<Text>(find.byKey(const Key('category-filter-label'))).data!;
    Future<void> open() async {
      await tester.tap(find.byKey(const Key('category-filter')));
      await tester.pumpAndSettle();
    }

    String item(String key) => tester
        .widget<Text>(find.descendant(of: find.byKey(Key('category-chip-$key')), matching: find.byType(Text)).last)
        .data!;
    Future<void> close() async {
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
    }

    // Pending, where it opens: two labs; the done procedure is not listed.
    expect(shown(), 'All types · 2');
    await open();
    expect(item('laboratory'), 'Laboratory · 2');
    expect(find.byKey(const Key('category-chip-procedure')), findsNothing);
    expect(find.byKey(const Key('category-chip-surgery')), findsNothing);
    await close();

    await chooseFilter(tester, 'All');
    expect(shown(), 'All types · 3');
    await open();
    expect(item('procedure'), 'Procedure · 1');

    // The chosen type stays, at nought, so it can be unchosen.
    await tester.tap(find.byKey(const Key('category-chip-procedure')));
    await tester.pumpAndSettle();
    await chooseFilter(tester, 'Pending');
    expect(shown(), 'Procedure · 0');
    await open();
    expect(item('procedure'), 'Procedure · 0');
    await close();
  });

  group('the filters choose orders by where they stand', () {
    // plan1: a lab waiting to be drawn and a procedure done.
    // plan2 (completed): a procedure done.
    // plan3: only a cancelled surgery.
    // plan4: continuous monitoring in force, never due.
    _EncounterDb encounter() => _EncounterDb(
      plans: [
        plan('plan1', 'Admission plan'),
        plan('plan2', 'Resuscitation plan', status: PlanStatus.completed),
        plan('plan3', 'Theatre plan'),
        plan('plan4', 'Observation plan'),
      ],
      orders: [
        lab('lab1', 'plan1', 'FBC'),
        procedure('proc1', 'plan1', 'Wound wash', status: 'performed'),
        procedure('proc2', 'plan2', 'Chest drain', status: 'performed'),
        surgery('surg1', planId: 'plan3', status: 'cancelled'),
        order('mon1', 'plan4', ActionCategory.monitoring,
            fields: {'parameter': 'Cardiac monitor', 'frequency': 'continuous'}),
      ],
    );

    testWidgets('Pending shows only what waits, in the plans that have some', (
      tester,
    ) async {
      await pumpCentre(tester, role: 'doctor', db: encounter());
      await chooseView(tester, 'By plan');

      expect(find.text('Admission plan'), findsOneWidget);
      expect(find.text('FBC'), findsOneWidget);
      // Done, in a plan that is still open: it used to be listed as pending.
      expect(find.text('Wound wash'), findsNothing);
      expect(find.text('Resuscitation plan'), findsNothing);
      expect(find.text('Theatre plan'), findsNothing,
          reason: 'a cancelled surgery is not pending');
      expect(find.text('Observation plan'), findsNothing,
          reason: 'monitoring in force is under way, not pending');
    });

    testWidgets('Completed shows what was done, in whichever plan', (
      tester,
    ) async {
      await pumpCentre(tester, role: 'doctor', db: encounter());
      await chooseView(tester, 'By plan');
      await chooseFilter(tester, 'Completed');

      expect(find.text('Admission plan'), findsOneWidget);
      expect(find.text('Wound wash'), findsOneWidget);
      expect(find.text('FBC'), findsNothing);
      expect(find.text('Resuscitation plan'), findsOneWidget);
      expect(find.text('Theatre plan'), findsNothing,
          reason: 'cancelled is not completed');
    });

    testWidgets('Ongoing shows what is under way', (tester) async {
      await pumpCentre(tester, role: 'doctor', db: encounter());
      await chooseView(tester, 'By plan');
      await chooseFilter(tester, 'Ongoing');

      expect(find.text('Observation plan'), findsOneWidget);
      expect(find.text('Cardiac monitor (continuous)'), findsOneWidget);
      expect(find.text('Admission plan'), findsNothing);
    });

    testWidgets('All shows every order, a cancelled one in grey', (tester) async {
      await pumpCentre(tester, role: 'doctor', db: encounter());
      await chooseFilter(tester, 'All');

      Color badgeColour(String id) => tester
          .widget<Text>(find.descendant(
            of: find.byKey(Key('status-badge-$id')),
            matching: find.byType(Text),
          ))
          .style!
          .color!;
      expect(badgeColour('surg1'), ActionStanding.withdrawn.color,
          reason: 'it used to be amber, like an order still to do');
      expect(badgeColour('mon1'), ActionStanding.ongoing.color);
      expect(badgeColour('lab1'), ActionStanding.pending.color);
      expect(badgeColour('proc1'), ActionStanding.done.color);

      await chooseFilter(tester, 'Pending');
      expect(find.byKey(const Key('status-badge-lab1')), findsOneWidget);
      expect(find.byKey(const Key('status-badge-surg1')), findsNothing);
      expect(find.byKey(const Key('status-badge-mon1')), findsNothing);
    });
  });

  group('the tab queries nothing the chart already holds', () {
    testWidgets('only an open card asks for its medication log', (tester) async {
      final db = _EncounterDb(
        plans: [plan('plan1', 'Admission plan'), plan('plan2', 'Ward round')],
        orders: [
          procedure('proc1', 'plan1', 'Wound wash'),
          procedure('proc2', 'plan2', 'Chest drain'),
        ],
      );
      await pumpCentre(tester, role: 'doctor', db: db);
      await chooseFilter(tester, 'All');
      await chooseView(tester, 'By plan');

      // It used to open the encounter's plans and orders again, and each
      // open card three queries of its own.
      expect(find.text('Wound wash'), findsOneWidget);
      expect(db.opened.toSet(), {'medication log of plan1'});
    });

    testWidgets('says it is loading until the chart has both lists', (
      tester,
    ) async {
      await pumpCentre(
        tester,
        role: 'doctor',
        db: _EncounterDb(plans: [plan('plan1', 'Admission plan')], orders: null),
        settle: false,
      );
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.text('No orders yet'), findsNothing);
    });
  });

  testWidgets('a plan arriving above keeps each card open or closed as it was',
      (tester) async {
    final db = _EncounterDb(
      plans: [plan('plan1', 'Admission plan')],
      orders: [
        procedure('proc1', 'plan1', 'Wound wash'),
        // More urgent than anything in plan1, so plan2 sorts above it.
        order('rad1', 'plan2', ActionCategory.radiology,
            priority: ActionPriority.emergency,
            fields: {'bodySite': 'Chest', 'modality': 'X-ray'}),
      ],
    );
    await pumpCentre(tester, role: 'doctor', db: db);
    await chooseFilter(tester, 'All');
    await chooseView(tester, 'By plan');

    // The only plan opens; the clinician closes it.
    expect(find.text('Wound wash'), findsOneWidget);
    await tester.tap(find.text('Admission plan'));
    await tester.pumpAndSettle();
    expect(find.text('Wound wash'), findsNothing);

    // A newer plan arrives and sorts above it.
    db.pushPlans([plan('plan2', 'Ward round'), plan('plan1', 'Admission plan')]);
    await tester.pumpAndSettle();

    // Cards were matched by position: the closed state passed to the new
    // plan, and the old plan came back as a fresh card.
    expect(find.text('Wound wash'), findsNothing,
        reason: 'the plan the clinician closed stays closed');
    expect(find.byKey(const Key('status-badge-rad1')), findsOneWidget,
        reason: 'the new plan, now first, opens as the first one does');
  });

  group('an order is placed on its own, outside any plan', () {
    testWidgets('Order is the main way in, and opens the order form', (tester) async {
      await pumpCentre(tester, role: 'doctor', db: _EncounterDb());
      expect(find.byKey(const Key('quick-order-split-button')), findsOneWidget);
      expect(
        tester.getTopLeft(find.byKey(const Key('quick-order-split-button'))).dx,
        lessThan(tester.getTopLeft(find.byKey(const Key('new-plan-button'))).dx),
        reason: 'Order comes first; a plan is for a round\'s worth',
      );

      await tester.tap(find.byKey(const Key('quick-order-main-button')));
      await tester.pumpAndSettle();
      expect(find.text('order form laboratory'), findsOneWidget);
    });

    testWidgets('its menu opens the order form on another section', (tester) async {
      await pumpCentre(tester, role: 'doctor', db: _EncounterDb());
      await tester.tap(find.byKey(const Key('quick-order-menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('quick-order-radiology')));
      await tester.pumpAndSettle();
      expect(find.text('order form radiology'), findsOneWidget);
    });

    testWidgets('By plan names the list, which is never completed or cancelled',
        (tester) async {
      final list = ClinicalPlan(
        id: 'list1',
        patientId: 'p1',
        encounterId: 'e1',
        title: ClinicalPlan.orderListTitle,
        planType: PlanType.custom,
        createdAt: DateTime(2026, 9, 29, 8),
        updatedAt: DateTime(2026, 9, 29, 8),
        isOrderList: true,
      );
      await pumpCentre(
        tester,
        role: 'doctor',
        db: _EncounterDb(plans: [list], orders: [procedure('proc1', 'list1', 'Chest drain')]),
      );
      await chooseView(tester, 'By plan');
      expect(find.text(ClinicalPlan.orderListTitle), findsOneWidget);
      expect(find.text(PlanType.custom.displayName), findsNothing, reason: 'it is no plan type');

      await tester.tap(find.byKey(const Key('plan-menu-list1')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('plan-add-orders-list1')), findsOneWidget);
      expect(find.text('Mark plan complete'), findsNothing);
      expect(find.text('Cancel plan'), findsNothing);
      await tester.tap(find.byKey(const Key('plan-add-orders-list1')));
      await tester.pumpAndSettle();
      expect(find.text('order form laboratory'), findsOneWidget);
    });

    testWidgets('with no plan open, Repeat places the order outside a plan', (tester) async {
      final db = _EncounterDb(
        plans: [plan('plan1', 'Ward round', status: PlanStatus.completed)],
        orders: [resultedLab('lab1', review: signedOffBy('Dr. Haddad', const Duration(hours: 1)))],
      );
      await pumpCentre(tester, role: 'doctor', db: db);
      await chooseFilter(tester, 'Completed');
      await openHistory(tester, 'lab1');
      await tester.tap(find.byKey(const Key('order-repeat')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('confirm-repeat')));
      await tester.pumpAndSettle();

      expect(db.added, isEmpty);
      expect(db.placed.single.title, 'FBC');
    });

    testWidgets('with plans open, Repeat offers outside a plan beside them', (tester) async {
      final db = _EncounterDb(
        plans: [plan('plan1', 'Ward round')],
        orders: [resultedLab('lab1', review: signedOffBy('Dr. Haddad', const Duration(hours: 1)))],
      );
      await pumpCentre(tester, role: 'doctor', db: db);
      await chooseFilter(tester, 'Completed');
      await openHistory(tester, 'lab1');
      await tester.tap(find.byKey(const Key('order-repeat')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('repeat-into-outside')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('confirm-repeat')));
      await tester.pumpAndSettle();

      expect(db.added, isEmpty);
      expect(db.placed, hasLength(1));
    });
  });

  testWidgets('Order, New plan and Verbal order stand level, as one row of buttons', (tester) async {
    // An administrator may place orders and enter verbal ones: all three show.
    await pumpCentre(tester, role: 'admin', db: _EncounterDb());
    final heights = [
      for (final key in ['quick-order-split-button', 'new-plan-button', 'verbal-order-button'])
        tester.getSize(find.byKey(Key(key))).height,
    ];
    expect(heights.toSet(), hasLength(1), reason: 'heights were $heights');
  });

  testWidgets('searching orders filters the worklist in real-time', (tester) async {
    await pumpCentre(
      tester,
      role: 'doctor',
      db: _EncounterDb(
        plans: [plan('plan1', 'Admission plan')],
        orders: [
          procedure('proc1', 'plan1', 'Chest drain insertion'),
          procedure('proc2', 'plan1', 'Wound dressing change'),
          lab('lab1', 'plan1', 'Serum Potassium'),
        ],
      ),
    );
    await chooseFilter(tester, 'All');

    expect(find.text('Chest drain insertion'), findsOneWidget);
    expect(find.text('Wound dressing change'), findsOneWidget);
    expect(find.text('Serum Potassium'), findsOneWidget);

    // Search for 'chest'
    await tester.enterText(find.byKey(const Key('orders-search-field')), 'chest');
    await tester.pumpAndSettle();

    expect(find.text('Chest drain insertion'), findsOneWidget);
    expect(find.text('Wound dressing change'), findsNothing);
    expect(find.text('Serum Potassium'), findsNothing);

    // Search for non-existent text
    await tester.enterText(find.byKey(const Key('orders-search-field')), 'xyznonexistent');
    await tester.pumpAndSettle();

    expect(find.text('No orders matching "xyznonexistent"'), findsOneWidget);
    expect(find.text('Clear search'), findsOneWidget);

    // Clear search
    await tester.tap(find.text('Clear search'));
    await tester.pumpAndSettle();

    expect(find.text('Chest drain insertion'), findsOneWidget);
    expect(find.text('Wound dressing change'), findsOneWidget);
  });

  testWidgets('batch mode allows selecting and advancing multiple orders at once', (tester) async {
    final db = _EncounterDb(
      plans: [plan('plan1', 'Ward round')],
      orders: [
        procedure('proc1', 'plan1', 'Chest drain dressing', status: 'requested'),
        order('bed1', 'plan1', ActionCategory.bedsideIntervention,
            status: 'requested', fields: {'title': 'Catheter care'}),
      ],
    );
    await pumpCentre(tester, role: 'doctor', db: db);

    // Toggle batch mode
    await tester.tap(find.byKey(const Key('batch-mode-toggle')));
    await tester.pumpAndSettle();

    // Checkboxes appear for orders
    expect(find.byKey(const Key('order-select-proc1')), findsOneWidget);
    expect(find.byKey(const Key('order-select-bed1')), findsOneWidget);

    // Select all via batch bar
    await tester.tap(find.byKey(const Key('batch-select-all-button')));
    await tester.pumpAndSettle();

    expect(find.text('2 of 2 selected'), findsOneWidget);
    expect(find.byKey(const Key('batch-advance-button')), findsOneWidget);

    // Tap advance: it asks first, naming each order and its step.
    await tester.tap(find.byKey(const Key('batch-advance-button')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('batch-confirm-item-proc1')), findsOneWidget);
    expect(find.byKey(const Key('batch-confirm-item-bed1')), findsOneWidget);
    await tester.tap(find.byKey(const Key('batch-confirm')));
    await tester.pumpAndSettle();

    // Both orders advance to their next status
    expect(
      db.statusUpdates,
      containsAll([
        ('proc1', 'performed'),
        ('bed1', 'completed'),
      ]),
    );
  });

  group('a standing order stays in view until the doctor stops it', () {
    // "Mark done" put "Keep nil by mouth" among the completed orders, where
    // the next nurse did not look.
    ClinicalAction instruction(String id, {String status = 'ordered'}) => order(
          id,
          'plan1',
          ActionCategory.nursingInstruction,
          status: status,
          fields: {'instruction': 'Keep nil by mouth'},
        );

    Finder stepText(String id, String label) =>
        find.descendant(of: find.byKey(Key('action-step-$id')), matching: find.text(label));

    testWidgets('a nurse acknowledges it', (tester) async {
      final db = _EncounterDb(orders: [instruction('ni1')]);
      await pumpCentre(tester, role: 'nurse', db: db);

      expect(stepText('ni1', 'Acknowledge'), findsOneWidget);
      await tester.tap(find.byKey(const Key('action-step-ni1')));
      await tester.pumpAndSettle();
      // Through acknowledge_orders, which puts it in force.
      expect(db.acknowledged, [
        ['ni1'],
      ]);
      expect(db.statusUpdates, isEmpty);
    });

    testWidgets('and the next nurse finds it In progress, under Ongoing', (tester) async {
      await pumpCentre(
        tester,
        role: 'nurse',
        db: _EncounterDb(orders: [instruction('ni1', status: 'acknowledged')]),
      );
      await chooseFilter(tester, 'Completed');
      expect(row('ni1'), findsNothing);

      await chooseFilter(tester, 'Ongoing');
      expect(row('ni1'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const Key('status-badge-ni1')),
          matching: find.text('In progress'),
        ),
        findsOneWidget,
      );
      expect(find.byKey(const Key('action-step-ni1')), findsNothing,
          reason: 'there is no Mark done');
    });

    testWidgets('the doctor discontinues it, once they confirm', (tester) async {
      final db = _EncounterDb(orders: [instruction('ni1', status: 'acknowledged')]);
      await pumpCentre(tester, role: 'doctor', db: db);
      await chooseFilter(tester, 'Ongoing');
      expect(stepText('ni1', 'Discontinue'), findsOneWidget);

      await tester.tap(find.byKey(const Key('action-step-ni1')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Keep'));
      await tester.pumpAndSettle();
      expect(db.statusUpdates, isEmpty);

      await tester.tap(find.byKey(const Key('action-step-ni1')));
      await tester.pumpAndSettle();
      bool canConfirm() => tester
          .widget<FilledButton>(find.byKey(const Key('confirm-discontinue')))
          .onPressed != null;
      expect(canConfirm(), isFalse, reason: 'not without a reason');
      await tester.enterText(find.byKey(const Key('discontinue-reason-field')), '  Mobilising  ');
      await tester.pump();
      expect(canConfirm(), isTrue);
      await tester.tap(find.byKey(const Key('confirm-discontinue')));
      await tester.pumpAndSettle();
      expect(db.discontinued, [('ni1', 'Mobilising')]);
      expect(db.statusUpdates, isEmpty, reason: 'through discontinue_order');
    });

    testWidgets('a batch never discontinues one', (tester) async {
      final db = _EncounterDb(orders: [
        instruction('ni1'),
        procedure('proc1', 'plan1', 'Chest drain dressing', status: 'requested'),
      ]);
      await pumpCentre(tester, role: 'doctor', db: db);

      await tester.tap(find.byKey(const Key('batch-mode-toggle')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('batch-select-all-button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('batch-advance-button')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('batch-confirm-item-ni1')), findsNothing);
      await tester.tap(find.byKey(const Key('batch-confirm')));
      await tester.pumpAndSettle();

      expect(db.statusUpdates, [('proc1', 'performed')]);
    });
  });

  group('batch actions', () {
    LabResult potassium(String actionId, String text, LabResultFlag flag) => LabResult(
          id: 'k-$actionId',
          actionId: actionId,
          patientId: 'p1',
          encounterId: 'e1',
          componentCode: 'k',
          componentName: 'Potassium',
          unit: 'mmol/L',
          textValue: text,
          flag: flag,
          reportedAt: DateTime.utc(2026, 9, 29, 10),
          createdAt: DateTime.utc(2026, 9, 29, 10),
        );

    Future<void> selectAll(WidgetTester tester) async {
      await tester.tap(find.byKey(const Key('batch-mode-toggle')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('batch-select-all-button')));
      await tester.pumpAndSettle();
    }

    /// Advance, and say yes when the batch asks.
    Future<void> advance(WidgetTester tester) async {
      await tester.tap(find.byKey(const Key('batch-advance-button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('batch-confirm')));
      await tester.pumpAndSettle();
    }

    testWidgets('ask first, naming each order and the step it takes', (tester) async {
      final db = _EncounterDb(orders: [
        procedure('proc1', 'plan1', 'Chest drain dressing', status: 'requested'),
      ]);
      await pumpCentre(tester, role: 'doctor', db: db);
      await selectAll(tester);
      await tester.tap(find.byKey(const Key('batch-advance-button')));
      await tester.pumpAndSettle();

      final item = find.byKey(const Key('batch-confirm-item-proc1'));
      expect(find.descendant(of: item, matching: find.text('Chest drain dressing')), findsOneWidget);
      expect(find.descendant(of: item, matching: find.text('Perform')), findsOneWidget);
      await tester.tap(find.text('Go back'));
      await tester.pumpAndSettle();
      expect(db.statusUpdates, isEmpty, reason: 'nothing runs until it is confirmed');

      await advance(tester);
      expect(db.statusUpdates, [('proc1', 'performed')]);
    });

    testWidgets('never release a held order or cosign a verbal one', (tester) async {
      final db = _EncounterDb(orders: [
        order('held1', 'plan1', ActionCategory.procedure, status: 'held', fields: {
          'procedureName': 'Wound check',
          'releaseStatus': 'requested',
          'holdUntil': 'On arrival from theatre',
        }),
        lab('verbal1', 'plan1', 'FBC', extra: {
          'orderMode': 'verbal',
          'readBack': true,
          'enteredBy': 'Nurse Amal',
          'enteredById': 'n1',
          ...seenByNursing,
        }),
        procedure('proc1', 'plan1', 'Chest drain dressing', status: 'requested'),
      ]);
      await pumpCentre(tester, role: 'doctor', db: db);
      await chooseFilter(tester, 'All');
      await selectAll(tester);
      expect(find.text('3 of 3 selected'), findsOneWidget);
      expect(find.text('Perform (1)'), findsOneWidget);

      await tester.tap(find.byKey(const Key('batch-advance-button')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('batch-confirm-item-held1')), findsNothing);
      expect(find.byKey(const Key('batch-confirm-item-verbal1')), findsNothing);
      await tester.tap(find.byKey(const Key('batch-confirm')));
      await tester.pumpAndSettle();
      expect(db.statusUpdates, [('proc1', 'performed')]);
      expect(db.released, isEmpty);
      expect(db.cosigned, isEmpty);
    });

    testWidgets('never mark a timed draw drawn before it is due', (tester) async {
      final db = _EncounterDb(orders: [
        lab('later', 'plan1', 'FBC', extra: {
          'drawAt': DateTime.now().add(const Duration(hours: 8)).toUtc().toIso8601String(),
          ...seenByNursing,
        }),
        lab('now', 'plan1', 'U&E', extra: seenByNursing),
      ]);
      await pumpCentre(tester, role: 'nurse', db: db);
      await chooseFilter(tester, 'All');
      await selectAll(tester);
      expect(find.text('Mark drawn (1)'), findsOneWidget);
      await tester.tap(find.byKey(const Key('batch-advance-button')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('batch-confirm-item-later')), findsNothing);
      expect(find.byKey(const Key('batch-confirm-item-now')), findsOneWidget);
    });

    testWidgets('never sign off a critical result unseen', (tester) async {
      final db = _EncounterDb(
        orders: [resultedLab('crit'), resultedLab('norm')],
        labResults: [
          potassium('crit', '6.8', LabResultFlag.criticalHigh),
          potassium('norm', '4.1', LabResultFlag.normal),
        ],
      );
      await pumpCentre(tester, role: 'doctor', db: db);
      await selectAll(tester);

      expect(find.text('1 critical result is reviewed on its own'), findsOneWidget);
      expect(find.text('Mark reviewed (1)'), findsOneWidget);
      await advance(tester);
      expect(db.signedOff, ['norm']);
    });

    testWidgets('start the selection afresh when the filter changes', (tester) async {
      await pumpCentre(
        tester,
        role: 'doctor',
        db: _EncounterDb(orders: [
          procedure('proc1', 'plan1', 'Chest drain dressing', status: 'requested'),
          procedure('proc2', 'plan1', 'Suture removal', status: 'performed'),
        ]),
      );
      await selectAll(tester);
      expect(find.text('1 of 1 selected'), findsOneWidget);

      await chooseFilter(tester, 'All');
      expect(find.text('0 of 2 selected'), findsOneWidget);
      expect(find.text('Select all'), findsOneWidget);
    });

    testWidgets('count only the ticked orders still in the list', (tester) async {
      final db = _EncounterDb(orders: [
        procedure('proc1', 'plan1', 'Chest drain dressing', status: 'requested'),
        procedure('proc2', 'plan1', 'Suture removal', status: 'requested'),
      ]);
      await pumpCentre(tester, role: 'doctor', db: db);
      await selectAll(tester);
      expect(find.text('2 of 2 selected'), findsOneWidget);

      // Someone else performs one: it leaves the Pending list.
      db.chart.value = (
        db.chart.value.$1,
        [
          procedure('proc1', 'plan1', 'Chest drain dressing', status: 'performed'),
          procedure('proc2', 'plan1', 'Suture removal', status: 'requested'),
        ],
      );
      await tester.pumpAndSettle();
      expect(find.text('1 of 1 selected'), findsOneWidget);
      expect(find.text('Deselect all'), findsOneWidget);
    });

    testWidgets('say which orders were not updated, and why', (tester) async {
      final db = _EncounterDb(orders: [
        procedure('proc1', 'plan1', 'Chest drain dressing', status: 'requested'),
        procedure('proc2', 'plan1', 'Suture removal', status: 'requested'),
      ])..refused['proc2'] = 'Only the orderer may do this';
      await pumpCentre(tester, role: 'doctor', db: db);
      await selectAll(tester);
      await advance(tester);

      expect(db.statusUpdates, [('proc1', 'performed')]);
      final toast = AppToast.toasts.last;
      expect(toast.type, ToastType.warning);
      expect(toast.title, 'Advanced 1 of 2 orders');
      expect(toast.message, contains('Suture removal: Only the orderer may do this'));
      // The one left undone stays ticked, to try again.
      expect(find.text('1 of 2 selected'), findsOneWidget);
    });

    testWidgets('and an error when none was', (tester) async {
      final db = _EncounterDb(orders: [
        procedure('proc1', 'plan1', 'Chest drain dressing', status: 'requested'),
      ])..refused['proc1'] = 'Offline';
      await pumpCentre(tester, role: 'doctor', db: db);
      await selectAll(tester);
      await advance(tester);

      expect(AppToast.toasts.last.type, ToastType.error);
      expect(AppToast.toasts.last.title, 'No orders updated');
    });
  });

  testWidgets('the section above the rest has one name and says what is in it', (tester) async {
    await pumpCentre(
      tester,
      role: 'doctor',
      db: _EncounterDb(orders: [
        procedure('stat', 'plan1', 'Chest drain', priority: ActionPriority.emergency),
        procedure('routine', 'plan1', 'Suture removal'),
      ]),
    );
    const subtitle =
        'Emergency, STAT or urgent orders, overdue standing orders, and critical results not yet reviewed';
    expect(find.text('Needs Attention'), findsOneWidget);
    expect(find.text(subtitle), findsOneWidget);
    expect(find.text('Immediate Attention'), findsNothing);

    await chooseFilter(tester, 'All');
    expect(find.text('Needs Attention'), findsOneWidget);
    expect(find.text(subtitle), findsOneWidget);
  });

  group('a standing order on a schedule says when it is due', () {
    ClinicalAction neuroObs({Duration ago = const Duration(hours: 3)}) => order(
          'mon1',
          'plan1',
          ActionCategory.monitoring,
          ago: ago,
          fields: {
            'parameter': 'Neuro obs',
            'frequency': 'q1h',
            ...seenByNursing,
          },
        );
    StandingOrderCheck done(Duration ago, {String by = 'Nurse Amal'}) => StandingOrderCheck(
          id: 'c-${ago.inMinutes}',
          actionId: 'mon1',
          encounterId: 'e1',
          doneAt: DateTime.now().subtract(ago),
          doneByName: by,
        );
    Finder dueLine() => find.byKey(const Key('order-due-mon1'));
    String dueText(WidgetTester tester) => tester.widget<Text>(dueLine()).data!;

    testWidgets('never done and three hours old, it is overdue - pending, and needs attention',
        (tester) async {
      final db = _EncounterDb(orders: [neuroObs()]);
      await pumpCentre(tester, role: 'nurse', db: db);

      // The tab opens on Pending: it is there, though it is in force.
      expect(row('mon1'), findsOneWidget);
      expect(find.text('Needs Attention'), findsOneWidget);
      expect(find.text('Overdue'), findsOneWidget);
      expect(dueText(tester), startsWith('Overdue by 3h'));
      expect(dueText(tester), endsWith('every hour · not yet recorded'));

      final step = find.byKey(const Key('action-step-mon1'));
      expect(find.descendant(of: step, matching: find.text('Record done')), findsOneWidget);
      await tester.tap(step);
      await tester.pumpAndSettle();
      expect(db.recordedChecks, ['mon1']);
    });

    testWidgets('done twenty minutes ago, it is under way until next due', (tester) async {
      final db = _EncounterDb(
        orders: [neuroObs()],
        standingChecks: [done(const Duration(hours: 2)), done(const Duration(minutes: 20))],
      );
      await pumpCentre(tester, role: 'nurse', db: db);
      expect(row('mon1'), findsNothing, reason: 'not due: not pending');

      await chooseFilter(tester, 'Ongoing');
      expect(row('mon1'), findsOneWidget);
      expect(find.text('Overdue'), findsNothing);
      expect(dueText(tester), startsWith('Next due '));
      expect(dueText(tester), contains('last done'));
      expect(dueText(tester), endsWith('by Nurse Amal'), reason: 'the latest of the two');
    });

    testWidgets('a vital-signs order is done when the vitals are taken', (tester) async {
      await pumpCentre(
        tester,
        role: 'nurse',
        db: _EncounterDb(
          orders: [
            order('mon1', 'plan1', ActionCategory.monitoring,
                ago: const Duration(hours: 6),
                fields: {'parameter': 'Vital signs (HR, BP, RR, SpO2)', 'frequency': 'q4h'}),
          ],
          lastVitalsAt: DateTime.now().subtract(const Duration(hours: 1)),
        ),
      );
      expect(row('mon1'), findsNothing);
      await chooseFilter(tester, 'Ongoing');
      expect(dueText(tester), contains('last vitals'));
    });

    testWidgets('the doctor is offered Discontinue, not Record done', (tester) async {
      await pumpCentre(tester, role: 'doctor', db: _EncounterDb(orders: [neuroObs()]));
      final step = find.byKey(const Key('action-step-mon1'));
      expect(find.descendant(of: step, matching: find.text('Discontinue')), findsOneWidget);
    });

    testWidgets('an instruction kept to, not repeated, is never due', (tester) async {
      await pumpCentre(
        tester,
        role: 'nurse',
        db: _EncounterDb(orders: [
          order('ni1', 'plan1', ActionCategory.nursingInstruction,
              status: 'acknowledged', ago: const Duration(hours: 8),
              fields: {'instruction': 'Keep nil by mouth'}),
        ]),
      );
      expect(row('ni1'), findsNothing);
      await chooseFilter(tester, 'Ongoing');
      expect(find.byKey(const Key('order-due-ni1')), findsNothing);
      expect(find.byKey(const Key('action-step-ni1')), findsNothing);
    });
  });

  group('nursing acknowledges every new order', () {
    _EncounterDb ward() => _EncounterDb(orders: [
          procedure('drain', 'plan1', 'Chest drain',
              priority: ActionPriority.emergency, ago: const Duration(minutes: 5)),
          lab('fbc', 'plan1', 'FBC'),
          order('seen', 'plan1', ActionCategory.bedsideIntervention,
              status: 'requested',
              fields: {'interventionName': 'Catheter care', ...seenByNursing}),
          procedure('old', 'plan1', 'Wound wash', status: 'performed'),
        ]);
    Finder newPill(String id) => find.byKey(Key('new-order-$id'));

    testWidgets('the nurse sees them named, most pressing first, and acknowledges them all',
        (tester) async {
      final db = ward();
      await pumpCentre(tester, role: 'nurse', db: db);

      expect(find.byKey(const Key('new-orders-banner')), findsOneWidget);
      expect(find.text('2 new orders to acknowledge'), findsOneWidget);
      expect(find.text('Chest drain · FBC'), findsOneWidget);
      expect(newPill('drain'), findsOneWidget);
      expect(newPill('fbc'), findsOneWidget);
      expect(newPill('seen'), findsNothing, reason: 'nursing has seen it');

      await tester.tap(find.byKey(const Key('acknowledge-all-button')));
      await tester.pumpAndSettle();
      expect(db.acknowledged, [
        ['drain', 'fbc'],
      ]);
      expect(AppToast.toasts.last.message, '2 new orders acknowledged.');
    });

    testWidgets('the doctor sees which are new, but has nothing to acknowledge', (tester) async {
      await pumpCentre(tester, role: 'doctor', db: ward());
      expect(newPill('drain'), findsOneWidget);
      expect(find.byKey(const Key('new-orders-banner')), findsNothing);
    });

    testWidgets('a finished order is never new', (tester) async {
      await pumpCentre(tester, role: 'nurse', db: ward());
      await chooseFilter(tester, 'Completed');
      expect(row('old'), findsOneWidget);
      expect(newPill('old'), findsNothing);
    });

    testWidgets('nothing new, no banner', (tester) async {
      await pumpCentre(
        tester,
        role: 'nurse',
        db: _EncounterDb(orders: [
          order('seen', 'plan1', ActionCategory.bedsideIntervention,
              status: 'requested',
              fields: {'interventionName': 'Catheter care', ...seenByNursing}),
        ]),
      );
      expect(find.byKey(const Key('new-orders-banner')), findsNothing);
    });
  });

  group('tapping an order with no screen of its own shows its history', () {
    testWidgets('who did what, and why it was stopped', (tester) async {
      final ordered = DateTime.now().subtract(const Duration(hours: 5));
      final db = _EncounterDb(orders: [
        order('ni1', 'plan1', ActionCategory.nursingInstruction,
            status: 'discontinued',
            ago: const Duration(hours: 5),
            fields: {'instruction': 'Keep nil by mouth'}),
      ])
        ..events.addAll([
          ActionEvent(id: '1', actionId: 'ni1', at: ordered, kind: 'ordered', byName: 'Dr Haddad'),
          ActionEvent(
              id: '2',
              actionId: 'ni1',
              at: ordered.add(const Duration(minutes: 10)),
              kind: 'acknowledged',
              byName: 'Nurse Amal'),
          ActionEvent(
              id: '3',
              actionId: 'ni1',
              at: ordered.add(const Duration(hours: 4)),
              kind: 'status',
              fromStatus: 'acknowledged',
              toStatus: 'discontinued',
              byName: 'Dr Haddad',
              note: 'Tolerating fluids'),
        ]);
      await pumpCentre(tester, role: 'doctor', db: db);
      await chooseFilter(tester, 'Completed');
      await tester.tap(row('ni1'));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('order-history-ni1')), findsOneWidget);
      expect(find.text('Ordered'), findsOneWidget);
      expect(find.text('Acknowledged by nursing'), findsOneWidget);
      expect(find.text('Discontinued'), findsWidgets);
      expect(find.text('Reason: Tolerating fluids'), findsOneWidget);
      expect(find.textContaining('Nurse Amal'), findsOneWidget);
    });

    testWidgets('an order from before events were kept is rebuilt from its own times',
        (tester) async {
      final db = _EncounterDb(orders: [
        lab('lab1', 'plan1', 'FBC', status: 'collected', extra: {
          'collectedAt': DateTime.now().subtract(const Duration(minutes: 30)).toUtc().toIso8601String(),
        }),
      ]);
      await pumpCentre(tester, role: 'doctor', db: db);
      await openHistory(tester, 'lab1');
      expect(find.text('Ordered'), findsOneWidget);
      expect(find.text('Specimen drawn'), findsOneWidget);
    });
  });

  group('an order is repeated, or a standing order modified, from its history', () {
    testWidgets('Repeat orders it again into its plan, with nothing of the first result',
        (tester) async {
      final db = _EncounterDb(
        plans: [plan('plan1', 'Ward round')],
        orders: [resultedLab('lab1', review: signedOffBy('Dr. Haddad', const Duration(hours: 1)))],
      );
      await pumpCentre(tester, role: 'doctor', db: db);
      await chooseFilter(tester, 'Completed');
      await openHistory(tester, 'lab1');
      await tester.tap(find.byKey(const Key('order-repeat')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('confirm-repeat')));
      await tester.pumpAndSettle();

      expect(db.added, hasLength(1));
      final (planId, copy) = db.added.single;
      expect(planId, 'plan1');
      expect(copy.title, 'FBC');
      expect(copy.status, 'requested');
      expect((copy as LabActionOrder).testResults, isEmpty);
      expect(copy.resultReview, isNull);
      expect(find.byKey(const Key('order-history-lab1')), findsNothing, reason: 'the sheet closes');
    });

    testWidgets('Modify stops a standing order with a reason and writes the change',
        (tester) async {
      final db = _EncounterDb(
        plans: [plan('plan1', 'Ward round')],
        orders: [
          order('mon1', 'plan1', ActionCategory.monitoring,
              fields: {'parameter': 'Neuro obs', 'frequency': 'q1h', ...seenByNursing}),
        ],
      );
      await pumpCentre(tester, role: 'doctor', db: db);
      await chooseFilter(tester, 'All');
      await tester.tap(row('mon1'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('order-modify')));
      await tester.pumpAndSettle();

      bool canConfirm() =>
          tester.widget<FilledButton>(find.byKey(const Key('confirm-modify'))).onPressed != null;
      await tester.enterText(find.byKey(const Key('modify-frequency-field')), 'q4h');
      await tester.pump();
      expect(find.text('Due every 4 h'), findsOneWidget);
      expect(canConfirm(), isFalse, reason: 'not without a reason');
      await tester.enterText(find.byKey(const Key('modify-reason-field')), 'GCS 15, stable');
      await tester.pump();
      await tester.tap(find.byKey(const Key('confirm-modify')));
      await tester.pumpAndSettle();

      final (id, reason, replacement) = db.replaced.single;
      expect(id, 'mon1');
      expect(reason, 'GCS 15, stable');
      expect(replacement.title, 'Neuro obs (q4h)');
    });

    testWidgets('the ward sees the history, but neither Repeat nor Modify', (tester) async {
      await pumpCentre(
        tester,
        role: 'nurse',
        db: _EncounterDb(orders: [
          order('mon1', 'plan1', ActionCategory.monitoring,
              fields: {'parameter': 'Neuro obs', 'frequency': 'q1h', ...seenByNursing}),
        ]),
      );
      await chooseFilter(tester, 'All');
      await tester.tap(row('mon1'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('order-history-mon1')), findsOneWidget);
      expect(find.byKey(const Key('order-repeat')), findsNothing);
      expect(find.byKey(const Key('order-modify')), findsNothing);
    });
  });

  group('a compact list', () {
    LabResult potassium() => LabResult(
          id: 'k1',
          actionId: 'lab1',
          patientId: 'p1',
          encounterId: 'e1',
          componentCode: 'k',
          componentName: 'Potassium',
          unit: 'mmol/L',
          textValue: '6.8',
          flag: LabResultFlag.criticalHigh,
          reportedAt: DateTime.utc(2026, 9, 29, 10),
          createdAt: DateTime.utc(2026, 9, 29, 10),
        );

    _EncounterDb chart() => _EncounterDb(
          plans: [plan('plan1', 'Admission plan')],
          orders: [
            resultedLab('lab1'),
            procedure('proc1', 'plan1', 'Chest drain', priority: ActionPriority.stat),
          ],
          labResults: [potassium()],
        );

    Future<DeviceSettings> device(Map<String, Object> saved) async {
      SharedPreferences.setMockInitialValues(saved);
      return Get.put(DeviceSettings()).load();
    }

    String meta(WidgetTester tester, String id) => tester
        .widget<Text>(find.byKey(Key('order-compact-meta-$id')))
        .textSpan!
        .toPlainText();

    testWidgets('keeps every flag and the result, on a shorter row', (tester) async {
      await device({});
      await pumpCentre(tester, role: 'doctor', db: chart());
      await chooseFilter(tester, 'All');
      final fullHeight = tester.getSize(row('proc1')).height;
      expect(find.byKey(const Key('order-compact-meta-proc1')), findsNothing);

      // Icons only: the words are the tooltips'.
      expect(find.text('Compact'), findsNothing);
      expect(find.byKey(const Key('order-density-full')), findsOneWidget);
      await chooseDensity(tester, 'Compact list');

      expect(tester.getSize(row('proc1')).height, lessThan(fullHeight));
      // What it is, how urgent, where it stands - as the full row has them.
      expect(find.byKey(const Key('order-compact-title-proc1')), findsOneWidget);
      expect(find.descendant(of: row('proc1'), matching: find.text('STAT')), findsOneWidget);
      expect(find.byKey(const Key('status-badge-proc1')), findsOneWidget);
      expect(meta(tester, 'proc1'), startsWith('Procedure · 1h ago by '));
      // The result, flagged in words, and still opening its trend.
      expect(find.text('Critical result'), findsOneWidget);
      expect(find.byKey(const Key('lab-value-lab1-k')), findsOneWidget);
      expect(find.byKey(const Key('lab-trend-open-lab1-k')), findsOneWidget);
      // And the step on it.
      expect(find.byKey(const Key('action-step-lab1')), findsOneWidget);

      await chooseDensity(tester, 'Full list');
      expect(find.byKey(const Key('order-compact-meta-proc1')), findsNothing);
      expect(tester.getSize(row('proc1')).height, fullHeight);
    });

    testWidgets('is remembered on this device', (tester) async {
      final settings = await device({});
      await pumpCentre(tester, role: 'doctor', db: chart());
      await chooseDensity(tester, 'Compact list');
      expect(settings.ordersCompact.value, isTrue);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool('orders_tab.compact_list'), isTrue);
    });

    testWidgets('opens compact when this device last had it so, in the plans too',
        (tester) async {
      await device({'orders_tab.compact_list': true});
      await pumpCentre(tester, role: 'doctor', db: chart());
      await chooseFilter(tester, 'All');
      expect(find.byKey(const Key('order-compact-meta-proc1')), findsOneWidget);

      await chooseView(tester, 'By plan');
      expect(find.byKey(const Key('order-compact-meta-proc1')), findsOneWidget);
    });

    testWidgets('fits a small tablet at twice the text size, its step under it',
        (tester) async {
      await device({'orders_tab.compact_list': true});
      await pumpCentre(
        tester,
        role: 'doctor',
        db: chart(),
        width: 600,
        height: 6000,
        textScale: 2,
      );
      await chooseFilter(tester, 'All');
      // An overflow fails the test of itself.
      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('order-compact-meta-lab1')), findsOneWidget);
      // Too narrow for the step beside the text at this size: it goes under.
      expect(
        tester.getTopLeft(find.byKey(const Key('action-step-lab1'))).dy,
        greaterThan(tester.getBottomLeft(find.byKey(const Key('order-compact-meta-lab1'))).dy),
      );
      await chooseView(tester, 'By plan');
      expect(tester.takeException(), isNull);
    });
  });

  group('post-op orders held until the patient arrives', () {
    _EncounterDb theatre() => _EncounterDb(orders: [
          order('mon1', 'plan1', ActionCategory.monitoring, status: 'held', fields: {
            'parameter': 'Neuro obs',
            'frequency': 'q1h',
            'releaseStatus': 'active',
            'holdUntil': 'On arrival from theatre',
          }),
          order('proc1', 'plan1', ActionCategory.procedure, status: 'held', fields: {
            'procedureName': 'Wound check',
            'releaseStatus': 'requested',
            'holdUntil': 'On arrival from theatre',
          }),
        ]);

    testWidgets('wait in no status list, named in a banner, and are released together',
        (tester) async {
      final db = theatre();
      await pumpCentre(tester, role: 'nurse', db: db);
      expect(row('mon1'), findsNothing, reason: 'not pending while held');
      expect(find.byKey(const Key('new-orders-banner')), findsNothing,
          reason: 'nothing to acknowledge before it is released');
      expect(find.text('2 orders held until released · On arrival from theatre'), findsOneWidget);

      await tester.tap(find.byKey(const Key('release-all-button')));
      await tester.pumpAndSettle();
      expect(db.released.single.toSet(), {'mon1', 'proc1'});
    });

    testWidgets('under All, in a section of their own, each with Release', (tester) async {
      final db = theatre();
      await pumpCentre(tester, role: 'nurse', db: db);
      await chooseFilter(tester, 'All');
      expect(find.text('Held Until Released'), findsOneWidget);
      expect(find.text('Held until released: On arrival from theatre'), findsNWidgets(2));
      expect(find.text('Needs Attention'), findsNothing);
      await tester.tap(find.byKey(const Key('action-step-proc1')));
      await tester.pumpAndSettle();
      expect(db.released, [
        ['proc1'],
      ]);
    });
  });

  group('a verbal or telephone order', () {
    Map<String, dynamic> givenBy(String doctor, {bool cosigned = false}) => {
          'orderMode': 'verbal',
          'readBack': true,
          'enteredBy': 'Nurse Amal',
          'enteredById': 'n1',
          if (cosigned) 'cosignedAt': DateTime.now().toUtc().toIso8601String(),
          if (cosigned) 'cosignedBy': doctor,
        };

    testWidgets('is offered by its own permission, not by care plans', (tester) async {
      await pumpCentre(tester, role: 'nurse', db: _EncounterDb());
      expect(find.byKey(const Key('verbal-order-button')), findsOneWidget);

      // A ward that keeps care plans but does not take telephone orders.
      final auth = Get.find<AuthController>();
      final nurse = auth.rolesMap['nurse']!;
      auth.rolesMap['nurse'] = RoleDefinition(
        id: nurse.id,
        name: nurse.name,
        isSystem: nurse.isSystem,
        permissions: [
          for (final p in nurse.permissions)
            if (p != AppPermissions.enterVerbalOrder) p,
        ],
      );
      await tester.pumpWidget(const SizedBox());
      await pumpCentre(tester, role: 'nurse', db: _EncounterDb());
      expect(auth.can(AppPermissions.nursingCarePlans), isTrue);
      expect(find.byKey(const Key('verbal-order-button')), findsNothing);
    });

    testWidgets('fits a phone at twice the text size', (tester) async {
      Get.put<DatabaseService>(_EncounterDb());
      final auth = Get.put(AuthController(AuthRepository(MockAuthService())));
      auth.user.value = UserProfile(uid: 'n1', name: 'Nurse Amal', email: 'n@x.org', role: 'nurse');
      await tester.pump(const Duration(milliseconds: 500));
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.lightTheme,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(2)),
          child: child!,
        ),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => enterVerbalOrderDialog(context, encounterId: 'e1', patientId: 'p1'),
              child: const Text('open'),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      // An overflow fails the test of itself; the dialog used to be 480 wide.
      expect(find.text('Verbal or telephone order'), findsOneWidget);
      expect(tester.getSize(find.byType(Dialog)).width, lessThanOrEqualTo(360));
      await tester.scrollUntilVisible(find.byKey(const Key('verbal-read-back')), 200,
          scrollable: find.byType(Scrollable).first);
      expect(find.byKey(const Key('confirm-verbal-order')), findsOneWidget);
    });

    testWidgets('is entered by the ward, read back, in the name of the doctor who gave it',
        (tester) async {
      final db = _EncounterDb(orders: const []);
      await pumpCentre(tester, role: 'nurse', db: db);
      Get.find<AuthController>().userCache['d1'] =
          UserProfile(uid: 'd1', name: 'Dr Haddad', email: 'h@x.org', role: 'doctor');
      Get.find<AuthController>().userCache['c1'] =
          UserProfile(uid: 'c1', name: 'Lab Tech', email: 'l@x.org', role: 'labTech');
      Get.find<AuthController>().userCache['a1'] =
          UserProfile(uid: 'a1', name: 'Dr Okafor', email: 'o@x.org', role: 'anesthetist');

      await tester.tap(find.byKey(const Key('verbal-order-button')));
      await tester.pumpAndSettle();
      bool canEnter() =>
          tester.widget<FilledButton>(find.byKey(const Key('confirm-verbal-order'))).onPressed != null;

      await tester.tap(find.byKey(const Key('verbal-doctor')));
      await tester.pumpAndSettle();
      expect(find.text('Lab Tech'), findsNothing, reason: 'only those who may give verbal orders');
      expect(find.text('Dr Okafor'), findsWidgets,
          reason: 'an anaesthetist gives orders from theatre and recovery');
      await tester.tap(find.text('Dr Haddad').last);
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('verbal-what')), 'FBC, U&E');
      await tester.pump();
      expect(canEnter(), isFalse, reason: 'not until it has been read back');
      await tester.tap(find.byKey(const Key('verbal-read-back')));
      await tester.pump();
      expect(canEnter(), isTrue);
      await tester.tap(find.byKey(const Key('confirm-verbal-order')));
      await tester.pumpAndSettle();

      final (order, mode, doctorId) = db.verbalOrders.single;
      expect(mode, 'verbal');
      expect(doctorId, 'd1');
      expect((order as LabActionOrder).tests, ['FBC', 'U&E']);
    });

    testWidgets('the doctor sees Verbal order, not the button', (tester) async {
      await pumpCentre(tester, role: 'doctor', db: _EncounterDb(orders: const []));
      expect(find.byKey(const Key('verbal-order-button')), findsNothing);
    });

    testWidgets('is cosigned by the doctor, while the ward carries on with it', (tester) async {
      // The signed-in doctor (u1) is the one named on it: no reason asked.
      final orders = [
        lab('lab1', 'plan1', 'FBC',
            extra: {...givenBy('Dr Haddad'), 'requestedById': 'u1', ...seenByNursing}),
      ];
      final db = _EncounterDb(orders: orders);
      await pumpCentre(tester, role: 'doctor', db: db);
      expect(find.text('Verbal order, read back · entered by Nurse Amal · awaiting cosign'),
          findsOneWidget);
      final step = find.byKey(const Key('action-step-lab1'));
      expect(find.descendant(of: step, matching: find.text('Cosign')), findsOneWidget);
      await tester.tap(step);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('cosign-reason-field')), findsNothing);
      expect(db.cosigned, ['lab1']);
      expect(db.cosignReasons['lab1'], isNull);

      Get.reset();
      await pumpCentre(tester, role: 'nurse', db: _EncounterDb(orders: orders));
      expect(
        find.descendant(of: find.byKey(const Key('action-step-lab1')), matching: find.text('Mark drawn')),
        findsOneWidget,
        reason: 'the ward draws it meanwhile',
      );
    });

    testWidgets('is cosigned by an anaesthetist who gave it, though they write no plans',
        (tester) async {
      final db = _EncounterDb(orders: [
        order('mon1', 'plan1', ActionCategory.monitoring, fields: {
          'parameter': 'Obs',
          'frequency': 'q15m',
          ...givenBy('Dr Okafor'),
          'requestedById': 'u1',
          ...seenByNursing,
        }),
      ]);
      await pumpCentre(tester, role: 'anesthetist', db: db);
      final step = find.byKey(const Key('action-step-mon1'));
      expect(find.descendant(of: step, matching: find.text('Cosign')), findsOneWidget);
      await tester.tap(step);
      await tester.pumpAndSettle();
      expect(db.cosigned, ['mon1']);
    });

    testWidgets('cosigned by another doctor, it is cosigned only with a reason', (tester) async {
      final db = _EncounterDb(orders: [
        lab('lab1', 'plan1', 'FBC',
            extra: {...givenBy('Dr Haddad'), 'requestedById': 'd1', ...seenByNursing}),
      ]);
      await pumpCentre(tester, role: 'doctor', db: db);
      await tester.tap(find.byKey(const Key('action-step-lab1')));
      await tester.pumpAndSettle();

      bool canCosign() =>
          tester.widget<FilledButton>(find.byKey(const Key('confirm-cosign'))).onPressed != null;
      expect(find.byType(AppDialog), findsOneWidget);
      expect(canCosign(), isFalse, reason: 'not without a reason');
      await tester.tap(find.text('Back'));
      await tester.pumpAndSettle();
      expect(db.cosigned, isEmpty);

      await tester.tap(find.byKey(const Key('action-step-lab1')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('cosign-reason-field')), ' Dr Haddad off shift ');
      await tester.pump();
      expect(canCosign(), isTrue);
      await tester.tap(find.byKey(const Key('confirm-cosign')));
      await tester.pumpAndSettle();
      expect(db.cosigned, ['lab1']);
      expect(db.cosignReasons['lab1'], 'Dr Haddad off shift');
    });

    testWidgets('once cosigned, it says so, and asks nothing more', (tester) async {
      await pumpCentre(
        tester,
        role: 'doctor',
        db: _EncounterDb(orders: [
          procedure('proc1', 'plan1', 'Wound wash', status: 'performed')
        ].map((a) => parseClinicalActionFromMap({
              ...a.toMap(),
              ...givenBy('Dr Haddad', cosigned: true),
            })).toList()),
      );
      await chooseFilter(tester, 'Completed');
      expect(find.text('Verbal order, read back · entered by Nurse Amal · cosigned by Dr Haddad'),
          findsOneWidget);
      expect(find.byKey(const Key('action-step-proc1')), findsNothing);
    });
  });

  testWidgets('a lab value opens its trend: every result of it, with its flags in words',
      (tester) async {
    // Three draws, each its own order; lab1 is the latest.
    LabResult k(String id, double v, LabResultFlag flag, DateTime at, String actionId) =>
        LabResult(
          id: id,
          actionId: actionId,
          patientId: 'p1',
          encounterId: 'e1',
          componentCode: 'k',
          componentName: 'Potassium',
          unit: 'mmol/L',
          numericValue: v,
          textValue: '$v',
          refRangeLow: 3.5,
          refRangeHigh: 5.1,
          flag: flag,
          reportedAt: at,
          createdAt: at,
        );
    await pumpCentre(
      tester,
      role: 'doctor',
      db: _EncounterDb(orders: [resultedLab('lab1')], labResults: [
        k('k1', 4.2, LabResultFlag.normal, DateTime.utc(2026, 9, 27, 8), 'lab_a'),
        k('k2', 5.6, LabResultFlag.high, DateTime.utc(2026, 9, 28, 8), 'lab_b'),
        // lab1 saved earlier, then corrected: one draw, one point.
        k('k3a', 6.1, LabResultFlag.high, DateTime.utc(2026, 9, 29, 7), 'lab1'),
        k('k3', 6.8, LabResultFlag.criticalHigh, DateTime.utc(2026, 9, 29, 8), 'lab1'),
      ]),
    );
    await tester.tap(find.byKey(const Key('lab-trend-open-lab1-k')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('lab-trend-k')), findsOneWidget);
    expect(find.text('Potassium · mmol/L'), findsOneWidget);
    expect(find.text('3 results'), findsOneWidget);
    expect(find.byKey(const Key('lab-trend-chart')), findsOneWidget);
    expect(find.text('↑ Critical High'), findsOneWidget);
    expect(find.text('↑ High'), findsOneWidget);
    expect(find.text('4.2'), findsOneWidget);
    expect(find.text('6.1'), findsNothing, reason: 'superseded by the correction');
    // The correction is marked, and says what it replaced; the others not.
    expect(find.byKey(const Key('lab-trend-amended-k3')), findsOneWidget);
    expect(find.textContaining('(amended, was 6.1)', findRichText: true), findsOneWidget);
    expect(find.byKey(const Key('lab-trend-amended-k2')), findsNothing);
    expect(find.byKey(const Key('order-history-lab1')), findsNothing,
        reason: 'the value opens its trend, not the order');
  });

  testWidgets('a STAT order needs attention, as urgent and emergency ones do', (tester) async {
    await pumpCentre(
      tester,
      role: 'doctor',
      db: _EncounterDb(orders: [
        procedure('stat', 'plan1', 'Chest drain', priority: ActionPriority.stat),
        procedure('routine', 'plan1', 'Suture removal'),
      ]),
    );
    expect(find.text('Needs Attention'), findsOneWidget);
  });

  testWidgets('a care order another replaced says why it stopped', (tester) async {
    await pumpCentre(
      tester,
      role: 'doctor',
      db: _EncounterDb(orders: [
        order('npo', 'plan1', ActionCategory.nursingInstruction, status: 'discontinued', fields: {
          'instruction': 'Nil by mouth',
          'kind': 'diet',
          'spec': {'choice': 'npo'},
          'careScope': '',
          'discontinueReason': 'Replaced by: Clear fluids',
          ...seenByNursing,
        }),
        order('clear', 'plan1', ActionCategory.nursingInstruction, fields: {
          'instruction': 'Clear fluids',
          'kind': 'diet',
          'spec': {'choice': 'clear'},
          'careScope': '',
          ...seenByNursing,
        }),
      ]),
    );
    await chooseFilter(tester, 'All');
    expect(
      tester.widget<Text>(find.byKey(const Key('order-stopped-npo'))).data,
      'Stopped: Replaced by: Clear fluids',
    );
    expect(find.byKey(const Key('order-stopped-clear')), findsNothing);
  });

  group('a step that closes an order is asked first', () {
    testWidgets('Perform asks, and Go back leaves it as it was', (tester) async {
      final db = _EncounterDb(orders: [
        procedure('proc1', 'plan1', 'Chest drain dressing', status: 'requested'),
      ]);
      await pumpCentre(tester, role: 'doctor', db: db);

      await tester.tap(find.byKey(const Key('action-step-proc1')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('confirm-step-dialog')), findsOneWidget);
      expect(find.text('"Chest drain dressing" will be marked performed. '
          'It is recorded on the order\'s history with your name.'), findsOneWidget);
      await tester.tap(find.text('Go back'));
      await tester.pumpAndSettle();
      expect(db.statusUpdates, isEmpty);

      await tester.tap(find.byKey(const Key('action-step-proc1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('confirm-step')));
      await tester.pumpAndSettle();
      expect(db.statusUpdates, [('proc1', 'performed')]);
    });

    testWidgets('as Mark seen and Mark completed do', (tester) async {
      final db = _EncounterDb(orders: [
        order('cons1', 'plan1', ActionCategory.consultation,
            status: 'requested', fields: {'specialty': 'Orthopaedics', ...seenByNursing}),
      ]);
      await pumpCentre(tester, role: 'doctor', db: db);
      await tester.tap(find.byKey(const Key('action-step-cons1')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('confirm-step-dialog')), findsOneWidget);
      await tester.tap(find.byKey(const Key('confirm-step')));
      await tester.pumpAndSettle();
      expect(db.statusUpdates, [('cons1', 'seen')]);
    });

    testWidgets('Schedule is not: the order stays open, booked for a time', (tester) async {
      final db = _EncounterDb(orders: [
        order('rad1', 'plan1', ActionCategory.radiology,
            status: 'requested', fields: {'modality': 'X-ray', 'bodySite': 'Chest', 'studyCode': 'xr_chest', 'portable': true}),
      ]);
      await pumpCentre(tester, role: 'doctor', db: db);
      await tester.tap(find.byKey(const Key('action-step-rad1')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('confirm-step-dialog')), findsNothing);
      expect(find.byKey(const Key('schedule-study-dialog')), findsOneWidget);
      await tester.tap(find.text('Tomorrow 08:00'));
      await tester.pump();
      await tester.tap(find.byKey(const Key('confirm-schedule')));
      await tester.pumpAndSettle();
      expect(db.statusUpdates, [('rad1', 'scheduled')]);
      final now = DateTime.now();
      expect(db.scheduledFor['rad1'], DateTime(now.year, now.month, now.day + 1, 8));
    });

    testWidgets('a department study is not booked: it is done as the patient arrives', (tester) async {
      final db = _EncounterDb(orders: [
        order('rad1', 'plan1', ActionCategory.radiology,
            status: 'requested', fields: {'modality': 'X-ray', 'bodySite': 'Chest', 'studyCode': 'xr_chest', ...seenByNursing}),
      ]);
      await pumpCentre(tester, role: 'doctor', db: db);
      expect(find.byKey(const Key('action-step-rad1')), findsNothing);
    });

    testWidgets('backing out of Schedule leaves the study requested', (tester) async {
      final db = _EncounterDb(orders: [
        order('rad1', 'plan1', ActionCategory.radiology,
            status: 'requested', fields: {'modality': 'X-ray', 'bodySite': 'Chest', 'studyCode': 'xr_chest', 'portable': true}),
      ]);
      await pumpCentre(tester, role: 'doctor', db: db);
      await tester.tap(find.byKey(const Key('action-step-rad1')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Back'));
      await tester.pumpAndSettle();
      expect(db.statusUpdates, isEmpty);
    });
  });

  group('an imaging study is completed where its report is written', () {
    ClinicalAction scheduled() => order('rad1', 'plan1', ActionCategory.radiology,
        status: 'scheduled', fields: {'modality': 'X-ray', 'bodySite': 'Chest', ...seenByNursing});

    testWidgets('the row says when it is booked for', (tester) async {
      final at = DateTime.now().add(const Duration(days: 2));
      final booked = order('rad1', 'plan1', ActionCategory.radiology, status: 'scheduled', fields: {
        'modality': 'X-ray',
        'bodySite': 'Chest',
        'scheduledAt': at.toUtc().toIso8601String(),
        ...seenByNursing,
      });
      await pumpCentre(tester, role: 'doctor', db: _EncounterDb(orders: [booked]));
      await chooseFilter(tester, 'All');
      expect(find.textContaining('Booked for ${DateFormat('d MMM HH:mm').format(at)}'),
          findsWidgets);
    });

    testWidgets('the chart offers no Complete once it is scheduled', (tester) async {
      for (final role in ['doctor', 'xrayTech']) {
        final db = _EncounterDb(orders: [scheduled()]);
        await pumpCentre(tester, role: role, db: db);
        expect(find.byKey(const Key('action-step-rad1')), findsNothing, reason: role);
        expect(find.text('Complete'), findsNothing, reason: role);
        await tester.pumpWidget(const SizedBox());
        Get.reset();
      }
    });

    testWidgets('the radiographer writes the report from its sheet', (tester) async {
      await pumpCentre(tester, role: 'xrayTech', db: _EncounterDb(orders: [scheduled()]));
      await chooseFilter(tester, 'All');
      await tester.tap(row('rad1'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('imaging-report-none-rad1')), findsOneWidget);
      expect(find.byKey(const Key('result-enter-rad1')), findsOneWidget);
    });
  });

  group('an order not yet done is cancelled with a reason', () {
    testWidgets('a doctor cancels a lab, and says why', (tester) async {
      final db = _EncounterDb(orders: [lab('lab1', 'plan1', 'FBC', extra: seenByNursing)]);
      await pumpCentre(tester, role: 'doctor', db: db);
      final cancel = find.byKey(const Key('action-secondary-step-lab1'));
      expect(find.descendant(of: cancel, matching: find.text('Cancel')), findsOneWidget);

      await tester.tap(cancel);
      await tester.pumpAndSettle();
      bool canConfirm() =>
          tester.widget<FilledButton>(find.byKey(const Key('confirm-cancel-order'))).onPressed !=
          null;
      expect(canConfirm(), isFalse, reason: 'not without a reason');
      await tester.tap(find.text('Keep'));
      await tester.pumpAndSettle();
      expect(db.cancelled, isEmpty);

      await tester.tap(cancel);
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('cancel-order-reason')), ' Ordered in error ');
      await tester.pump();
      await tester.tap(find.byKey(const Key('confirm-cancel-order')));
      await tester.pumpAndSettle();
      // Through cancel_order, which stores it as cancelled and keeps the
      // reason on its history - not discontinue_order.
      expect(db.cancelled, [('lab1', 'Ordered in error')]);
      expect(db.discontinued, isEmpty);
      expect(db.statusUpdates, isEmpty);
    });

    testWidgets('procedures, imaging and consults too; never one already done', (tester) async {
      await pumpCentre(
        tester,
        role: 'doctor',
        db: _EncounterDb(orders: [
          procedure('proc1', 'plan1', 'Chest drain'),
          order('rad1', 'plan1', ActionCategory.radiology,
              status: 'scheduled', fields: {'modality': 'X-ray', 'bodySite': 'Chest'}),
          order('cons1', 'plan1', ActionCategory.consultation,
              status: 'requested', fields: {'specialty': 'Orthopaedics'}),
          procedure('done', 'plan1', 'Wound wash', status: 'performed'),
        ]),
      );
      await chooseFilter(tester, 'All');
      for (final id in ['proc1', 'rad1', 'cons1']) {
        expect(find.byKey(Key('action-secondary-step-$id')), findsOneWidget, reason: id);
      }
      expect(find.byKey(const Key('action-secondary-step-done')), findsNothing);
    });

    testWidgets('the ward is not offered it', (tester) async {
      await pumpCentre(
        tester,
        role: 'nurse',
        db: _EncounterDb(orders: [lab('lab1', 'plan1', 'FBC', extra: seenByNursing)]),
      );
      expect(find.byKey(const Key('action-secondary-step-lab1')), findsNothing);
    });

    testWidgets('cancelled, it reads as withdrawn, with its reason', (tester) async {
      await pumpCentre(
        tester,
        role: 'doctor',
        db: _EncounterDb(orders: [
          parseClinicalActionFromMap({
            ...lab('lab1', 'plan1', 'FBC', extra: seenByNursing).toMap(),
            'status': 'cancelled',
            'cancelReason': 'Duplicate request',
          }),
        ]),
      );
      await chooseFilter(tester, 'Completed');
      expect(row('lab1'), findsNothing, reason: 'withdrawn is not done');
      await chooseFilter(tester, 'All');
      expect(
        tester.widget<Text>(find.byKey(const Key('order-stopped-lab1'))).data,
        'Cancelled: Duplicate request',
      );
      expect(find.byKey(const Key('action-secondary-step-lab1')), findsNothing,
          reason: 'nothing is left to do on it');
    });

    testWidgets('withdrawn as discontinued before cancel_order, it still reads as withdrawn',
        (tester) async {
      await pumpCentre(
        tester,
        role: 'doctor',
        db: _EncounterDb(orders: [
          parseClinicalActionFromMap({
            ...procedure('proc1', 'plan1', 'Chest drain', status: 'discontinued').toMap(),
            'discontinueReason': 'Drain not needed',
          }),
        ]),
      );
      await chooseFilter(tester, 'Completed');
      expect(row('proc1'), findsNothing, reason: 'withdrawn is not done');
      await chooseFilter(tester, 'All');
      expect(
        tester.widget<Text>(find.byKey(const Key('order-stopped-proc1'))).data,
        'Stopped: Drain not needed',
      );
    });
  });

  group('acknowledging new orders covers only those shown', () {
    _EncounterDb many() => _EncounterDb(orders: [
          for (var i = 1; i <= 6; i++)
            procedure('p$i', 'plan1', 'Procedure $i', ago: Duration(minutes: 70 - i)),
        ]);

    testWidgets('four named, four acknowledged', (tester) async {
      final db = many();
      await pumpCentre(tester, role: 'nurse', db: db);
      expect(find.text('6 new orders to acknowledge'), findsOneWidget);
      final shown = tester.widget<Text>(find.byKey(const Key('new-orders-names'))).data!.split(' · ');
      expect(shown, hasLength(4));
      expect(find.text('Acknowledge these 4'), findsOneWidget);

      await tester.tap(find.byKey(const Key('acknowledge-all-button')));
      await tester.pumpAndSettle();
      final acknowledged = db.acknowledged.single;
      expect(acknowledged, hasLength(4));
      final titles = {for (final a in db.chart.value.$2!) a.id: a.title};
      expect([for (final id in acknowledged) titles[id]], shown,
          reason: 'exactly the orders the banner names');
    });

    testWidgets('all of them once all are shown', (tester) async {
      final db = many();
      await pumpCentre(tester, role: 'nurse', db: db);
      await tester.tap(find.byKey(const Key('new-orders-show-all')));
      await tester.pumpAndSettle();
      expect(
        tester.widget<Text>(find.byKey(const Key('new-orders-names'))).data!.split(' · '),
        hasLength(6),
      );
      expect(find.text('Acknowledge all'), findsOneWidget);
      await tester.tap(find.byKey(const Key('acknowledge-all-button')));
      await tester.pumpAndSettle();
      expect(db.acknowledged.single.toSet(), {'p1', 'p2', 'p3', 'p4', 'p5', 'p6'});
    });
  });

  group('the verbal order dialog', () {
    Future<_EncounterDb> open(WidgetTester tester) async {
      final db = _EncounterDb(orders: const []);
      await pumpCentre(tester, role: 'nurse', db: db);
      Get.find<AuthController>().userCache['d1'] =
          UserProfile(uid: 'd1', name: 'Dr Haddad', email: 'h@x.org', role: 'doctor');
      await tester.tap(find.byKey(const Key('verbal-order-button')));
      await tester.pumpAndSettle();
      return db;
    }

    testWidgets('names the patient it is for, with their numbers', (tester) async {
      await open(tester);
      expect(
        tester.widget<Text>(find.byKey(const Key('verbal-patient-name'))).data,
        'Test Patient',
      );
      final ids = tester.widget<Text>(find.byKey(const Key('verbal-patient-ids'))).data!;
      expect(ids, contains('Born 1 Jan 1990'));
      expect(ids, contains('ID p1'));
    });

    testWidgets('a change to the order clears the read-back; Routine by default',
        (tester) async {
      final db = await open(tester);
      bool canEnter() =>
          tester.widget<FilledButton>(find.byKey(const Key('confirm-verbal-order'))).onPressed !=
          null;
      bool readBack() =>
          tester.widget<CheckboxListTile>(find.byKey(const Key('verbal-read-back'))).value!;

      await tester.tap(find.byKey(const Key('verbal-doctor')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Dr Haddad').last);
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('verbal-what')), 'FBC');
      await tester.pump();
      await tester.tap(find.byKey(const Key('verbal-read-back')));
      await tester.pump();
      expect(readBack(), isTrue);
      expect(canEnter(), isTrue);

      // The doctor adds a test: what was read back no longer covers it.
      await tester.enterText(find.byKey(const Key('verbal-what')), 'FBC, U&E');
      await tester.pump();
      expect(readBack(), isFalse);
      expect(canEnter(), isFalse);

      await tester.tap(find.byKey(const Key('verbal-read-back')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('confirm-verbal-order')));
      await tester.pumpAndSettle();
      final (order, _, _) = db.verbalOrders.single;
      expect(order.priority, ActionPriority.routine);
      expect(order.patientId, 'p1');
    });

    testWidgets('does not open with no patient', (tester) async {
      Get.put<DatabaseService>(_EncounterDb());
      final auth = Get.put(AuthController(AuthRepository(MockAuthService())));
      auth.user.value = UserProfile(uid: 'n1', name: 'Nurse Amal', email: 'n@x.org', role: 'nurse');
      await tester.pump(const Duration(milliseconds: 500));
      bool? entered;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async =>
                  entered = await enterVerbalOrderDialog(context, encounterId: 'e1', patientId: ''),
              child: const Text('open'),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);
      expect(entered, isFalse);
      expect(AppToast.toasts.last.type, ToastType.error);
    });
  });

  group('a stream that fails is said, not spun on', () {
    testWidgets('orders that could not load', (tester) async {
      await pumpCentre(
        tester,
        role: 'doctor',
        db: _EncounterDb(plans: null, orders: null),
        ordersError: StateError('Offline'),
      );
      expect(find.byKey(const Key('orders-load-error')), findsOneWidget);
      expect(find.byType(AppErrorState), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text('Orders could not be loaded'), findsOneWidget);
    });

    testWidgets('lab results that could not load: the orders, under a warning', (tester) async {
      await pumpCentre(
        tester,
        role: 'doctor',
        db: _EncounterDb(orders: [resultedLab('lab1')]),
        labResultsError: StateError('Offline'),
      );
      expect(find.byKey(const Key('orders-partial-error')), findsOneWidget);
      expect(find.text('Lab results could not be loaded'), findsOneWidget);
      expect(row('lab1'), findsOneWidget);
    });
  });

  group('a long chart stays quick', () {
    /// [n] procedures waiting in plan1, oldest first.
    List<ClinicalAction> many(int n) => [
          for (var i = 0; i < n; i++)
            procedure('p$i', 'plan1', 'Dressing $i', ago: Duration(minutes: 1000 - i)),
        ];

    testWidgets('builds only the rows in view, and the rest as they scroll in', (tester) async {
      await pumpCentre(
        tester,
        role: 'doctor',
        db: _EncounterDb(plans: [plan('plan1', 'Ward round')], orders: many(150)),
        height: 1000,
      );

      final built = find.byType(OrderRow, skipOffstage: false).evaluate().length;
      expect(built, greaterThan(0));
      expect(built, lessThan(40), reason: 'all 150 rows were built at once');
      expect(row('p149'), findsNothing);

      await tester.scrollUntilVisible(row('p149'), 600,
          scrollable: find.descendant(
            of: find.byKey(const Key('orders-scroll')),
            matching: find.byType(Scrollable),
          ).first);
      expect(row('p149'), findsOneWidget);
      expect(find.byType(OrderRow, skipOffstage: false).evaluate().length, lessThan(40));
    });

    testWidgets('works out each order once per change of the data, not each rebuild',
        (tester) async {
      final db = _EncounterDb(
        plans: [plan('plan1', 'Ward round')],
        orders: [
          for (var i = 0; i < 5; i++) lab('lab$i', 'plan1', 'FBC'),
        ],
        labResults: [
          LabResult(
            id: 'r1',
            actionId: 'lab0',
            patientId: 'p1',
            encounterId: 'e1',
            componentCode: 'hb',
            componentName: 'Hb',
            textValue: '9.2',
            flag: LabResultFlag.low,
            reportedAt: DateTime.now(),
            createdAt: DateTime.now(),
          ),
        ],
      );
      OrderFacts.debugComputeCount = 0;
      await pumpCentre(tester, role: 'doctor', db: db);
      expect(OrderFacts.debugComputeCount, 5);

      // A search, the density, the filter, a minute on: the rows are built
      // again, their facts are not worked out again.
      await tester.enterText(find.byKey(const Key('orders-search-field')), 'FBC');
      await tester.pumpAndSettle();
      await chooseDensity(tester, 'Compact list');
      await chooseFilter(tester, 'All');
      await tester.pump(const Duration(minutes: 1));
      expect(OrderFacts.debugComputeCount, 5);

      // New orders arrive: each is worked out once more.
      db.chart.value = (db.chart.value.$1, [
        ...db.chart.value.$2!,
        lab('lab5', 'plan1', 'U&E'),
      ]);
      await tester.pumpAndSettle();
      expect(OrderFacts.debugComputeCount, 11);
    });

    testWidgets('a filter change keeps each plan card, open or closed as it was', (tester) async {
      final db = _EncounterDb(
        plans: [
          plan('plan1', 'Admission plan'),
          plan('plan2', 'Ward round'),
          plan('plan3', 'Theatre plan'),
        ],
        orders: [
          procedure('proc1', 'plan1', 'Wound wash', priority: ActionPriority.urgent),
          procedure('proc2', 'plan2', 'Chest drain', ago: const Duration(hours: 3)),
          procedure('proc3', 'plan3', 'Suture removal', ago: const Duration(hours: 2)),
        ],
      );
      await pumpCentre(tester, role: 'doctor', db: db);
      await chooseFilter(tester, 'All');
      await chooseView(tester, 'By plan');

      // Under All the first plan opens; the clinician opens the second.
      final card = tester.state(find.byKey(const ValueKey('plan1')));
      expect(find.text('Wound wash'), findsOneWidget);
      expect(find.text('Chest drain'), findsNothing);
      expect(find.text('Suture removal'), findsNothing);
      await tester.tap(find.text('Ward round'));
      await tester.pumpAndSettle();
      expect(find.text('Chest drain'), findsOneWidget);
      // And closes the first.
      await tester.tap(find.text('Admission plan'));
      await tester.pumpAndSettle();
      expect(find.text('Wound wash'), findsNothing);

      await chooseFilter(tester, 'Pending');
      expect(tester.state(find.byKey(const ValueKey('plan1'))), same(card),
          reason: 'the card was disposed and built afresh');
      expect(find.text('Wound wash'), findsNothing, reason: 'closed, it stays closed');
      expect(find.text('Chest drain'), findsOneWidget, reason: 'open, it stays open');
      expect(find.text('Suture removal'), findsOneWidget,
          reason: 'one never touched opens as Pending opens every plan');
      expect(db.opened.where((q) => q == 'medication log of plan1'), hasLength(1),
          reason: 'its medication log was opened again');
      expect(db.opened.where((q) => q == 'medication log of plan2'), hasLength(1));
      expect(find.byType(ClinicalPlanCard), findsNWidgets(3));
    });

    testWidgets('an urgent standing order in force waits under way, not in Needs Attention',
        (tester) async {
      Finder inSection(String title, String id) => find.descendant(
            of: find.byKey(Key('order-section-$title')),
            matching: row(id),
          );
      await pumpCentre(
        tester,
        role: 'doctor',
        db: _EncounterDb(orders: [
          // In force, never due: kept to, not repeated.
          order('ni1', 'plan1', ActionCategory.nursingInstruction,
              status: 'acknowledged',
              priority: ActionPriority.urgent,
              fields: {'instruction': 'Keep nil by mouth', ...seenByNursing}),
          // Hourly, never done, three hours old: overdue.
          order('mon1', 'plan1', ActionCategory.monitoring,
              priority: ActionPriority.urgent,
              ago: const Duration(hours: 3),
              fields: {'parameter': 'Neuro obs', 'frequency': 'q1h', ...seenByNursing}),
          procedure('proc1', 'plan1', 'Chest drain', priority: ActionPriority.urgent),
        ]),
      );
      await chooseFilter(tester, 'All');

      expect(inSection('Active Orders', 'ni1'), findsOneWidget);
      expect(inSection('Needs Attention', 'ni1'), findsNothing);
      expect(inSection('Needs Attention', 'mon1'), findsOneWidget,
          reason: 'overdue, it needs attention whatever it is');
      expect(inSection('Needs Attention', 'proc1'), findsOneWidget);
    });

    testWidgets('an empty tab offers only the ways to place an order', (tester) async {
      final db = _EncounterDb();
      await pumpCentre(tester, role: 'admin', db: db);

      for (final key in ['quick-order-split-button', 'new-plan-button', 'verbal-order-button']) {
        expect(find.byKey(Key(key)), findsOneWidget, reason: key);
      }
      expect(find.byKey(const Key('no-orders-yet')), findsOneWidget);
      expect(find.byType(ChoiceChip), findsNothing);
      for (final key in [
        'orders-search-field',
        'batch-mode-toggle',
        'order-density-toggle',
        'category-filter',
        'empty-order-button',
      ]) {
        expect(find.byKey(Key(key)), findsNothing, reason: key);
      }
      expect(find.text('By plan'), findsNothing);

      // The first order brings the toolbar.
      db.chart.value = (const [], [procedure('proc1', 'plan1', 'Chest drain')]);
      await tester.pumpAndSettle();
      expect(find.byType(ChoiceChip), findsNWidgets(ActionFilter.values.length));
      expect(find.byKey(const Key('orders-search-field')), findsOneWidget);
      expect(find.byKey(const Key('batch-mode-toggle')), findsOneWidget);
      expect(find.byKey(const Key('order-density-toggle')), findsOneWidget);
    });

    testWidgets('an order set is one step from the Order menu', (tester) async {
      await pumpCentre(tester, role: 'doctor', db: _EncounterDb());
      await tester.tap(find.byKey(const Key('quick-order-menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('quick-order-order-set')));
      await tester.pumpAndSettle();
      // The plan form, whose order-set row opens the picker.
      expect(find.text('plan form laboratory'), findsOneWidget);
    });
  });
}
